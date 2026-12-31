# Architecture

Desktop Shell combines Quickshell surfaces, a command backend, and Nix modules.
The package builds them from one source tree and passes generated configuration
to the runtime. Hyprland is the compositor integration.

## Processes and lifecycle

`desktop-shell.service` runs `desktop-shell start --foreground`, which starts `src/shell.qml`.
That process owns bars, the launcher and switcher, the control center and
notification server, clipboard and wallpaper pickers, and media notifications.
Its systemd lifetime follows the configured graphical-session target.

The PAM lock runs separately from `src/lock.qml`. The optional greetd greeter
starts `src/greeter.qml` under Cage. Both use the shared `LockView.qml`
presentation with their own authentication and lifecycle. Restarting the
ordinary shell leaves the lock process independent. See
[Session lock](lock-security.md) and [Login greeter](greeter.md).

Applications launch through `uwsm app --` into separate user units. They must
outlive a shell restart.

## Code owners

| Area | Owner |
| --- | --- |
| Entry points | `src/shell.qml`, `src/lock.qml`, `src/greeter.qml` |
| UI and interaction | `src/modules/` |
| Command entry point | `src/backend/main.rs` |
| Clipboard list conversion and network snapshots | `src/backend/clipboard.rs` and `src/backend/network.rs` (Rust) |
| Network controls, Tailscale and Taildrop | `src/backend/providers.rs` and `src/backend/tailscale/` |
| Brightness and Bluetooth | `src/backend/brightness.rs`, `src/backend/brightness/ddc.rs` and `src/backend/bluetooth.rs` |
| Display layouts, profiles and rollback | `src/backend/display/` (Rust) |
| Configuration and Quickshell startup | `src/backend/config.rs` and `src/backend/startup.rs` |
| Shell actions | `src/backend/actions.sh` and `src/backend/lib/` |
| Compositor helpers | `src/hyprland/` |
| Package and runtime dependencies | `nix/package.nix` |
| User configuration and services | `nix/home-manager-module.nix` |
| System PAM and greeter | `nix/nixos-module.nix` |
| Browser bridge | `browser-extension/`, `nix/browser-tab-bridge.nix` |

The Rust executable validates commands and handles structured data. It
replaces itself with Bash for shell actions. QML calls packaged tools directly
when no shell logic is needed. The service and QML use private `internal`
commands for tasks such as startup checks, subscriptions and device sessions.

Keep presentation and interaction state in QML. Use the backend for device
commands, file operations, environment discovery, and validated display
transactions. Nix modules own durable policy, packages, and service setup.
Runtime observations such as windows, devices, audio nodes, and output geometry
come from their live services.

## Hyprland

`HyprlandAdapter.qml` centralizes compositor operations. Authoritative
`j/clients` snapshots from Hyprland's request socket supply window identity and
geometry. The bar and lock indicators use the same socket reader to query
`j/devices` on keyboard layout changes. Quickshell supplies change events. The bars and
switcher share the desktop-entry identity index in `ApplicationIndex.qml`.
`LauncherSearch.js` indexes visible applications and clients when they change,
then filters and ranks that index as the user types. Launch uses per-app window
counts and ranks by usage even with an empty query. Only Focus scores individual
window titles. `LauncherHistory.qml` owns the usage file and merges launches
that arrive during its initial read.
`BrowserTabs.qml` watches the browser bridge's snapshot and validates it
before the launcher uses it in search results.

`src/hyprland/init.lua` loads blur rules for shell layers, contextual popup
Escape handling, window pop-outs, and the workspace layout controller. Home
Manager installs and loads this entry point for Lua configuration. The
controller saves selected layouts under `$XDG_STATE_HOME/desktop-shell/preferences/`
and registers the saved workspace rules when Hyprland loads its config. The
switcher reads live layout and window geometry from Hyprland. See
[Keybindings](keybindings.md).

## Shared models and displays

`src/shell.qml` creates a bar for each selected output around one shared
`BarState.qml`. Telemetry, battery warnings, network controls, keyboard state,
and command endpoints are shared across outputs. `NotificationModel.qml` owns
the notification server, history and DND preference. Battery warnings and
Taildrop messages enter that model directly. They share sound, popup, and
history policy with D-Bus messages; Save holds the received batch until
invoked or dismissed, without a waiting process. The bars read unread
state and DND directly from that model. Focus mode reveals the bars at the
top edge and hides them after the pointer leaves all bars and the control
center closes.

