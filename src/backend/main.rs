mod bluetooth;
mod brightness;
mod clipboard;
mod config;
mod display;
mod help;
mod ipc;
mod network;
mod providers;
mod startup;
mod tailscale;

use std::ffi::OsString;
use std::os::unix::process::CommandExt;
use std::process::{self, Command};
use std::{env, error::Error};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn query<T: serde::de::DeserializeOwned>(program: &str, args: &[&str]) -> Option<T> {
    let output = Command::new(program).args(args).output().ok()?;
    if !output.status.success() {
        return None;
    }
    serde_json::from_slice(&output.stdout).ok()
}

fn managed_objects(service: &str, path: &str) -> serde_json::Value {
    #[derive(serde::Deserialize)]
    struct Reply {
        data: (serde_json::Value,),
    }
    query::<Reply>(
        "busctl",
        &[
            "--system",
            "--timeout=2s",
            "--auto-start=no",
            "--json=short",
            "call",
            service,
            path,
            "org.freedesktop.DBus.ObjectManager",
            "GetManagedObjects",
        ],
    )
    .map(|reply| reply.data.0)
    .unwrap_or_default()
}

fn write_atomic(path: &std::path::Path, data: &[u8]) -> Result<()> {
    use std::fs::{self, File};
    use std::io::Write;
    use std::os::unix::fs::OpenOptionsExt;

    fs::create_dir_all(path.parent().unwrap())?;
    let tmp = path.with_extension(format!("tmp-{}", process::id()));
    let mut file = File::options()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&tmp)?;
    if let Err(e) = file.write_all(data).and_then(|_| fs::rename(&tmp, path)) {
        let _ = fs::remove_file(tmp);
        return Err(e.into());
    }
    Ok(())
}

fn invalid(message: &str) -> ! {
    eprintln!("desktop-shell: {message}");
    process::exit(2)
}

fn exec(command: &mut Command) -> Result<()> {
    Err(command.exec().into())
}

fn has_hypr_env() -> bool {
    [
        "XDG_RUNTIME_DIR",
        "HYPRLAND_INSTANCE_SIGNATURE",
        "WAYLAND_DISPLAY",
    ]
    .iter()
    .all(|key| env::var_os(key).is_some_and(|s| !s.is_empty()))
}

