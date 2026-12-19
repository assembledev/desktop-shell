mod ddc;

use crate::{invalid, write_atomic, Result};
use serde_json::json;
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, ErrorKind};
use std::path::{Path, PathBuf};
use std::process::{self, Command, Stdio};

enum Target {
    Backlight(PathBuf),
    Ddc(u32),
}

struct Level {
    current: u32,
    max: u32,
}

impl Level {
    fn parse(current: &str, max: &str) -> Result<Self> {
        let current = current.trim().parse()?;
        let max = max.trim().parse()?;
        if max == 0 || current > max {
            return Err("invalid brightness reading".into());
        }
        Ok(Self { current, max })
    }

    fn percent(&self) -> u32 {
        ((self.current as u64 * 100 + self.max as u64 / 2) / self.max as u64) as u32
    }

    fn raw(&self, percent: u32) -> u32 {
        (((percent as u64 * self.max as u64 + 50) / 100) as u32).max(u32::from(percent > 0))
    }
}

fn backlight() -> Option<PathBuf> {
    let root = env::var_os("DESKTOP_SHELL_SYS_ROOT")
        .filter(|p| !p.is_empty())
        .unwrap_or_else(|| "/sys".into());
    fs::read_dir(PathBuf::from(root).join("class/backlight"))
        .ok()?
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            let readable = |name| File::open(p.join(name)).is_ok();
            readable("max_brightness") && (readable("brightness") || readable("actual_brightness"))
        })
        .min()
}

impl Target {
    fn detect(dir: &Path) -> Result<Self> {
        match backlight() {
            Some(path) => Ok(Self::Backlight(path)),
            None => Ok(Self::Ddc(ddc::target(&dir.join("brightness-target"))?)),
        }
    }

    fn read(&self) -> Result<Level> {
        match self {
            Self::Backlight(path) => {
                let current = fs::read_to_string(path.join("brightness"))
                    .or_else(|_| fs::read_to_string(path.join("actual_brightness")))?;
                Level::parse(&current, &fs::read_to_string(path.join("max_brightness"))?)
            }
            Self::Ddc(bus) => ddc::read(*bus),
        }
    }

    fn set(&self, raw: u32) -> Result<()> {
        let mut cmd = match self {
            Self::Backlight(path) => {
                let mut cmd = Command::new("brightnessctl");
                cmd.args(["-c", "backlight", "-d"])
                    .arg(path.file_name().ok_or("missing device")?)
                    .arg("set");
                cmd
            }
            Self::Ddc(bus) => {
                if !ddc::present(*bus) {
                    return Err("DDC display is no longer available".into());
                }
                let mut cmd = Command::new("ddcutil");
                cmd.args(["--bus", &bus.to_string(), "setvcp", "10"]);
                cmd
            }
        };
        if !cmd
            .arg(raw.to_string())
            .stdout(Stdio::null())
            .status()?
            .success()
        {
            return Err("could not set brightness".into());
        }
        Ok(())
    }

    fn publish(&self, dir: &Path, level: &Level) -> Result<()> {
        if let Self::Ddc(_) = self {
            write_atomic(
                &dir.join("brightness-value"),
                format!("{}\n", level.percent()).as_bytes(),
            )?;
        }
        Ok(())
    }

    fn capabilities(&self, dir: &Path) -> serde_json::Value {
        let writable = |p| File::options().write(true).open(p).is_ok();
        match self {
            Self::Backlight(path) => {
                let level = self.read().ok();
                // logind can grant brightnessctl access even on read-only sysfs.
                let can_set = writable(path.join("brightness"))
                    || (File::open(path.join("brightness")).is_ok()
                        && level.as_ref().is_some_and(|v| self.set(v.current).is_ok()));
                json!({"supported":true,"backend":"backlight","writable":can_set,
                    "percent": level.as_ref().map(Level::percent)})
            }
            Self::Ddc(bus) => json!({"supported":true, "backend":"ddc",
                "writable": writable(PathBuf::from(format!("/dev/i2c-{bus}"))),
                "valuePath": dir.join("brightness-value")}),
        }
    }
}

fn sample(dir: &Path, mut target: Target) -> Result<(Target, Level)> {
    let level = match target.read() {
        Err(_) if matches!(target, Target::Ddc(_)) => {
            let _ = fs::remove_file(dir.join("brightness-target"));
            target = Target::detect(dir)?;
            target.read()?
        }
        result => result?,
    };
    Ok((target, level))
}

