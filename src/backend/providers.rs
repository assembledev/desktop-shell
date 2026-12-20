use crate::{config, exec, invalid, tailscale, Result};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashSet;
use std::env;
use std::os::unix::fs::PermissionsExt;
use std::path::PathBuf;
use std::process::{self, Command, Stdio};

enum Provider<'a> {
    Tailscale,
    Custom {
        status: Command,
        toggle: Command,
        select: Option<Command>,
    },
    Service {
        unit: &'a str,
        label: &'a str,
        start: Command,
        stop: Command,
        retry: Command,
    },
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
}

fn command(value: &Value) -> Option<Command> {
    if value.is_null() {
        return None;
    }
    let argv = value
        .as_array()
        .unwrap_or_else(|| invalid("expected provider argv"));
    let (program, args) = argv.split_first()?;
    fn text(v: &Value) -> &str {
        v.as_str()
            .filter(|s| !s.contains('\0'))
            .unwrap_or_else(|| invalid("invalid provider argument"))
    }
    let program = text(program);
    if program.is_empty() {
        invalid("empty provider command");
    }
    let mut cmd = Command::new(program);
    cmd.args(args.iter().map(text));
    Some(cmd)
}

// Validate the whole provider before running even its status command.
fn provider<'a>(config: &'a Value, id: &'a str) -> Option<Provider<'a>> {
    let mut matches = config["bar"]["networkControls"]
        .as_array()?
        .iter()
        .filter(|p| p["id"] == id);
    let p = matches.next()?;
    if !valid_id(id) || matches.next().is_some() {
        return None;
    }
    let custom = ["statusCommand", "toggleCommand", "selectCommand"].map(|k| command(&p[k]));
    let service = ["startCommand", "stopCommand", "retryCommand"].map(|k| command(&p[k]));
    match (&p["unit"], custom, service) {
        (Value::Null, [None, None, None], [None, None, None]) if id == "tailscale" => {
            Some(Provider::Tailscale)
        }
        (Value::Null, [Some(status), Some(toggle), select], [None, None, None]) => {
            Some(Provider::Custom {
                status,
                toggle,
                select,
            })
        }
        (Value::String(unit), [None, None, None], [Some(start), Some(stop), Some(retry)])
            if !unit.is_empty() && !unit.contains('\0') =>
        {
            Some(Provider::Service {
                unit,
                label: p["label"].as_str().unwrap_or(id),
                start,
                stop,
                retry,
            })
        }
        _ => None,
    }
}

fn select(status: &mut Command, command: &mut Command, id: &str) -> Result<()> {
    #[derive(Deserialize)]
    struct Snapshot {
        profiles: Vec<Profile>,
    }
    #[derive(Deserialize)]
    struct Profile {
        id: String,
        label: String,
    }

    if !valid_id(id) {
        invalid("invalid profile ID");
    }
    let output = status.stderr(Stdio::inherit()).output()?;
    if !output.status.success() {
        process::exit(output.status.code().unwrap_or(1));
    }
    let snapshot: Snapshot = serde_json::from_slice(&output.stdout)
        .unwrap_or_else(|_| invalid("invalid network profiles"));
    let mut ids = HashSet::new();
    for profile in snapshot.profiles {
        if !valid_id(&profile.id) || profile.label.is_empty() || !ids.insert(profile.id) {
            invalid("invalid or duplicate network profile");
        }
    }
    if !ids.contains(id) {
        invalid("unknown network profile");
    }
    exec(command.arg(id))
}

fn timeout(duration: &str) -> Command {
    let mut cmd = Command::new("timeout");
    cmd.args(["--signal=TERM", "--kill-after=0.2s", duration]);
    cmd
}