fn run(raw: &[OsString]) -> Result<()> {
    let mut shell = Command::new("bash");
    shell.arg(env::var("DESKTOP_SHELL_ACTIONS")?);
    let mut action = |name: &'static str, args: &[&str]| exec(shell.arg(name).args(args));

    // Match command names as text, but pass file paths through unchanged.
    let words: Vec<_> = raw.iter().map(|s| s.to_string_lossy()).collect();
    let args: Vec<&str> = words.iter().map(|s| s.as_ref()).collect();
    let mut request = |params: &[&str]| {
        if !has_hypr_env() {
            return action("recover_hypr", &args);
        }
        ipc::request(params)
    };
    match args.as_slice() {
        [] | ["help" | "-h" | "--help"] => Ok(help::show("")),
        ["help-all"] => Ok(help::show("help-all")),
        ["debug", "lock-preview", "--help" | "-h"] => Ok(help::show("debug")),
        [topic, "-h" | "--help"] | ["help" | "-h" | "--help", topic] => Ok(help::show(topic)),
        ["--version"] => {
            println!(
                "desktop-shell {} ({})",
                env!("CARGO_PKG_VERSION"),
                env::var("DESKTOP_SHELL_EXECUTABLE")?
            );
            Ok(())
        }
        ["doctor"] => match config::load() {
            Ok(c) => exec(
                shell
                    .arg("doctor")
                    .arg(c.path)
                    .arg(c.browser_tabs.to_string()),
            ),
            Err(e) => exec(shell.arg("doctor").arg(e.to_string()).arg("invalid")),
        },
        [op @ ("start" | "stop" | "restart")] => {
            exec(Command::new("systemctl").args(["--user", op, "desktop-shell.service"]))
        }
        ["start", "--foreground"] => startup::run(false),
        ["status"] => action("status", &[]),
        ["status", "--json"] => ipc::status(),
        ["logs"] => exec(Command::new("journalctl").args([
            "--user-unit",
            "desktop-shell.service",
            "--no-pager",
            "-n",
            "200",
        ])),
        ["logs", "--follow" | "-f"] => exec(Command::new("journalctl").args([
            "--user-unit",
            "desktop-shell.service",
            "--follow",
        ])),

        ["debug", "ipc", "list"] => action("ipc", &["show"]),
        ["debug", "ipc", "call", target, method, ..]
            if !target.is_empty() && !method.is_empty() =>
        {
            action("ipc", &args[2..])
        }
        ["debug", "browser-tabs", "state-path"] => {
            println!(
                "{}/desktop-shell/browser-tabs.json",
                env::var("XDG_RUNTIME_DIR")?
            );
            Ok(())
        }
        ["center", "close"] => ipc::close("controlCenter", "close"),
        ["center", op @ ("open" | "toggle")] => ipc::open(&["controlCenter", op]),
        ["center", page @ ("wifi" | "audio" | "bluetooth" | "display")] => {
            ipc::open(&["controlCenter", &format!("{page}Page")])
        }
        ["wallpaper", "open"] => ipc::open(&["wallpaperPicker", "pick"]),
        ["wallpaper", "close"] => ipc::close("wallpaperPicker", "close"),
        ["launcher", "focus"] => ipc::open(&args),
        [target @ ("launcher" | "cheatsheet" | "network" | "tailscale" | "calendar"), "close"] => {
            ipc::close(target, "close")
        }
        ["launcher" | "cheatsheet" | "network" | "tailscale" | "calendar", "open" | "toggle"] => {
            ipc::open(&args)
        }
        ["power-menu", "open"] => ipc::open(&["desktopBar", "powerOpen"]),
        ["power-menu", "toggle"] => ipc::open(&["desktopBar", "powerToggle"]),
        ["power-menu", "close"] => ipc::close("desktopBar", "powerClose"),
        ["debug", "lock-preview", "close"] => ipc::close("lockPreview", "close"),
        ["debug", "lock-preview", op @ ("open" | "toggle")] => ipc::open(&["lockPreview", op]),
        ["debug", "lock-preview"] => Ok(help::show("debug")),
        [name @ ("launcher" | "clipboard" | "cheatsheet" | "alttab" | "calendar" | "power-menu"
        | "center" | "wallpaper" | "debug" | "network-control" | "bar" | "focus")] => {
            Ok(help::show(name))
        }
        ["alttab", op @ ("next" | "prev" | "left" | "right" | "up" | "down")] => {
            ipc::open(&["windowSwitcher", "alttab", op])
        }
        ["alttab", op @ ("commit" | "cancel")] => {
            let _ = ipc::call(None, &["windowSwitcher", op]);
            Ok(())
        }
        ["direction", dir @ ("l" | "r" | "u" | "d")] => {
            if !matches!(
                ipc::call(None, &["windowSwitcher", "direction", dir]),
                Ok(Some(_))
            ) {
                return action("direction", &[dir]);
            }
            Ok(())
        }

        ["display"]
        | ["display", "status" | "restore" | "reset"]
        | ["display", "apply" | "keep" | "rollback", _] => {
            if !has_hypr_env() {
                return action("recover_hypr", &args);
            }
            display::run(args.get(1).unwrap_or(&"status"), args.get(2).unwrap_or(&""))
        }
        ["clipboard", "close"] => ipc::close("clipboardHistory", "close"),
        ["clipboard", op @ ("open" | "toggle")] => ipc::open(&["clipboardHistory", op]),
        ["clipboard", "list"] => Ok(clipboard::list()?),
        ["clipboard", "wipe"] => exec(Command::new("cliphist").arg("wipe")),
        ["clipboard", "copy" | "delete", _] => action("clipboard", &args[1..]),

        ["network-control", "status" | "toggle", _] | ["network-control", "select", _, _] => {
            providers::run(args[1], args[2], args.get(3).copied())
        }
        ["network-control", "list"] => providers::list(),
        [domain @ ("audio" | "wifi" | "media" | "notifications" | "network")]
        | [domain @ ("audio" | "wifi" | "media" | "notifications" | "network"), "status"] => {
            request(&[domain, "status"])
        }
        ["audio", "volume", value] | ["audio", "volume", value, _] => {
            if !value.starts_with(|c: char| c.is_ascii_digit())
                || !value.bytes().all(|c| c.is_ascii_digit() || c == b'.')
                || !value.parse::<f64>().is_ok_and(|v| v <= 150.0)
            {
                invalid("volume must be a percentage from 0 to 150");
            }
            request(&[
                "audio",
                "command",
                "volume",
                args.get(3).unwrap_or(&"output"),
                value,
            ])
        }
        ["audio", "mute", value @ ("on" | "off" | "toggle")]
        | ["audio", "mute", value @ ("on" | "off" | "toggle"), _] => request(&[
            "audio",
            "command",
            "mute",
            args.get(3).unwrap_or(&"output"),
            value,
        ]),
        ["audio", "default", kind @ ("input" | "output"), target] if !target.is_empty() => {
            request(&["audio", "command", "default", target, kind])
        }
        ["wifi", op @ ("on" | "off" | "scan")] => request(&["wifi", "command", op, ""]),
        ["wifi", op @ ("connect" | "disconnect"), ssid] if !ssid.is_empty() => {
            request(&["wifi", "command", op, ssid])
        }
        ["media", "show"] => request(&["media", "showTrack"]),
        ["media", op @ ("play" | "pause" | "toggle" | "stop" | "next" | "previous"), ..]
            if args.len() <= 3 =>
        {
            request(&["media", "command", op, args.get(2).unwrap_or(&"active")])
        }
        ["dnd"] | ["dnd", "status"] => request(&["notifications", "status"]),
        ["dnd", "toggle"] => request(&["notifications", "toggleDnd"]),
        ["dnd", op @ ("on" | "off")] => request(&[
            "notifications",
            "setDnd",
            if *op == "on" { "true" } else { "false" },
        ]),
        ["notifications", "list" | "clear"] => request(&args),
        ["notifications", "dismiss", id] if !id.is_empty() => request(&args),
        ["tailscale"] | ["tailscale", "status"] => tailscale::snapshot("status"),
        ["tailscale", "ping", id] => tailscale::ping(id),
        ["tailscale", "send", id, _, ..] => tailscale::send(id, &raw[3..]),
        ["tailscale", "receive", name, _] => tailscale::receive(name, raw[3].as_ref()),
        ["brightness"] => brightness::run("get", None),
        ["brightness", op @ ("get" | "capabilities" | "up" | "down" | "idle-dim" | "idle-restore")] => {
            brightness::run(op, None)
        }
        ["brightness", "set", percent] => brightness::run("set", Some(percent)),

        ["bluetooth", op @ ("on" | "off")] => bluetooth::power(op),
        ["bluetooth", op @ ("pair" | "connect" | "disconnect" | "remove"), address] => {
            bluetooth::device(op, address)
        }
        ["volume", "up"] => exec(Command::new("pamixer").args(["-i", "2"])),
        ["volume", "down"] => exec(Command::new("pamixer").args(["-d", "2"])),
        ["volume", "mute"] => exec(Command::new("pamixer").arg("-t")),

        ["bar", "show"] => ipc::open(&["desktopBar", "reveal"]),
        ["bar", "hide"] => ipc::open(&["desktopBar", "conceal"]),
        ["focus", "on"] => ipc::focus(Some(true)),
        ["focus", "off"] => ipc::focus(Some(false)),
        ["focus", "status"] => ipc::focus(None),
        ["lock"] | ["internal", "session", "hibernate"] => {
            shell.env(
                "DESKTOP_SHELL_LOCK_KEYBOARD_INDEX",
                config::load()?.keyboard_index(),
            );
            exec(shell.args(["session", args.last().unwrap()]))
        }
        ["lock", "status" | "focus"] => action("lock", &args[1..]),
        ["system", "status"] => action("system", &[]),
        ["config"] | ["config", "path"] => {
            println!("{}", config::load()?.path.display());
            Ok(())
        }
        ["config", "show"] => {
            println!("{:#}", config::load()?.data);
            Ok(())
        }
        ["wallpaper", "reload" | "current" | "list"] | ["wallpaper", "preview" | "set", _] => {
            if args[1] != "preview" {
                config::load()?.wallpaper(&mut shell)?;
            }
            shell.arg("wallpaper").args(&raw[1..]);
            if !matches!(args[1], "preview" | "reload") {
                return exec(&mut shell);
            }
            // Validate the image before starting a missing shell.
            let output = shell.stderr(process::Stdio::inherit()).output()?;
            if !output.status.success() {
                process::exit(output.status.code().unwrap_or(1));
            }
            if args[1] == "preview" {
                let path = std::str::from_utf8(&output.stdout)?
                    .strip_suffix('\n')
                    .ok_or("missing wallpaper path")?;
                ipc::open(&["wallpaper", "preview", path])
            } else {
                ipc::open(&["wallpaper", "reload"])
            }
        }

        ["internal", "wait-ready"] => ipc::wait_ready(),
        ["internal", "lock-run"] if !has_hypr_env() => action("recover_hypr", &args),
        ["internal", "lock-run"] => startup::run(true),
        ["internal", "session", op @ ("sleep" | "capabilities" | "reboot" | "shutdown")] => {
            action("session", &[op])
        }
        ["internal", "bar", "vram"] => {
            shell.env(
                "DESKTOP_SHELL_BAR_SHOW_VRAM",
                config::bit(config::load()?.show_vram),
            );
            exec(shell.arg("vram"))
        }
        ["internal", "bar", "battery-analysis", sample] => action("battery", &[sample]),
        ["internal", "brightness", "watch"] => brightness::run("watch", None),
        ["internal", "bluetooth", "session"] => action("bluetooth_session", &[]),
        ["internal", "bluetooth", "session-close"] => bluetooth::power("session-close"),
        ["internal", "clipboard", "preview", _, _]
        | ["internal", "clipboard", "preview", _, _, "large"] => action("clipboard", &args[2..]),
        ["internal", "network", "snapshot", "link" | "details"] => {
            Ok(network::print_snapshot(args[3] == "details"))
        }
        ["internal", "network", op @ ("ping" | "public-ip")] => action("network", &[op]),
        ["internal", "tailscale", op @ ("peers" | "control-status")] => tailscale::snapshot(op),
        ["internal", "tailscale", "inbox", wait @ ("0" | "3600")] => tailscale::watch(wait),
        ["internal", "tailscale", "file-info", _, ..] => tailscale::file_info(&raw[3..]),
        [topic, ..] => help::usage(topic),
    }
}

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if let Err(e) = run(&args) {
        eprintln!("desktop-shell: {e}");
        process::exit(1);
    }
}
