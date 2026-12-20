use crate::invalid;

const SUMMARY: &str = "\
Usage: desktop-shell <command> [arguments]

Service    start  stop  restart  status  logs  doctor  --version
Surfaces   center  launcher  cheatsheet  calendar  power-menu  clipboard  wallpaper
Session    lock  bar  focus  alttab  direction  profile
Devices    audio  volume  brightness  bluetooth  display  media
Network    wifi  network  network-control  tailscale
History    notifications  dnd
Inspect    config  system  debug

Use desktop-shell <command> --help for examples or help-all for every topic.
Opening a surface may start the shell. Closing one never does.
Structured queries print JSON. Exit 2 means invalid usage; 3 means unavailable IPC or inactive service.";

const TOPICS: &[(&str, &str)] = &[
    ("start stop restart logs doctor", "start [--foreground] | stop | restart | logs [-f|--follow] | doctor
Manage desktop-shell.service, not the machine. doctor checks configuration, IPC and the browser bridge.
Example: desktop-shell logs --follow"),
    ("status", "status [--json]
Plain status checks the service (exit 3 if inactive). JSON also reports IPC readiness and build identity.
Example: desktop-shell status --json"),
    ("center", "center <open|close|toggle|wifi|audio|bluetooth|display>
Open Control Center or jump to a page. Example: desktop-shell center wifi"),
    ("launcher", "launcher <open|close|toggle|focus>
Search applications or focus existing windows and tabs. Example: desktop-shell launcher focus"),
    ("cheatsheet calendar power-menu", "<cheatsheet|calendar|power-menu> <open|close|toggle>
Open a keyboard-accessible surface. Example: desktop-shell power-menu open"),
    ("clipboard", "clipboard <open|close|toggle|list|copy ID|delete ID|wipe>
list includes private content; wipe clears all history. Example: desktop-shell clipboard copy 123"),
    ("wallpaper", "wallpaper <open|close|list|current|set PATH|preview PATH|reload>
set saves the selection; preview is temporary. Example: desktop-shell wallpaper reload"),
    ("lock", "lock [status|focus]
Wait for compositor confirmation. Example: desktop-shell lock status (false means unconfirmed)"),
    ("bar", "bar <show|hide>
Change visibility without saving focus mode. Example: desktop-shell bar show"),
    ("focus", "focus <on|off|status>
Persist focus mode. Example: desktop-shell focus status (barVisible is null if the shell is absent)"),
    ("alttab", "alttab <next|prev|left|right|up|down|commit|cancel>
Move the overview selection, then commit or cancel. Example: desktop-shell alttab next"),
    ("direction", "direction <l|r|u|d>
Move the overview selection or compositor focus. Example: desktop-shell direction l"),
    ("profile", "profile [list|status ID|apply ID]
Apply asynchronously or inspect current window placement. Example: desktop-shell profile status work"),
    ("audio", "audio [status]
       desktop-shell audio volume PERCENT [TARGET]
       desktop-shell audio mute <on|off|toggle> [TARGET]
       desktop-shell audio default <output|input> TARGET
Target output (default), input, or a unique PipeWire name or ID. Volume 0–150 preserves mute.
Writes report acceptance, not completion. Example: desktop-shell audio mute on input"),
    ("volume", "volume <up|down|mute>
Step output by 2% or toggle mute without the service. Example: desktop-shell volume up"),
    ("brightness", "brightness [capabilities|get|set PERCENT|up|down|idle-dim|idle-restore]
Use a backlight or DDC/CI. Idle actions are for the idle daemon. Example: desktop-shell brightness set 65"),
    ("bluetooth", "bluetooth <on|off|pair ADDRESS|connect ADDRESS|disconnect ADDRESS|remove ADDRESS>
Pairing also trusts and connects. Example: desktop-shell center bluetooth"),
    ("display", "display [status|apply JSON|keep TOKEN|rollback TOKEN|restore|reset]
Unconfirmed changes revert after 20 seconds. Example: desktop-shell display status"),
    ("media", "media [status|show]
       desktop-shell media <play|pause|toggle|stop|next|previous> [PLAYER]
show repeats the Now Playing popup without changing playback.
Use the active player or a full MPRIS bus name. Example: desktop-shell media pause"),
    ("wifi", "wifi [status|on|off|scan|connect SSID|disconnect SSID]
Scan for 15 seconds. Connect saved networks only; off may disconnect this machine.
Example: desktop-shell wifi connect 'Home Wi-Fi'"),
    ("network", "network [status|open|close|toggle]
Status reads cached data. Opening probes 1.1.1.1 and queries https://ip.me for the public IP.
Example: desktop-shell network status"),
    ("network-control", "network-control <list|status ID|toggle ID|select ID PROFILE>
Discover configured providers and their operations. Example: desktop-shell network-control list"),
    ("tailscale", "tailscale [status|open|close|toggle|ping PEER|send PEER FILE...|receive NAME DESTINATION]
Use peer IDs from status. receive replaces the absolute destination after a complete download.
Example: desktop-shell tailscale send PEER report.pdf"),
    ("dnd", "dnd [status|on|off|toggle]
Read or persist do-not-disturb. Example: desktop-shell dnd toggle"),
    ("notifications", "notifications [status|list|clear|dismiss ID]
Status reports DND and count. Only list returns notification text. Example: desktop-shell notifications list"),
    ("config", "config [path|show]
Inspect the selected configuration file. Example: desktop-shell config show"),
    ("system", "system status
Inspect NixOS generation metadata. Example: desktop-shell system status"),
    ("debug", "debug ipc list
       desktop-shell debug ipc call TARGET METHOD [ARGS...]
       desktop-shell debug lock-preview <open|close|toggle>
       desktop-shell debug browser-tabs state-path
Unstable diagnostic interfaces. The preview does not lock the session. Example: desktop-shell debug ipc list"),
];

fn topic(name: &str) -> Option<&'static str> {
    TOPICS
        .iter()
        .find(|(names, _)| names.split_whitespace().any(|n| n == name))
        .map(|(_, text)| *text)
}

pub fn show(name: &str) {
    match name {
        "" | "help" => println!("{SUMMARY}"),
        "help-all" => {
            println!("{SUMMARY}");
            for (_, text) in TOPICS {
                println!("\nUsage: desktop-shell {text}");
            }
        }
        name => println!(
            "Usage: desktop-shell {}",
            topic(name).unwrap_or_else(|| usage(name))
        ),
    }
}

pub fn usage(name: &str) -> ! {
    if let Some(text) = topic(name) {
        invalid(&format!(
            "invalid arguments for {name}\nUsage: desktop-shell {text}"
        ));
    }
    invalid(&format!(
        "unknown command: {name}\nRun desktop-shell help for usage."
    ))
}
