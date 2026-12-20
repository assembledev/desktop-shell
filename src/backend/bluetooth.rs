use crate::{exec, invalid, managed_objects, Result};
use serde_json::Value;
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

fn connected(objects: &Value, address: &str) -> bool {
    let Some((path, _)) = adapter(objects) else {
        return false;
    };
    objects.as_object().is_some_and(|all| {
        all.values().any(|obj| {
            let device = &obj["org.bluez.Device1"];
            device["Adapter"]["data"] == path
                && device["Connected"]["data"] == true
                && device["Address"]["data"]
                    .as_str()
                    .is_some_and(|s| s.eq_ignore_ascii_case(address))
        })
    })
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
    if !connected(&objects(), address) && !ctl("connect").status()?.success() {
        process::exit(3);
    }
    Ok(())
}