pub fn service_state(unit: &str) -> Result<String> {
    let output = timeout("2s")
        .args(["systemctl", "is-active", "--", unit])
        .output()?;
    let state = std::str::from_utf8(&output.stdout)?.trim();
    match state {
        "active" if output.status.success() => Ok(state.into()),
        "inactive" | "failed" | "activating" | "deactivating"
            if matches!(output.status.code(), Some(0 | 1 | 3)) =>
        {
            Ok(state.into())
        }
        _ => Err(format!(
            "could not read {unit} state: {state} {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )
        .into()),
    }
}

fn tailscale_control(action: &str, integrations: &Value) -> Result<()> {
    let daemon = service_state("tailscaled.service")?;
    let state = if daemon == "active" {
        tailscale::status()?.state
    } else {
        tailscale::daemon_state(&daemon)?.to_owned()
    };
    let control = tailscale::control(&state)?;
    if action == "status" {
        println!("{control}");
        return Ok(());
    }
    let (duration, op) = match state.as_str() {
        "Running" => ("10s", "down"),
        "NeedsLogin" | "NeedsMachineAuth" | "NoState" | "Stopped" => ("20s", "up"),
        _ => return Err(format!("Tailscale is already transitioning: {state}").into()),
    };
    let cli = integrations["tailscaleCommand"]
        .as_str()
        .filter(|s| !s.is_empty())
        .unwrap_or("tailscale");
    if daemon == "inactive" {
        let executable = |path: PathBuf| {
            path.metadata()
                .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
        };
        let found = if cli.contains('/') {
            executable(cli.into())
        } else {
            env::split_paths(&env::var_os("PATH").unwrap_or_default())
                .any(|p| executable(p.join(cli)))
        };
        if !found {
            return Err("the Tailscale CLI is required to toggle this provider".into());
        }
        let helper = integrations["privilegedHelper"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or("privileged helper is not configured for this host")?;
        if !Command::new("/run/wrappers/bin/sudo")
            .args([helper, "tailscaled-start"])
            .status()?
            .success()
        {
            return Err("could not start tailscaled".into());
        }
    }
    exec(timeout(duration).args([cli, op]))
}

pub fn list() -> Result<()> {
    let config = config::load()?;
    let mut controls = Vec::new();
    if let Some(items) = config.data["bar"]["networkControls"].as_array() {
        for item in items {
            let id = item["id"].as_str().unwrap_or_default();
            let provider = provider(&config.data, id)
                .unwrap_or_else(|| invalid(&format!("invalid network control: {id}")));
            let mut operations = vec!["status", "toggle"];
            if matches!(
                provider,
                Provider::Custom {
                    select: Some(_),
                    ..
                }
            ) {
                operations.push("select");
            }
            controls.push(json!({"id":id,"label":item["label"].as_str().unwrap_or(id),"operations":operations}));
        }
    }
    println!("{}", Value::Array(controls));
    Ok(())
}

pub fn run(action: &str, id: &str, profile: Option<&str>) -> Result<()> {
    let config = config::load()?;
    let mut provider = provider(&config.data, id)
        .unwrap_or_else(|| invalid(&format!("invalid network control: {id}")));
    if let Some(profile) = profile {
        return match &mut provider {
            Provider::Custom {
                status,
                select: Some(command),
                ..
            } => select(status, command, profile),
            _ => invalid("provider does not support profile selection"),
        };
    }
    match &mut provider {
        Provider::Tailscale => tailscale_control(action, &config.data["integrations"]),
        Provider::Custom { status, toggle, .. } => {
            exec(if action == "status" { status } else { toggle })
        }
        Provider::Service {
            unit,
            label,
            start,
            stop,
            retry,
        } => {
            let state = service_state(unit)?;
            let (suffix, message, command) = match state.as_str() {
                "active" => ("", "is active", Some(stop)),
                "inactive" => ("", "is inactive", Some(start)),
                "failed" => ("!", "failed; click to retry", Some(retry)),
                "activating" => ("…", "is connecting", None),
                _ => ("…", "is disconnecting", None),
            };
            if action == "status" {
                println!(
                    "{}",
                    json!({"text": format!("{label}{suffix}"), "active": state == "active",
                    "login": state == "failed", "tooltip": format!("{label} {message}")})
                );
                Ok(())
            } else {
                exec(command.ok_or("service is already transitioning")?)
            }
        }
    }
}
