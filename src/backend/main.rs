mod clipboard;
mod display;
mod network;
mod providers;
mod tailscale;

use std::ffi::OsString;
use std::os::unix::process::CommandExt;
use std::process::{self, Command};
use std::{env, error::Error};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn invalid(message: &str) -> ! {
    eprintln!("desktop-shell: {message}");
    process::exit(2)
}

fn exec(command: &mut Command) -> Result<()> {
    Err(command.exec().into())
}

fn run(raw: &[OsString]) -> Result<()> {
    let mut shell = Command::new("bash");
    shell.arg(env::var("DESKTOP_SHELL_ACTIONS")?);
    let mut action = |name: &'static str, args: &[&str]| exec(shell.arg(name).args(args));

    // Match command names as text, but pass file paths through unchanged.
    let words: Vec<_> = raw.iter().map(|s| s.to_string_lossy()).collect();
    let args: Vec<&str> = words.iter().map(|s| s.as_ref()).collect();
    match args.as_slice() {
        [] => action("help", &[]),
        [topic, "-h" | "--help"] => action("help", &[topic]),
        ["help" | "-h" | "--help", ..] if args.len() <= 2 => action("help", &args[1..]),
        ["help-all"] => action("help_all", &[]),
        ["doctor"] => action("doctor", &[]),
        [op @ ("start" | "stop" | "restart")] => {
            exec(Command::new("systemctl").args(["--user", op, "desktop-shell.service"]))
        }
        ["start", "--foreground"] | ["run"] => action("run", &[]),
        ["status"] => action("status", &[]),
        ["wait-ready"] => action("wait_ready", &[]),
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

        ["ipc", "list"] => action("ipc", &["show"]),
        ["ipc", "call", target, method, ..] if !target.is_empty() && !method.is_empty() => {
            action("ipc", &args[1..])
        }
        [op @ ("open" | "close" | "toggle")] => action("call", &["controlCenter", op]),
        ["wifi-page"] => action("call", &["controlCenter", "wifiPage"]),
        ["audio-page"] => action("call", &["controlCenter", "audioPage"]),
        ["bluetooth-page"] => action("call", &["controlCenter", "bluetoothPage"]),
        ["display-page"] => action("call", &["controlCenter", "displayPage"]),
        ["pick"] => action("call", &["wallpaperPicker", "pick"]),
        ["wallpaper-close"] => action("call", &["wallpaperPicker", "close"]),
        [target @ ("cheatsheet" | "launcher")] => action("call", &[target, "toggle"]),
        ["launcher", "focus"]
        | ["launcher" | "cheatsheet" | "network" | "tailscale", "open" | "close" | "toggle"] => {
            action("call", &args)
        }
        ["lock-preview"] => action("call", &["lockPreview", "toggle"]),
        ["lock-preview", op @ ("open" | "close" | "toggle")] => {
            action("call", &["lockPreview", op])
        }
        ["alttab"] => action("call", &["windowSwitcher", "alttab", "next"]),
        ["alttab", op @ ("next" | "prev" | "left" | "right" | "up" | "down")] => {
            action("call", &["windowSwitcher", "alttab", op])
        }
        ["alttab", op @ ("commit" | "cancel")] => action("end_switch", &[op]),
        ["direction", dir @ ("l" | "r" | "u" | "d")] => action("direction", &[dir]),

        ["display"]
        | ["display", "status-json" | "restore" | "reset"]
        | ["display", "apply" | "keep" | "rollback", _] => {
            let missing = |key| env::var_os(key).is_none_or(|v| v.is_empty());
            if missing("XDG_RUNTIME_DIR")
                || missing("HYPRLAND_INSTANCE_SIGNATURE")
                || missing("WAYLAND_DISPLAY")
            {
                return action("recover_display", &args[1..]);
            }
            display::run(
                args.get(1).unwrap_or(&"status-json"),
                args.get(2).unwrap_or(&""),
            )
        }
        ["clipboard"] => action("call", &["clipboardHistory", "toggle"]),
        ["clipboard", op @ ("open" | "close" | "toggle" | "refresh")] => {
            action("call", &["clipboardHistory", op])
        }
        ["clipboard", "list-json"] => Ok(clipboard::list()?),
        ["clipboard", "wipe"] => exec(Command::new("cliphist").arg("wipe")),
        ["clipboard", "copy" | "delete", _] | ["clipboard", "preview", _, _] => {
            action("clipboard", &args[1..])
        }

        ["network", "snapshot"] | ["network", "snapshot", "link"] => {
            Ok(network::print_snapshot(false))
        }
        ["network", "snapshot", "details"] => Ok(network::print_snapshot(true)),
        ["network", "rescan", device] if !device.is_empty() => exec(
            Command::new("nmcli")
                .args(["--wait", "4", "device", "wifi", "rescan", "ifname", device]),
        ),
        ["network", op @ ("ping" | "public-ip")] => action("network", &[op]),
        ["network-control", "status" | "toggle", _] | ["network-control", "select", _, _] => {
            providers::run(args[1], args[2], args.get(3).copied())
        }
        ["audio" | "wifi" | "media" | "dnd" | "notifications", ..]
        | ["network"]
        | ["network", "status-json"] => action("runtime", &args),
        ["tailscale"] => tailscale::snapshot("status-json"),
        ["tailscale", action @ ("status-json" | "peers-json" | "control-status-json")] => {
            tailscale::snapshot(action)
        }
        ["tailscale", "inbox-json", wait @ ("0" | "3600")] => tailscale::watch(wait),
        ["tailscale", "ping", id] => tailscale::ping(id),
        ["tailscale", "file-info", _, ..] => tailscale::file_info(&raw[2..]),
        ["tailscale", "send-file", id, _] => tailscale::send(id, &raw[3..], false),
        ["tailscale", "send", id, _, ..] => tailscale::send(id, &raw[3..], true),
        ["tailscale", "receive", name, _] => tailscale::receive(name, raw[3].as_ref()),
        ["brightness"] => action("brightness", &["get"]),
        ["brightness", "get" | "backend" | "capabilities-json" | "watch" | "up" | "down" | "idle-dim"
        | "idle-restore" | "set"]
        | ["brightness", "set", _] => action("brightness", &args[1..]),
        ["bluetooth"] => action("bluetooth", &["status-json"]),
        ["bluetooth", "status-json" | "devices-json" | "on" | "off" | "session" | "session-close"
        | "discover"]
        | ["bluetooth", "pair" | "connect" | "disconnect" | "remove", _] => {
            action("bluetooth", &args[1..])
        }
        ["volume", "up"] => exec(Command::new("pamixer").args(["-i", "2"])),
        ["volume", "down"] => exec(Command::new("pamixer").args(["-d", "2"])),
        ["volume", "mute"] => exec(Command::new("pamixer").arg("-t")),
        ["sound", "notification"] => action("notification_sound", &[]),

        ["bar", "show"] => action("call", &["desktopBar", "reveal"]),
        ["bar", "hide"] => action("call", &["desktopBar", "conceal"]),
        ["bar", "calendar"] => action("call", &["calendar", "toggle"]),
        ["bar", "session", op @ ("lock" | "hibernate" | "sleep" | "capabilities" | "restart" | "shutdown")] => {
            action("session", &[op])
        }
        ["bar", "vram-json"] => action("vram", &[]),
        ["bar", "battery-analysis", sample] => action("battery", &[sample]),
        ["bar", "restore"] | ["focus"] => action("focus", &["restore"]),
        ["focus", op @ ("on" | "off" | "restore")] => action("focus", &[op]),
        ["lock"]
        | ["lock", "lock" | "status" | "focus"]
        | ["lock-run"]
        | ["lock-keyboard", "set", _, _] => action("lock", &args),
        ["power"] | ["power", "status-json"] => action("power", &[]),
        ["power", "set", profile] => action("power", &[profile]),
        ["system", op @ ("status-json" | "watch")] => action("system", &[op]),
        ["config"] | ["config", "path" | "show"] => action("config", &args[1..]),
        ["apply" | "current" | "list-json"] | ["preview" | "set", _] => {
            exec(shell.arg("wallpaper").args(raw))
        }
        ["profile"] | ["profile", "list-json"] => action("profiles", &[]),
        ["profile", "apply", _] | ["profile", "apply", _, "--wait"] => {
            action("apply_profile", &args[2..])
        }
        ["profile", "status-json", id] if !id.is_empty() => action("profile_status", &[id]),
        ["browser-tabs", "activate", _, _, _] => exec(
            Command::new(env::var("DESKTOP_SHELL_BROWSER_BRIDGE")?)
                .arg("activate")
                .args(&args[2..]),
        ),
        ["browser-tabs", "state-path"] => {
            println!(
                "{}/desktop-shell/browser-tabs.json",
                env::var("XDG_RUNTIME_DIR")?
            );
            Ok(())
        }
        [topic, ..] => action("usage", &[topic]),
    }
}

fn main() {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if let Err(e) = run(&args) {
        eprintln!("desktop-shell: {e}");
        process::exit(1);
    }
}
