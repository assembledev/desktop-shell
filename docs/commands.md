# Commands

`desktop-shell` is the single public executable. It manages the user service,
opens shell surfaces, and provides the operations intended for Hyprland
keybindings.

Run `desktop-shell help` for the primary interface, `desktop-shell <command>
--help` or `desktop-shell help <command>` for a topic, and `desktop-shell
help-all` for all topics. Help works without a valid configuration or running
session.
Structured queries print JSON. `audio`, `wifi`, `media`, `network status`, `dnd`,
`notifications`, and `profile status` read the running shell's models. They do
not start the service. Missing or invalid replies from these models exit with
status 3. A bare state query such as `audio` means `audio status`. Use explicit
actions for surfaces: `launcher` shows help; `launcher open` opens it.

## Lifecycle

| Command | Description |
| --- | --- |
| `desktop-shell start` | Start `desktop-shell.service` |
| `desktop-shell start --foreground` | Run Quickshell in the current terminal |
| `desktop-shell stop` | Stop the user service |
| `desktop-shell restart` | Restart the user service |
| `desktop-shell --version` | Print CLI version and build path |
| `desktop-shell status` | Print the service state |
| `desktop-shell status --json` | Inspect service activity, IPC readiness and running build |
| `desktop-shell logs` | Show the last 200 service log lines |
| `desktop-shell logs --follow` | Follow service logs |
| `desktop-shell doctor` | Check configuration, service, shell IPC, and browser-tab readiness |

`status` returns success only while the service is active; an inactive service
returns status `3`. `doctor` reports each check separately and returns non-zero
when configuration is invalid, a prerequisite is missing, the service is inactive,
shell IPC is unavailable, or enabled browser-tab state is inconsistent. Probes
have bounded timeouts and do not initialize runtime state. A closed browser is
reported as disconnected without failing an otherwise healthy shell. See
[browser-tab diagnostics](browser-tabs.md) for bridge states.

`status --json` reports `service` (systemd state) and `ready` (responsive shell IPC)
separately. Compare the CLI's `version` and `build` with `running`. `matches` compares
the exact build paths, not just version numbers. Both `running` and `matches` are
null when the running build cannot identify itself. A foreground shell can be
ready without an active service.

## Shell surfaces

Opening or toggling a surface may start the service. A close request never
starts it. Closing an absent shell succeeds; other IPC failures are errors.

### Control center

```console
$ desktop-shell center toggle
$ desktop-shell center open
$ desktop-shell center close
$ desktop-shell center wifi
$ desktop-shell center bluetooth
$ desktop-shell center display
$ desktop-shell center audio
```

Use a page name to open the corresponding controls directly. `center display`
opens connected outputs and layouts; `center audio` opens devices and streams.

