mod layout;

use layout::{Layout, Request, Snapshot};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::fs::{self, File};
use std::io::{ErrorKind, Read, Write};
use std::os::unix::{fs::OpenOptionsExt, net::UnixStream};
use std::path::{Path, PathBuf};
use std::process::{self, Command};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use std::{env, error::Error};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn hypr(request: &str) -> Result<String> {
    let path = PathBuf::from(env::var("XDG_RUNTIME_DIR")?)
        .join("hypr")
        .join(env::var("HYPRLAND_INSTANCE_SIGNATURE")?)
        .join(".socket.sock");
    let mut socket = UnixStream::connect(path)?;
    socket.set_read_timeout(Some(Duration::from_secs(2)))?;
    socket.set_write_timeout(Some(Duration::from_secs(2)))?;
    socket.write_all(request.as_bytes())?;
    let mut reply = String::new();
    socket.read_to_string(&mut reply)?;
    Ok(reply)
}

fn snapshot() -> Result<Snapshot> {
    Snapshot::new(serde_json::from_str(&hypr("j/monitors all")?)?)
}

fn execute(request: &str) -> Result<()> {
    let reply = hypr(request)?;
    if reply.trim() != "ok" {
        return Err(format!("display command failed: {reply}").into());
    }
    Ok(())
}

fn apply(layout: &Layout) -> Result<()> {
    let mut lua = String::from("/eval ");
    for o in &layout.outputs {
        let name = json!(o.name);
        if o.enabled {
            lua += &format!(
                "hl.monitor({{ output = {name}, disabled = false, mode = {}, position = {}, \
                 scale = {}, transform = {}, mirror = {} }}); ",
                json!(o.mode),
                json!(o.position),
                o.scale,
                o.transform,
                json!(o.mirror)
            );
        } else {
            lua += &format!("hl.monitor({{ output = {name}, disabled = true, mirror = \"\" }}); ");
        }
    }
    lua += "return \"ok\"";
    execute(&lua)?;
    // Focus is best effort; a monitor that's waking may not accept it yet.
    if !layout.primary.is_empty() {
        let _ = hypr(&format!(
            "/dispatch hl.dsp.focus({{ monitor = {} }})",
            json!(layout.primary)
        ));
    }
    Ok(())
}

fn read<T: serde::de::DeserializeOwned>(path: &Path) -> Result<Option<T>> {
    match fs::read(path) {
        Ok(data) => Ok(Some(serde_json::from_slice(&data)?)),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.into()),
    }
}

fn save(path: &Path, value: &impl Serialize) -> Result<()> {
    let data = serde_json::to_vec(value)?;
    fs::create_dir_all(path.parent().unwrap())?;
    let tmp = path.with_extension(format!("tmp-{}", process::id()));
    let mut file = File::options()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&tmp)?;
    if let Err(e) = file.write_all(&data).and_then(|_| fs::rename(&tmp, path)) {
        let _ = fs::remove_file(tmp);
        return Err(e.into());
    }
    Ok(())
}

#[derive(Deserialize, Serialize)]
struct Profiles {
    version: u32,
    #[serde(rename = "profiles")]
    entries: Vec<Value>,
}

fn profiles(path: &Path) -> Result<Profiles> {
    let data = read(path)
        .map_err(|_| "unreadable display profiles")?
        .unwrap_or(Profiles {
            version: 1,
            entries: Vec::new(),
        });
    if data.version != 1 {
        return Err("unsupported display profiles".into());
    }
    Ok(data)
}

