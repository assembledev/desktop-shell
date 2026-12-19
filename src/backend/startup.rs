use crate::{config, exec, Result};
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::PathBuf;
use std::process::Command;
use std::{env, fs};

// FileView can watch a missing database only if its parent exists.
fn clipboard_db() -> Option<PathBuf> {
    let output = Command::new("cliphist").arg("version").output().ok()?;
    for bytes in [&output.stdout, &output.stderr] {
        for line in String::from_utf8_lossy(bytes).lines() {
            if let Some(path) = line.strip_prefix("db-path\t").filter(|p| !p.is_empty()) {
                let db = env::current_dir().ok()?.join(path);
                fs::DirBuilder::new()
                    .recursive(true)
                    .mode(0o700)
                    .create(db.parent()?)
                    .ok()?;
                return Some(db);
            }
        }
    }
    None
}

pub fn run(lock: bool) -> Result<()> {
    let config = config::load()?;
    let state = config::state_dir()?;
    let runtime = config::env_path("XDG_RUNTIME_DIR").ok_or("XDG_RUNTIME_DIR is not set")?;
    let qml = PathBuf::from(env::var("DESKTOP_SHELL_QML")?);
    let mut cmd = Command::new("quickshell");
    config.ui(&mut cmd, &runtime)?;
    cmd.env("DESKTOP_SHELL_VERSION", env!("CARGO_PKG_VERSION"));
    cmd.env(
        "DESKTOP_SHELL_BACKEND",
        env::var("DESKTOP_SHELL_EXECUTABLE")?,
    );
    fs::create_dir_all(state.join("wallpaper"))?;
    if lock {
        return exec(
            cmd.args(["--no-duplicate", "--path"])
                .arg(qml.join("lock.qml")),
        );
    }

    let runtime = runtime.join("desktop-shell");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&runtime)?;
    fs::set_permissions(runtime, fs::Permissions::from_mode(0o700))?;
    let preferences = state.join("preferences");
    fs::create_dir_all(&preferences)?;
    cmd.env("DESKTOP_SHELL_PREFERENCES_DIR", preferences);
    if let Some(db) = clipboard_db() {
        cmd.env("DESKTOP_SHELL_CLIPBOARD_DB", db);
    }
    cmd.args([
        "--log-rules",
        "quickshell.hyprland.ipc.events=false;quickshell.wayland.toplevelManagement=false",
    ]);
    exec(cmd.arg("--path").arg(qml.join("shell.qml")))
}