The [user guide](user-guide.md#use-the-bar-and-control-center) covers page
controls. Unconfirmed changes revert after 20 seconds. **Keep** checks the
connected displays and applied settings before saving a layout for that
display set. If confirmation fails, you can still revert the test. **Reset
layout** removes the saved layout and reloads the compositor's startup rules.

If the shell reports an unreadable or unsupported profile file, it leaves
the file intact. Back up `$XDG_STATE_HOME/desktop-shell/displays/profiles.json`
before repairing it or moving it aside to start with an empty profile list.

On NixOS, the footer shows the running closure's local-store registration time
and whether it matches a retained system generation (`switch`) or differs
(`test`). This is inferred from current store state, not a rebuild history.
`desktop-shell system status` exposes the same read-only result through
the host Nix CLI and local Nix daemon, without network access. If the daemon or
its metadata API is unavailable, the date remains unavailable.

### Network

The network popover shows the active Wi-Fi or Ethernet uplink, addresses,
gateways, DNS, link rate, and current traffic. Click an address to copy it;
click the connection header to open Wi-Fi settings.

Opening the popover immediately requests details. Device, route, address and
IP configuration changes trigger a refresh. Traffic and ping refresh every
two seconds while open. Ping targets
`1.1.1.1` through normal routing, including VPNs. Public IPv4 is queried from
`https://ip.me` on opening and every 30 seconds while open; that service sees
your public or VPN egress IP. Closing the popover stops probes and clears its
public address and traffic baseline. Missing ping or public-address data is
reported separately from link connectivity.

```console
$ desktop-shell network open
$ desktop-shell network close
$ desktop-shell network toggle
$ desktop-shell network status
```

`status` reads the shared model without starting probes or the service.
Connection details are cached and may be absent until the popover is opened.
The bar tracks the uplink through device and default route changes even while
the popover is closed. Networking requires a running NetworkManager;
the package supplies the read-only command-line tools used for details.

### Launcher

```console
$ desktop-shell launcher toggle
$ desktop-shell launcher open
$ desktop-shell launcher focus
$ desktop-shell launcher close
```

`focus` opens the launcher in existing-window and browser-tab mode. Application
launches and usage history stay inside the shell's native model rather than
round-tripping through the CLI backend.

Configured profiles are available as `@<name>` launcher results. Applying one
launches missing applications directly on their declared workspaces with native
silent placement and no initial focus, then moves existing matching windows
there without following them. Later application activation requests remain
enabled.

```console
$ desktop-shell profile list
$ desktop-shell profile apply <name>
$ desktop-shell profile status <name>
```

`profile list` reads configuration without the shell. `apply` starts the service
if needed and returns when the launcher accepts the request, not when every
window has opened. `status` uses current Hyprland windows without requesting a
new snapshot. It reports `id`, `entriesReady`, `open`, `placed`, `total`, `converged`,
`applying`, and `queued`.

### Window switcher

```console
$ desktop-shell alttab next
$ desktop-shell alttab prev
$ desktop-shell alttab left
$ desktop-shell alttab right
$ desktop-shell alttab up
$ desktop-shell alttab down
$ desktop-shell alttab commit
$ desktop-shell alttab cancel
$ desktop-shell direction l
$ desktop-shell direction r
$ desktop-shell direction u
$ desktop-shell direction d
```

Bind `next` and `prev` to Alt-Tab presses and `commit` to Alt release. A
direction command moves the selection while the overview is open. With the
overview closed, the shell cycles tiled windows on a Focus workspace. Left and
Up go back, and Right and Down go forward. Other layouts and the fallback when
the shell is stopped use Hyprland's directional focus.

The `alttab left|right|up|down` actions open the overview and move its highlight
using the overview's arrow navigation. Selection stops at a boundary. Focus
changes when the selection is committed. For keybindings, use [ordered Hyprland events](keybindings.md#hyprland-lua-example).
Scripts can send sequential directional
steps followed by `alttab commit` on release or `alttab cancel` on interruption.

### Other surfaces

| Command | Description |
| --- | --- |
| `desktop-shell cheatsheet toggle` | Toggle the keybinding reference |
| `desktop-shell calendar open` | Open the calendar |
| `desktop-shell power-menu open` | Show power actions without executing one |
| `desktop-shell wallpaper open` | Open the wallpaper picker |
| `desktop-shell lock` | Start or refocus the lock screen; wait for compositor confirmation, failing if unconfirmed within 10 seconds after startup |
| `desktop-shell lock status` | Print `true` only when the compositor has confirmed the session lock, otherwise `false` |
| `desktop-shell clipboard open` | Open clipboard history |
| `desktop-shell clipboard close` | Close clipboard history |
| `desktop-shell clipboard toggle` | Toggle clipboard history |
| `desktop-shell clipboard list` | List clipboard entries, including private content |
| `desktop-shell clipboard copy <id>` | Copy an entry |
| `desktop-shell clipboard delete <id>` | Remove an entry |
| `desktop-shell clipboard wipe` | Clear the entire history |
| `desktop-shell focus on` | Hide the bar and persist focus mode |
| `desktop-shell focus off` | Leave focus mode and show the bar |
| `desktop-shell bar show` | Reveal the bar |
| `desktop-shell bar hide` | Conceal the bar |
| `desktop-shell focus status` | Report persisted `enabled` and live `barVisible` (null if absent) |

Calendar, power menu and cheat sheet support `open`, `close` and `toggle`.
Bar visibility can change independently of the saved focus mode.

## Audio, Wi-Fi, media and notifications

### Audio

```console
$ desktop-shell audio status
$ desktop-shell audio volume 35
$ desktop-shell audio mute on input
$ desktop-shell audio volume 60 <node-name-or-id>
$ desktop-shell audio default output <node-name-or-id>
```

The target defaults to `output`; `input` selects the default microphone. Exact
node names and current PipeWire node IDs address other devices or application
streams. IDs are session-local and names may change after device replacement;
query the current nodes before targeting one. Missing or ambiguous targets fail.

Volume uses percentages from 0 to 150 and preserves mute. `audio mute` accepts
`on`, `off`, or `toggle`. Default-device selection accepts `output` or `input`
and only a hardware/device node of that direction. It changes the PipeWire
preference. Existing application streams may keep their current routing.

`audio status` lists defaults, devices and streams with IDs, readiness, volume
and mute state. It tracks all nodes for five seconds. Writes target one node
and return `{accepted:true,...}` without polling for a state change. Inspect
status separately to check the resulting state.

### Wi-Fi

```console
$ desktop-shell wifi status
$ desktop-shell wifi scan
$ desktop-shell wifi on
$ desktop-shell wifi connect "Saved network"
$ desktop-shell wifi disconnect "Saved network"
```

These commands use the control center's NetworkManager adapter and network
model. `status` includes availability, hardware block, radio state, current
SSID, signal, busy/scanning state and cached networks. Signals are percentages.

`scan` enables discovery for 15 seconds, then releases it unless the Wi-Fi page
still needs scanning. `connect` accepts a unique visible saved SSID; authenticate
new networks through `center wifi`. No password is accepted on the command line.
`off` disables Wi-Fi and may disconnect this machine.

Actions return `{accepted:true,...}` for the request. Connection, radio and
scan completion are asynchronous; inspect `status` for the resulting state.
A disabled, blocked, busy or unavailable adapter produces a clear error.

### Media

```console
$ desktop-shell media status
$ desktop-shell media show
$ desktop-shell media pause
$ desktop-shell media next org.mpris.MediaPlayer2.example
```

`show` repeats the [Now Playing popup](user-guide.md#use-the-bar-and-control-center)
for the current track without changing playback. It restarts the usual timer
and respects Do Not Disturb and open panels. It fails if there is no current track.

Controls are `play`, `pause`, `toggle`, `stop`, `next`, and `previous`. The
optional player is its exact MPRIS D-Bus name; omission selects the same active
player as the shell. The shell excludes the `playerctld` proxy from queries
and controls. Queries expose track metadata, playback, position/length
in seconds when supported, and supported controls. Unsupported actions fail.
Actions acknowledge the request with `{accepted:true,...}`; query playback
state separately to observe completion.

### DND and notification history

```console
$ desktop-shell dnd status
$ desktop-shell dnd on
$ desktop-shell dnd off
$ desktop-shell dnd toggle
$ desktop-shell notifications status
$ desktop-shell notifications list
$ desktop-shell notifications dismiss <id>
$ desktop-shell notifications clear
```

DND commands share the UI's persisted preference and return `{dnd,count}`.
`dnd toggle` flips it in one operation in the shell.
Notification text is returned only by explicit `list`, with IDs, application,
summary, body and capture time in epoch milliseconds. History excludes transient
notifications. `dismiss` addresses a current ID and fails when it no longer
exists. `clear` uses the UI's existing undo window and final-dismiss behavior.

### Battery warnings

While discharging, the battery turns yellow at the configured low percentage
and red at the critical percentage (30% and 15% by default). Yellow
produces a silent, low-urgency popup that expires normally. Red produces a
critical notification with sound and a popup that stays until dismissed or
charging starts. Both respect DND: they remain in history without a popup or
sound while DND is on.

Each level warns once per discharge cycle, including when the shell starts
with a low battery. Starting at red skips the yellow warning. Charging rearms
the warnings and removes the previous battery notification. Systems without a
battery do not emit warnings.

The bar and lock screen receive native UPower updates. External power without
active charging (including charge limits) clears discharge warnings. The detail
panel uses UPower for remaining time and current draw; last-hour and since-boot
averages cover observed discharge intervals, excluding sleep and charging.

The power menu offers Hibernate on laptops when logind reports it available.
Availability is checked when the menu opens. The action confirms the compositor
lock before requesting `systemctl hibernate`; the host owns resume storage and
automatic critical-battery actions.

## Volume shortcuts and brightness

Volume shortcuts use `pamixer` on the default output even when the shell is stopped:

```console
$ desktop-shell volume up
$ desktop-shell volume down
$ desktop-shell volume mute
```

Brightness uses a kernel backlight when one is usable, then DDC/CI when a
writable monitor is detected:

```console
$ desktop-shell brightness capabilities
$ desktop-shell brightness get
$ desktop-shell brightness set 65
$ desktop-shell brightness up
$ desktop-shell brightness down
```

For kernel backlights, `capabilities` includes the current `percent`
(or `null` if the read failed). The UI follows udev change events.

For DDC/CI, `capabilities` includes `valuePath`, the atomically updated
brightness cache. `get` initializes it; brightness writes update it. The UI
and `brightness watch` follow file changes without polling.

`idle-dim` and `idle-restore` are intended for an idle daemon. Restore returns
to the exact value captured by the preceding dim operation.

## Wallpaper operations

These commands expose the wallpaper picker and background selection to scripts.

| Command | Description |
| --- | --- |
| `desktop-shell wallpaper open` | Open the picker |
| `desktop-shell wallpaper close` | Close the picker |
| `desktop-shell wallpaper list` | List images in the configured wallpaper directory |
| `desktop-shell wallpaper current` | Print the selected wallpaper path |
| `desktop-shell wallpaper set <path>` | Select and apply an image |
| `desktop-shell wallpaper reload` | Reapply the selected image |
| `desktop-shell wallpaper preview <path>` | Apply a transient picker preview |

The picker scans the configured wallpaper directory recursively and skips
`.svg` and `.svgz` files. It waits for every connected output to load the image
before saving it. When invoked directly, `set` accepts an explicit readable
image path, saves it atomically, and lets the shell load it asynchronously.
`reload` re-reads the saved selection. Optional greeter synchronization is best
effort.

## Configuration and IPC

```console
$ desktop-shell config path
$ desktop-shell config show
$ desktop-shell debug ipc list
$ desktop-shell debug ipc call <target> <method> [arguments...]
$ desktop-shell debug lock-preview open
$ desktop-shell debug lock-preview close
```

`config show` prints the selected configuration. The `debug` interfaces can change
with the QML implementation. Lock preview **does not lock** the session. Use
named public commands in bindings and scripts; `internal` helpers are private
to the service and its UI.

## Configured network controls

Each bar network control has a configured ID. Use it to query or toggle the
provider:

```console
$ desktop-shell network-control list
$ desktop-shell network-control status <id>
$ desktop-shell network-control toggle <id>
$ desktop-shell network-control select <id> <profile-id>
```

`list` returns IDs, labels and supported operations without running a provider
or exposing its commands. `status` reads the selected provider and `toggle`
requests its state change.
[Network controls](configuration.md#network-controls) supports built-in Tailscale,
system-service providers and custom command pairs. Tailscale reads LocalAPI and
uses the existing operator's CLI rights; an inactive daemon requires the configured
`tailscaled-start` helper action. Service providers inspect system units and run
their explicit start, stop or retry argv. Custom providers run the corresponding
argv pair. Configure the required permissions in NixOS.

`select` is available for custom providers with `selectCommand`. It validates the
profile against a fresh provider status response and appends its ID to that argv
prefix. The provider determines how selection changes the connection.

## Browser bridge

```console
$ desktop-shell debug browser-tabs state-path
```

This prints the runtime snapshot path. `browser-tabs activate ...` is an
internal launcher-to-extension protocol. See [Browser tabs](browser-tabs.md)
for installation and privacy details.

## Tailscale peers and Taildrop

```console
$ desktop-shell tailscale status
$ desktop-shell tailscale open
$ desktop-shell tailscale close
$ desktop-shell tailscale toggle
$ desktop-shell tailscale ping <peer-id>
$ desktop-shell tailscale send <peer-id> <file> [files...]
$ desktop-shell tailscale receive <inbox-name> <absolute-destination>
```

`status` reads daemon status, peer addresses, tags, routes, Taildrop
eligibility, and waiting files. Use a peer's stable `id` for `ping` and `send`.
Status queries and file transfers work without a running shell.

`ping` probes the peer and returns its route and latency: direct, DERP relay,
or peer relay. A peer's online flag means it is connected to Tailscale's
control plane; a failed probe leaves that flag unchanged.

Click the Tailscale bar item to open the panel. Its header switch controls
the connection. Click a device name or address to copy it. Click the rest
of the row to expand connection details. From the keyboard, use Up and Down
to select a peer, Enter to expand it and Esc to go back.

The popup refreshes peers every two seconds while open. With a Tailscale
provider configured, it also refreshes every 15 seconds while closed. Only the
selected online peer is probed, every two seconds while open. Expired probe
results appear as unavailable.

### Send and receive files

`send` checks eligibility before each file and prints one JSON result per
completed upload. Cancelling stops the remaining uploads; completed files
remain at the destination. Each batch belongs to one recipient. Retrying or
resuming skips completed files. The activity row above the devices reopens the transfer
even if the recipient goes offline.

Received files appear in the popup's inbox. Select a file to choose its save
location, or use **Save all** to save the current inbox in order. Each file gets
a separate destination prompt. New arrivals can be saved afterward. Cancelling
or a save failure stops the remaining prompts; failures produce a notification.
Repeated Save requests join the queue without duplicating files. If another
panel replaces Taildrop, its save dialog stays open. Finishing the dialog does
not reopen Taildrop.

`receive` requires an absolute destination. It downloads to a temporary file,
then replaces the destination atomically. The graphical chooser asks before
overwriting an existing file. The inbox copy is removed after saving succeeds;
if that acknowledgement fails, the saved file remains and the inbox may still
contain a copy.

### Inbox notifications

New files produce Tailscale notifications even when the popup is closed.
The **Save** action opens the destination chooser directly. A notification for
several files saves them in order using the same queue. Notifications follow
the shell's DND, sound, and history settings.

An empty inbox uses the daemon's blocking `AwaitWaitingFiles` request. Once it
contains files, the shell refreshes it every 15 seconds while closed and every
two seconds while open. Failed reads retry with delays from two to 30 seconds.
Files already present at startup produce no notification. Repeated reads and
temporary daemon failures do not repeat alerts; removing and receiving a file
again can produce a new alert. Files remain in the inbox until saved.

## Exit status

Invalid usage returns `2`. Model errors return `1`; unavailable or invalid
model IPC returns `3`. An accepted request does not guarantee completion.
Device commands can also return the underlying tool's failure status.