// Restore the exact raw value on the original output, even after focus changes.
fn restore(dir: &Path) -> Result<()> {
    let path = dir.join("brightness-idle");
    let saved = match fs::read_to_string(&path) {
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(()),
        result => result?,
    };
    let fields = saved.trim_end_matches('\n').split('\t').collect::<Vec<_>>();
    let [kind, id, current, max] = fields[..] else {
        return Err("invalid idle brightness state".into());
    };
    let level = Level::parse(current, max)?;
    let target = match kind {
        "backlight" if Path::new(id).is_dir() => Some(Target::Backlight(id.into())),
        "ddc" => {
            let bus = id.parse()?;
            ddc::present(bus).then_some(Target::Ddc(bus))
        }
        "backlight" => None,
        _ => return Err("invalid idle brightness device".into()),
    };
    if let Some(target) = target {
        target.set(level.current)?;
        target.publish(dir, &level)?;
    }
    fs::remove_file(path)?;
    Ok(())
}

fn change(dir: &Path, op: &str, value: Option<&str>) -> Result<()> {
    let percent = value.unwrap_or("50");
    let percent = percent
        .parse::<u32>()
        .ok()
        .filter(|p| *p <= 100 && !percent.starts_with('+'))
        .unwrap_or_else(|| invalid("brightness must be a percentage from 0 to 100"));
    fs::create_dir_all(dir)?;
    let lock = File::create(dir.join("brightness.lock"))?;
    lock.lock()?;
    let idle = dir.join("brightness-idle");
    if op == "idle-dim" {
        if idle.exists() {
            return Ok(());
        }
    } else {
        restore(dir)?;
        if op == "idle-restore" {
            return Ok(());
        }
    }

    let (target, mut level) = sample(dir, Target::detect(dir)?)?;
    let raw = match op {
        "idle-dim" => {
            let id = match &target {
                Target::Backlight(path) => format!("backlight\t{}", path.display()),
                Target::Ddc(bus) => format!("ddc\t{bus}"),
            };
            write_atomic(
                &idle,
                format!("{id}\t{}\t{}\n", level.current, level.max).as_bytes(),
            )?;
            level
                .current
                .saturating_sub(level.raw(20))
                .max(level.max.div_ceil(100))
                .min(level.current)
        }
        "up" => level.raw((level.percent() + 5).min(100)),
        "down" => level.raw(level.percent().saturating_sub(5)),
        _ => level.raw(percent),
    };
    if let Err(e) = target.set(raw) {
        if op == "idle-dim" {
            let _ = fs::remove_file(idle);
        }
        return Err(e);
    }
    level.current = raw;
    target.publish(dir, &level)
}

fn watch(dir: &Path, target: &Target, mut last: u32) -> Result<()> {
    // The kernel also stops the child when Quickshell kills this process on reload.
    let mut monitor = Command::new("setpriv");
    monitor.args(["--pdeathsig", "TERM"]);
    match target {
        Target::Backlight(_) => monitor.args([
            "udevadm",
            "monitor",
            "--udev",
            "--kernel",
            "--subsystem-match=backlight",
        ]),
        Target::Ddc(_) => monitor
            .args(["inotifywait", "-mq", "-e", "moved_to", "--format", "%f"])
            .arg(dir),
    };
    let mut child = monitor.stdout(Stdio::piped()).spawn()?;
    for line in BufReader::new(child.stdout.take().unwrap()).lines() {
        let line = line?;
        let next = match target {
            Target::Backlight(_) if line.contains("change") && line.contains("backlight") => {
                target.read().ok().map(|v| v.percent())
            }
            Target::Ddc(_) if line == "brightness-value" => fs::read_to_string(dir.join(&line))
                .ok()
                .and_then(|s| s.trim().parse().ok()),
            _ => None,
        };
        if let Some(next) = next.filter(|v| *v != last) {
            println!("{next}");
            last = next;
        }
    }
    child.wait()?;
    Ok(())
}

pub fn run(op: &str, value: Option<&str>) -> Result<()> {
    let dir = match env::var_os("XDG_RUNTIME_DIR").filter(|s| !s.is_empty()) {
        Some(runtime) => PathBuf::from(runtime).join("desktop-shell"),
        None => env::var_os("XDG_STATE_HOME")
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                PathBuf::from(env::var_os("HOME").unwrap_or_default()).join(".local/state")
            })
            .join("desktop-shell/runtime"),
    };
    match op {
        "capabilities-json" => {
            let data = match Target::detect(&dir) {
                Ok(target) => target.capabilities(&dir),
                Err(_) => json!({"supported":false,"backend":"","writable":false}),
            };
            println!("{data}");
        }
        "backend" => match Target::detect(&dir) {
            Ok(Target::Backlight(_)) => println!("backlight"),
            Ok(Target::Ddc(_)) => println!("ddc"),
            Err(_) => {
                println!("unavailable");
                process::exit(3);
            }
        },
        "get" | "watch" => {
            let target = match Target::detect(&dir) {
                Err(_) if op == "watch" => process::exit(3),
                result => result?,
            };
            let (target, level) = sample(&dir, target)?;
            target.publish(&dir, &level)?;
            println!("{}", level.percent());
            if op == "watch" {
                watch(&dir, &target, level.percent())?;
            }
        }
        _ => change(&dir, op, value)?,
    }
    Ok(())
}
