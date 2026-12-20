use crate::{config, Result};
use serde_json::{json, Value};
use std::process::{self, Command};
use std::time::{Duration, Instant};
use std::{env, fs, thread};

// Only "no running instances" is a successful no-op for a close request.
fn call(pid: Option<&str>, args: &[&str]) -> Result<Option<String>> {
    let mut cmd = Command::new("timeout");
    cmd.args(["--kill-after=1s", "5s", "quickshell", "ipc"]);
    if let Some(pid) = pid {
        cmd.args(["--pid", pid]);
    } else {
        cmd.arg("--path")
            .arg(format!("{}/shell.qml", env::var("DESKTOP_SHELL_QML")?));
    }
    let out = cmd.arg("call").args(args).output()?;
    let reply = String::from_utf8(out.stdout)?;
    if out.status.success() {
        Ok(Some(reply.trim().to_owned()))
    } else if out.status.code() == Some(255) && reply.starts_with("No running instances for ") {
        Ok(None)
    } else {
        Err(format!("IPC {}.{} failed ({})", args[0], args[1], out.status).into())
    }
}

pub fn close(target: &str, method: &str) -> Result<()> {
    call(None, &[target, method])?;
    Ok(())
}

pub fn request(args: &[&str]) -> Result<()> {
    let reply = call(None, args).ok().flatten();
    let data: Value = match reply.as_deref().and_then(|s| serde_json::from_str(s).ok()) {
        Some(value @ (Value::Object(_) | Value::Array(_))) => value,
        _ => {
            eprintln!(
                "desktop-shell: {}.{} unavailable or invalid; run desktop-shell doctor",
                args[0], args[1]
            );
            process::exit(3)
        }
    };
    if let Some(error) = data.get("error") {
        return Err(format!(
            "{}: {}",
            error["code"].as_str().unwrap_or("error"),
            error["message"].as_str().unwrap_or("command rejected")
        )
        .into());
    }
    println!("{data}");
    Ok(())
}

pub fn apply_profile(id: &str) -> Result<()> {
    config::load()?.check_profile(id);
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut started = false;
    loop {
        match call(None, &["launcher", "applyProfile", id])?.as_deref() {
            Some("true") => return Ok(()),
            Some("false") => (), // Desktop entries are still loading.
            None if !started => {
                if !Command::new("systemctl")
                    .args(["--user", "start", "desktop-shell.service"])
                    .status()?
                    .success()
                {
                    return Err("could not start desktop-shell.service".into());
                }
                started = true;
            }
            None => (),
            _ => return Err("invalid profile response".into()),
        }
        if Instant::now() >= deadline {
            return Err(format!("profile is not ready: {id}").into());
        }
        thread::sleep(Duration::from_millis(100));
    }
}

pub fn focus(hidden: Option<bool>) -> Result<()> {
    let path = config::state_dir()?.join("preferences/focus");
    if let Some(hidden) = hidden {
        crate::write_atomic(&path, if hidden { b"1\n" } else { b"0\n" })?;
        let _ = call(
            None,
            &["desktopBar", if hidden { "conceal" } else { "reveal" }],
        );
    } else {
        let enabled = fs::read_to_string(path).is_ok_and(|s| s.trim() == "1");
        let visible = call(None, &["desktopBar", "visible"])?.and_then(|s| s.parse::<bool>().ok());
        println!("{}", json!({"enabled":enabled,"barVisible":visible}));
    }
    Ok(())
}

pub fn status() -> Result<()> {
    let service = Command::new("systemctl")
        .args([
            "--user",
            "show",
            "desktop-shell.service",
            "--property=ActiveState,MainPID",
        ])
        .output()?;
    let info = String::from_utf8_lossy(&service.stdout);
    let field = |key| info.lines().find_map(|s| s.strip_prefix(key));
    let state = field("ActiveState=").unwrap_or("unknown");
    // A previous generation can be running at a different QML path.
    let pid = field("MainPID=").filter(|pid| *pid != "0");
    let identity = call(pid, &["desktopShell", "identity"]);
    let absent = matches!(identity, Ok(None));
    let running = identity
        .ok()
        .flatten()
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .filter(|v| v["build"].is_string());
    let ready = running.is_some()
        || !absent
            && call(pid, &["desktopShell", "ping"])
                .ok()
                .flatten()
                .as_deref()
                == Some("true");
    let build = env::var("DESKTOP_SHELL_EXECUTABLE")?;
    let matches = running.as_ref().map(|r| r["build"] == build);
    println!(
        "{}",
        json!({
            "service": state, "ready": ready, "version": env!("CARGO_PKG_VERSION"),
            "build": build, "running": running, "matches": matches
        })
    );
    Ok(())
}
