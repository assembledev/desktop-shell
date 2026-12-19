use super::Level;
use crate::{display, write_atomic, Result};
use serde::Deserialize;
use std::os::unix::fs::FileTypeExt;
use std::path::Path;
use std::process::Command;
use std::{env, fs};

fn focused_output() -> Result<String> {
    #[derive(Deserialize)]
    struct Monitor {
        name: String,
        focused: bool,
    }

    let reply = if crate::has_hypr_env() {
        display::hypr("j/monitors")?
    } else {
        let out = Command::new("bash")
            .arg(env::var("DESKTOP_SHELL_ACTIONS")?)
            .arg("brightness_monitors")
            .output()?;
        String::from_utf8(out.stdout)?
    };
    let monitors: Vec<Monitor> = serde_json::from_str(&reply)?;
    Ok(monitors
        .into_iter()
        .find(|m| m.focused)
        .map(|m| m.name)
        .unwrap_or_default())
}

pub fn present(bus: u32) -> bool {
    fs::metadata(format!("/dev/i2c-{bus}")).is_ok_and(|m| m.file_type().is_char_device())
}

fn displays(output: &str) -> Vec<(u32, &str)> {
    let mut displays = Vec::new();
    let mut current = None;
    for line in output.lines().map(str::trim) {
        if line.starts_with("Display ") || line.starts_with("Invalid display") {
            if let Some((Some(bus), name)) = current.take() {
                displays.push((bus, name));
            }
            current = line.starts_with("Display ").then_some((None, ""));
        } else if let Some((bus, name)) = &mut current {
            if let Some(path) = line.strip_prefix("I2C bus:") {
                *bus = path
                    .trim()
                    .strip_prefix("/dev/i2c-")
                    .and_then(|n| n.parse().ok());
            } else if let Some(connector) = line.strip_prefix("DRM connector:") {
                *name = connector.split_whitespace().next().unwrap_or_default();
            }
        }
    }
    if let Some((Some(bus), name)) = current {
        displays.push((bus, name));
    }
    displays
}

fn cached_bus(cache: &Path, focused: &str) -> Option<u32> {
    let saved = fs::read_to_string(cache).ok()?;
    let mut fields = saved.trim_end_matches('\n').split('\t');
    let bus = fields.next()?.parse().ok()?;
    (fields.nth(1)? == focused && present(bus)).then_some(bus)
}

pub fn target(cache: &Path) -> Result<u32> {
    let focused = focused_output().unwrap_or_default();
    if let Some(bus) = cached_bus(cache, &focused) {
        return Ok(bus);
    }

    let out = Command::new("ddcutil")
        .args(["detect", "--brief"])
        .output()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let displays = displays(&text);
    let suffix = format!("-{focused}");
    let &(bus, connector) = match displays.as_slice() {
        [] => return Err("no DDC-capable display detected".into()),
        [one] => one,
        many => many
            .iter()
            .find(|(_, name)| !focused.is_empty() && (*name == focused || name.ends_with(&suffix)))
            .ok_or("cannot identify focused DDC display")?,
    };
    write_atomic(cache, format!("{bus}\t{connector}\t{focused}\n").as_bytes())?;
    Ok(bus)
}

pub fn read(bus: u32) -> Result<Level> {
    let out = Command::new("ddcutil")
        .args(["--terse", "--bus", &bus.to_string(), "getvcp", "10"])
        .output()?;
    if out.status.success() {
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            let fields = line.split_whitespace().collect::<Vec<_>>();
            if let ["VCP", "10" | "0x10" | "0X10", "C", current, max, ..] = fields[..] {
                return Level::parse(current, max);
            }
            if let Some((_, values)) = line.split_once("current value") {
                if let Some((current, max)) = values.split_once("max value") {
                    let number = |c: char| !c.is_ascii_digit();
                    return Level::parse(current.trim_matches(number), max.trim_matches(number));
                }
            }
        }
    }
    Err("DDC brightness query failed".into())
}