fn now() -> Duration {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Pending {
    token: String,
    expires_in: u64,
    deadline: u64,
    before: Layout,
    desired: Layout,
}

impl Pending {
    fn unit(&self) -> String {
        format!("desktop-shell-display-rollback-{}", self.token)
    }

    fn arm(&self) -> Result<()> {
        let ok = Command::new("systemd-run")
            .args([
                "--user",
                "--quiet",
                "--collect",
                "--unit",
                &self.unit(),
                &format!("--on-active={}s", self.expires_in),
                "--timer-property=AccuracySec=1s",
                "--setenv=HYPRLAND_INSTANCE_SIGNATURE",
                "--setenv=WAYLAND_DISPLAY",
                "--setenv=XDG_RUNTIME_DIR",
                &env::var("DESKTOP_SHELL_EXECUTABLE")?,
                "display",
                "rollback",
                &self.token,
            ])
            .status()?;
        if !ok.success() {
            return Err("could not arm display rollback timer".into());
        }
        Ok(())
    }

    fn finish(&self, path: &Path) -> Result<()> {
        fs::remove_file(path)?;
        let _ = Command::new("systemctl")
            .args(["--user", "stop", &format!("{}.timer", self.unit())])
            .output();
        Ok(())
    }

    fn rollback(&self, path: &Path) -> Result<()> {
        apply(&self.before)?;
        self.finish(path)
    }
}

fn run(action: &str, arg: &str) -> Result<()> {
    let runtime = PathBuf::from(env::var("XDG_RUNTIME_DIR")?).join("desktop-shell");
    let pending_path = runtime.join("display-pending.json");
    let state = match env::var_os("XDG_STATE_HOME") {
        Some(path) if !path.is_empty() => PathBuf::from(path),
        _ => PathBuf::from(env::var("HOME")?).join(".local/state"),
    };
    let file = state.join("desktop-shell/displays/profiles.json");
    if action == "status-json" {
        let profiles = profiles(&file)?;
        let snapshot = snapshot()?;
        let available = profiles
            .entries
            .iter()
            .any(|p| p["topology"] == snapshot.topology);
        let pending = read::<Pending>(&pending_path)?.map(|p| {
            json!({
                "token":p.token,"expiresIn":p.deadline.saturating_sub(now().as_secs())
            })
        });
        println!("{}", snapshot.status(available, json!(pending)));
        return Ok(());
    }

    fs::create_dir_all(&runtime)?;
    let lock = File::create(runtime.join("display.lock"))?;
    lock.lock()?;
    let pending: Option<Pending> = read(&pending_path)?;
    match action {
        "apply" => {
            let request = match serde_json::from_str::<Value>(arg) {
                Ok(value @ Value::Object(_)) => serde_json::from_value::<Request>(value)?,
                _ => {
                    eprintln!("desktop-shell: display request must be a JSON object");
                    process::exit(2);
                }
            };
            if let Some(p) = pending {
                p.rollback(&pending_path)?;
            }
            let current = snapshot()?;
            let desired = current.requested(request)?;
            let seconds: u32 = env::var("DESKTOP_SHELL_DISPLAY_CONFIRM_SECONDS")
                .unwrap_or_else(|_| "20".into())
                .parse()?;
            if seconds == 0 {
                return Err("display confirmation needs a positive timeout".into());
            }
            let time = now();
            let p = Pending {
                token: format!("{}-{}", process::id(), time.as_nanos()),
                expires_in: seconds.into(),
                deadline: time.as_secs() + u64::from(seconds),
                before: current.layout(),
                desired,
            };
            save(&pending_path, &p)?;
            // The timer owns recovery even if the shell dies during the mode change.
            if let Err(e) = p.arm() {
                fs::remove_file(&pending_path)?;
                return Err(e);
            }
            if let Err(e) = apply(&p.desired) {
                p.rollback(&pending_path)?;
                return Err(e);
            }
            println!("{}", json!({"token":p.token,"expiresIn":seconds}));
        }
        "rollback" => {
            if let Some(p) = pending.filter(|p| p.token == arg) {
                p.rollback(&pending_path)?;
            }
        }
        "keep" => {
            let p = pending
                .filter(|p| p.token == arg && p.deadline > now().as_secs())
                .ok_or("display confirmation expired")?;
            let profile = snapshot()?.layout().confirmed_profile(&p.desired)?;
            let mut profiles = profiles(&file)?;
            profiles
                .entries
                .retain(|entry| entry["topology"] != p.desired.topology);
            profiles.entries.push(profile);
            save(&file, &profiles)?;
            p.finish(&pending_path)?;
        }
        "restore" => {
            if let Some(p) = pending {
                if p.deadline > now().as_secs() {
                    return Ok(());
                }
                p.rollback(&pending_path)?;
            }
            let entries = profiles(&file)?.entries;
            if entries.is_empty() {
                return Ok(());
            }
            let current = snapshot()?;
            if let Some(p) = entries.iter().find(|p| p["topology"] == current.topology) {
                apply(&current.restore(p)?)?;
            }
        }
        "reset" => {
            if let Some(p) = pending {
                p.rollback(&pending_path)?;
            }
            let mut profiles = profiles(&file)?;
            let topology = snapshot()?.topology;
            profiles.entries.retain(|p| p["topology"] != topology);
            execute("/reload")?;
            save(&file, &profiles)?;
        }
        _ => return Err("unknown display command".into()),
    }
    Ok(())
}

fn main() {
    let mut args = env::args().skip(1);
    let action = args.next().unwrap_or_default();
    let arg = args.next().unwrap_or_default();
    if let Err(e) = run(&action, &arg) {
        eprintln!("desktop-shell: {e}");
        process::exit(1);
    }
}