`ControlCenter.qml` coordinates panel navigation. Its audio, Bluetooth,
brightness, display and Wi-Fi models live across page changes. The settings
pages load on demand. The NixOS footer takes a snapshot each time the
overview becomes visible, including when returning from a settings page.

`DisplayModel.qml` reads monitor state when the page opens and immediately
after a layout operation. The display helper uses Hyprland's request socket
and serializes changes with a runtime lock. It arms a systemd user timer
before applying a test layout, so rollback survives the shell exiting.
**Keep** verifies the connected displays and their live settings before
saving the profile by physical identity, not connector name.

`RamState.qml` reads `/proc/meminfo` asynchronously inside Quickshell. It
publishes `MemTotal - MemAvailable` every five seconds while at least one
landscape bar is shown, and refreshes when that consumer becomes visible.
The RAM hover card uses the same sample for used and total memory, and shows
estimated reclaimable headroom when `MemAvailable` exceeds `MemFree`. It shows
swap occupancy when swap is configured. While the card is open, the shared
RAM state also reads the three processes with the highest resident set size
(RSS) every five seconds. RSS includes shared pages. Clicking a PID copies it.
`VramState.qml` has a separate 30-second collector and runs only when a visible
consumer enables VRAM. Its NVIDIA query is bounded to three seconds and skips
runtime-suspended GPUs. Hiding stops new queries; a bounded query already in
flight can finish, and its result is ignored while hidden. A slow or failed
GPU query does not delay RAM. The resource collectors keep no sampling history. The existing clock
refreshes both after a resume or event-loop gap, on its next second tick.
Visibility means shown bar surfaces; occlusion by a separate session lock is
not observable through this visibility contract.

