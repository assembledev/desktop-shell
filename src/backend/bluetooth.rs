use crate::{exec, invalid, managed_objects, Result};
use serde_json::{json, Value};
use std::process::{self, Command};
use std::time::{Duration, Instant};
use std::{env, thread};

fn objects() -> Value {
    managed_objects("org.bluez", "/")
}

fn adapter(objects: &Value) -> Option<(&str, &Value)> {
    objects
        .as_object()?
        .iter()
        .find_map(|(path, obj)| Some((path.as_str(), obj.get("org.bluez.Adapter1")?)))
}

pub fn status() -> Result<()> {
    let objects = objects();
    let (_, radio) = adapter(&objects).unwrap_or(("", &Value::Null));
    let flag = |name: &str| radio[name]["data"] == true;
    let address = radio["Address"]["data"].as_str().unwrap_or_default();
    println!(
        "{}",
        json!({
            "available": !address.is_empty(), "controller": address,
            "alias": radio["Alias"]["data"].as_str().unwrap_or_default(),
            "enabled": flag("Powered"), "discoverable": flag("Discoverable"),
            "pairable": flag("Pairable"), "discovering": flag("Discovering")
        })
    );
    Ok(())
}

fn devices_on<'a>(
    objects: &'a Value,
    path: &'a str,
) -> impl Iterator<Item = (&'a Value, &'a Value)> {
    objects
        .as_object()
        .into_iter()
        .flat_map(|o| o.values())
        .filter_map(move |obj| {
            let device = obj.get("org.bluez.Device1")?;
            (device["Adapter"]["data"] == path).then_some((device, &obj["org.bluez.Battery1"]))
        })
}

pub fn devices() -> Result<()> {
    let objects = objects();
    let mut list = Vec::new();
    if let Some((path, _)) = adapter(&objects) {
        for (device, battery) in devices_on(&objects, path) {
            let text = |key: &str| device[key]["data"].as_str().filter(|s| !s.is_empty());
            let Some(address) = text("Address") else {
                continue;
            };
            let name = text("Alias").or_else(|| text("Name")).unwrap_or(address);
            let rssi = device["RSSI"]["data"].as_i64();
            let paired = device["Paired"]["data"] == true;
            let connected = device["Connected"]["data"] == true;
            let key = (!connected, !paired, name.to_ascii_lowercase());
            list.push((key, json!({
                "address":address, "name":name, "icon":text("Icon").unwrap_or_default(),
                "paired":paired, "trusted":device["Trusted"]["data"] == true,
                "connected":connected, "rssi":rssi, "signal":rssi.map(|v| ((v+100)*2).clamp(0,100)),
                "battery":battery["Percentage"]["data"]
            })));
        }
    }
    list.sort_by(|a, b| a.0.cmp(&b.0));
    let devices: Value = list.into_iter().map(|(_, item)| item).collect();
    println!("{devices}");
    Ok(())
}

fn private() -> Result<()> {
    if !Command::new("bash")
        .arg(env::var("DESKTOP_SHELL_ACTIONS")?)
        .arg("bluetooth_private")
        .status()?
        .success()
    {
        return Err("could not restore Bluetooth privacy".into());
    }
    Ok(())
}

fn power_on(rfkill: bool) -> Result<()> {
    if rfkill {
        if !Command::new("rfkill")
            .args(["unblock", "bluetooth"])
            .status()?
            .success()
        {
            return Err("could not unblock Bluetooth".into());
        }
        // BlueZ may already be turning on after unblock. Don't race it with Power On.
        let deadline = Instant::now() + Duration::from_secs(2);
        loop {
            let objects = objects();
            let state = adapter(&objects).and_then(|(_, a)| a["PowerState"]["data"].as_str());
            match state {
                Some("on") => return Ok(()),
                Some("off-enabling" | "on-disabling" | "off-blocked") => {
                    if Instant::now() >= deadline {
                        return Err("Bluetooth power transition timed out".into());
                    }
                    thread::sleep(Duration::from_millis(50))
                }
                _ => break,
            }
        }
    }
    if !Command::new("bluetoothctl")
        .args(["power", "on"])
        .status()?
        .success()
    {
        return Err("could not turn on Bluetooth".into());
    }
    Ok(())
}

pub fn power(op: &str) -> Result<()> {
    if op == "session-close" {
        if adapter(&objects()).is_some_and(|(_, a)| a["Powered"]["data"] == true) {
            private()?;
        }
        return Ok(());
    }
    if op == "off" {
        private()?;
    }
    let rfkill = Command::new("rfkill")
        .args(["--noheadings", "--output", "ID", "list", "bluetooth"])
        .output()
        .is_ok_and(|out| out.status.success() && !out.stdout.is_empty());
    if op == "on" {
        power_on(rfkill)?;
        private()
    } else if rfkill {
        exec(Command::new("rfkill").args(["block", "bluetooth"]))
    } else {
        exec(Command::new("bluetoothctl").args(["power", "off"]))
    }
}

pub fn device(action: &str, address: &str) -> Result<()> {
    if address.len() != 17
        || !address
            .split(':')
            .all(|part| part.len() == 2 && part.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        invalid("invalid Bluetooth address");
    }
    let ctl = |op: &str| {
        let mut cmd = Command::new("bluetoothctl");
        cmd.args([op, address]);
        cmd
    };
    if action != "pair" {
        return exec(&mut ctl(action));
    }
    if !ctl("pair").status()?.success() {
        process::exit(1);
    }
    if !ctl("trust").status()?.success() {
        process::exit(4);
    }
    // Some devices connect during pairing. A duplicate Connect can fail.
    let objects = objects();
    let connected = adapter(&objects).is_some_and(|(path, _)| {
        devices_on(&objects, path).any(|(d, _)| {
            d["Address"]["data"]
                .as_str()
                .is_some_and(|s| s.eq_ignore_ascii_case(address))
                && d["Connected"]["data"] == true
        })
    });
    if !connected && !ctl("connect").status()?.success() {
        process::exit(3);
    }
    Ok(())
}