`BatteryState.qml` observes Quickshell's native UPower display device. The main
bar owns `BatteryHistory.qml`, which records changes in energy or power state.
Percentage, draw and ETA updates alone do not write history. The standalone
lock process only observes. History writes preserve event order and do not
delay live presentation. Observed boot and rolling-hour averages survive
shell restarts; sleep, clock discontinuities and missing observations reset the
measurement baseline. The shell has no battery poller or sysfs battery reader.
The host owns UPower refresh and critical-action policy; see
[system prerequisites](installation.md#session-and-system-services).

`ScreenPlacement.qml` captures the output when a surface opens and invalidates
it when that output disappears. `BarOverlayWindow.qml` owns the layer surface
and input focus. Interactive pointer opens stay keyboard-inert until the pointer
enters the card. Keyboard opens acquire focus immediately. Interactive cards use a native
Hyprland focus grab with only the card accepting input. Bars on every output
and visible tray shelves remain reachable. Outside clicks dismiss through the
grab; closing releases input immediately even while the card fades. External
choosers suspend the grab and hide the content without unmapping the layer,
then restore the original input intent on return. Without the native grab,
the layer retains its output-local dismissal area and keyboard-focus policy.
When another task takes over an output, the launcher, cheat sheet and pickers
unmap immediately so their exit cannot interrupt the incoming focus grab.

Per-output views present their assigned notifications and OSD items without
duplicating models or polling. The notification model reads the per-output
task map to decide which popups to present or retire. This leaves sound and
history independent of panel visibility. Only the visible Control Center
overview groups history for display, with priority groups before recent ones.

`BarPopupPlacement.qml` places contextual cards below the complete bar, centered
on the invoking control's layout rectangle and clamped to a 12-pixel output
inset. It reads logical coordinates from the item ancestry, so layout changes
update placement without following visual scale or transform animations. Card
widths remain stable as content changes; bounded content scrolls downward.
Keyboard invocations use the corresponding visible control on the captured
output, falling back to the output center when there is no control. Removing
or hiding an invocation's control closes its card. Tray menus use the selected
cell as their horizontal anchor and the shelf bottom as their attachment edge;
the shelf's surface offset is converted to output coordinates once. The control
center remains a right drawer, full tools keep their own placement, and passive
notifications and OSD items follow their separate presentation contracts.
Each bar uses one output-sized overlay below the bar for RAM and battery.
The selected card owns its layout and pointer input. On a handoff, the
outgoing card fades before the next one opens on the same layer. Moving the
pointer onto the card keeps it open without taking keyboard focus.

Display changes are one validated transaction through Hyprland's Lua monitor
API. Before applying, the backend records the previous layout in the runtime
directory and arms a transient systemd timer. Confirmation requires the tested
physical-output set to remain unchanged. It saves the layout for that set and
cancels the timer; expiry or rejection restores the previous layout. Restoring
startup rules removes the saved profile for that set and reloads Hyprland.

## Desktop services and commands

The shell reads current state from PipeWire, NetworkManager, BlueZ, MPRIS,
UPower, and Hyprland. The shell owns one wallpaper layer per output and loads
images asynchronously. Picker previews update those layers. A confirmed
selection writes the saved path for the desktop, lock screen, and optional
greeter integration. cliphist stores clipboard content.
The Tailscale badge and peer list share one LocalAPI status request. The
backend streams Taildrop files over the daemon's Unix socket and uses the
Tailscale CLI for `up` and `down`. The shell can cancel an inbox watch or
upload by stopping the process that owns the socket.

`BluetoothModel.qml` observes adapter and device changes through Quickshell.
During **Add device**, it waits for the backend's pairing session to be ready
before requesting discovery through the native adapter. It stops only a scan
it started.
The host pairing agent handles authentication. The backend controls
the radio and runs pairing and connection commands. A pairing session
restores private mode on close, end of input or termination.

The network popover follows physical uplink changes from NetworkManager and
kernel route events. One D-Bus snapshot provides device and connection details.
The shell selects the Wi-Fi or Ethernet device with the lowest main-table
default route metric, checking IPv4 before IPv6. VPN routes do not replace the
displayed link. The popover watches IP configuration and reads interface
counters while open, then stops the diagnostics when dismissed.

`src/backend/ipc.rs` handles bounded Quickshell IPC. Only an explicit absent
instance triggers service startup for surface commands. The service's
`ExecStartPost` polls `desktopShell.ping`, never the action itself. The CLI
also requests JSON directly from the audio, Wi-Fi, media and notification
models. Reads do not open panels or start the service.

Network providers use one of three complete contracts: built-in Tailscale,
a system unit with explicit action commands, or a custom status/toggle argv
pair. The backend validates and interprets providers. The host owns daemon
setup, operator rights, secrets, and privileged helpers. See
[Network controls](configuration.md#network-controls).

## Configuration and packaging

Home Manager serializes typed options into one JSON file. Commands that need
configuration read it once. Shell and lock startup merge partial themes with
the palette from `nix/theme.nix` and pass environment values directly to
Quickshell. The network controls and cheat sheet watch the configuration file
for changes.

`nix/package.nix` assembles the QML tree, backend, defaults, and Lua files. Its
wrapper supplies runtime commands and immutable source paths. Backend commands
must be packaged dependencies rather than assumptions about the interactive
shell's PATH.

The Home Manager module configures the shell service, clipboard watchers,
optional pairing agent, generated configuration, and initial state directories.
Backend operations create their state directories when needed. The NixOS module supplies PAM and
the optional greeter. The user's configuration supplies compositor settings
and desktop services.

## State

Persistent state lives below `$XDG_STATE_HOME/desktop-shell/`: preferences,
launcher usage, telemetry, wallpaper selection, and confirmed display profiles. Search queries are not recorded;
launcher history stores desktop-entry IDs, counts, and timestamps. Invalid or
missing state is treated as empty where it can be rebuilt.

Clipboard watchers write directly to cliphist. At startup the shell asks
cliphist for its database path. The picker watches that path before listing
entries through the clipboard helper, so writes during opening trigger a
refresh. It stops watching on close and clears the list after the exit
animation. Recycled rows discard their image previews before reuse.

Transient IPC, browser-tab snapshots, and display rollback data live below
`$XDG_RUNTIME_DIR/desktop-shell/`. The browser bridge's permissions, lifetime,
and published fields are documented in [Browser tabs](browser-tabs.md).

## Shared visual contracts

[Design notes](../DESIGN.md) describes theme roles and their owners. Reuse shared
controls, `ShellSymbol`, and common input-intent handling. Audio presentations
share `AudioStatus.js`; output/input models remain native PipeWire objects.
Component geometry belongs to the component; bar spacing belongs to
`BarSpacing.qml`, and animation roles belong to `Motion.qml`.
