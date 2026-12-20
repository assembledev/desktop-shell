# Keybindings

The [Home Manager example](../examples/home.nix) includes a starter subset of
these bindings and matching cheat-sheet entries. Import it as described in
[Installation](installation.md), or choose bindings for your existing key map.
The shell's Lua integration supplies contextual popup Escape handling.

## Suggested bindings

| Key | Command or event | Action |
| --- | --- | --- |
| `Alt+Space` | `desktop-shell launcher toggle` | Open the launcher |
| `Super+N` | `desktop-shell center toggle` | Toggle the control center |
| `Super+V` | `desktop-shell clipboard open` | Open clipboard history |
| `Super+W` | `desktop-shell wallpaper open` | Open the wallpaper picker |
| `Super+/` | `desktop-shell cheatsheet toggle` | Open the keybinding reference |
| `Super+L` | `desktop-shell lock` | Lock the session |
| `Alt+Tab` | `desktop-shell:window-switcher:next` | Select the next window |
| `Alt+Shift+Tab` | `desktop-shell:window-switcher:prev` | Select the previous window |
| `Alt+Arrow` | `desktop-shell:window-switcher:direction:l` (or `r, u, d`) | Focus spatially |
| `Super+'` | `desktopShell.workspaceMode.cycle()` (Lua) | Cycle the current workspace layout |
| `XF86AudioRaiseVolume` | `desktop-shell volume up` | Raise output volume |
| `XF86AudioLowerVolume` | `desktop-shell volume down` | Lower output volume |
| `XF86AudioMute` | `desktop-shell volume mute` | Toggle output mute |
| `XF86AudioPlay` | `desktop-shell:media:toggle` | Play or pause the active player |
| `XF86AudioPrev` | `desktop-shell:media:previous` | Previous track |
| `XF86AudioNext` | `desktop-shell:media:next` | Next track |
| `XF86MonBrightnessUp` | `desktop-shell brightness up` | Raise brightness |
| `XF86MonBrightnessDown` | `desktop-shell brightness down` | Lower brightness |

Use Hyprland events for the whole Alt-Tab chord so steps and the final Alt
release arrive in order. Separate command processes can start out of order.
The example binds both Alt keycodes and allows other shortcuts to see releases.

## Hyprland Lua example

Hyprland events go directly to the running shell without starting a command
process per keypress. `desktopShell.shortcut(event, fallback)` sends the
event while the shell's wallpaper layer is mapped, even with the bar hidden.
Otherwise it runs the fallback command. Panel commands start the shell if
needed. Volume keys adjust the default output by two percentage points
and preserve mute. Alt-Arrow falls back to directional focus in Hyprland.

Media events target the active player in `desktop-shell media status`.
For playback without the shell, install `playerctl` and use a fallback such as
`desktopShell.shortcut("media:toggle", "playerctl play-pause")` in the binding
callback. Alt-Tab requires the running shell.

Add this fragment to your Hyprland configuration alongside your application
and workspace bindings.

```lua
local function shell(command)
  return hl.dsp.exec_cmd("desktop-shell " .. command)
end

local function shortcut(event, command)
  return function() desktopShell.shortcut(event, "desktop-shell " .. command) end
end

hl.bind("ALT + SPACE", shortcut("launcher:toggle", "launcher toggle"))
hl.bind("SUPER + N", shortcut("control-center:toggle", "center toggle"))
hl.bind("SUPER + V", shortcut("clipboard-history:open", "clipboard open"))
hl.bind("SUPER + W", shortcut("wallpaper:open", "wallpaper open"))
hl.bind("SUPER + slash", shortcut("cheatsheet:toggle", "cheatsheet toggle"))
hl.bind("SUPER + L", shell("lock"))

local function switcher(action)
  return hl.dsp.event("desktop-shell:window-switcher:" .. action)
end

hl.bind("ALT + TAB", switcher("next"))
hl.bind("ALT + SHIFT + TAB", switcher("prev"))
for _, key in ipairs({ "code:64", "code:108" }) do
  hl.bind(key, switcher("commit"), {
    release = true, transparent = true, ignore_mods = true, non_consuming = true,
  })
end

for key, dir in pairs({ left = "l", right = "r", up = "u", down = "d" }) do
  hl.bind("ALT + " .. key, shortcut("window-switcher:direction:" .. dir, "direction " .. dir))
end

hl.bind("XF86AudioRaiseVolume", shortcut("volume:up", "volume up"), { repeating = true })
hl.bind("XF86AudioLowerVolume", shortcut("volume:down", "volume down"), { repeating = true })
hl.bind("XF86AudioMute", shortcut("volume:mute", "volume mute"))
hl.bind("XF86AudioPlay", hl.dsp.event("desktop-shell:media:toggle"))
hl.bind("XF86AudioPrev", hl.dsp.event("desktop-shell:media:previous"))
hl.bind("XF86AudioNext", hl.dsp.event("desktop-shell:media:next"))
hl.bind("XF86MonBrightnessUp", shell("brightness up"), { repeating = true })
hl.bind("XF86MonBrightnessDown", shell("brightness down"), { repeating = true })
```

If the keyboard emits different key names, use `wev` and bind the reported
symbols. See the current
[Hyprland bind documentation](https://wiki.hypr.land/configuring/core/binds/)
for additional flags and keycode bindings.

## Window pop-outs

The Hyprland integration exposes `desktopShell.windowPopout`. Bind it from the
same Lua configuration:

```lua
hl.bind("SUPER + F", function()
  desktopShell.windowPopout.toggleFloating()
end)
hl.bind("SUPER + SHIFT + F", function()
  desktopShell.windowPopout.toggle()
end)
```

`toggle()` makes the active window a centered, pinned floating pop-out. A tiled
window returns to the current layout when toggled back; an originally floating
window keeps its latest floating geometry. Grouped windows, special workspaces
and fullscreen/maximized windows are not supported.

Optional sizing values apply when entering the pop-out:

```lua
desktopShell.windowPopout.toggle({
  widthFraction = 0.70,
  maxHeightFraction = 0.75,
  aspectRatio = 1.6,
})
```

These are the defaults: the target width is 70% of the usable monitor area,
capped at 75% of its height while preserving aspect ratio. After monitor-layout
changes, managed pop-outs shrink and reposition to remain reachable. `toggleFloating()` unpins
a managed pop-out and toggles its floating state; ordinary windows receive a
normal floating toggle.

## Popup Escape

Opening a calendar, Control Center, network, Tailscale, or power popup closes
the previous bar popup. Escape dismisses that popup before notification or Now
Playing toasts. With no bar popup open, Escape dismisses the visible toasts
together. The binding is inactive when none of these surfaces are mapped,
leaving applications' Escape handling available. Control Center's back button
returns to its overview; Escape closes the panel.

The Lua integration installs this binding automatically.

## Notification action

Bind `desktopShell.notifications.activateOldest()` to act on the oldest visible
notification popup on the focused output. It invokes the same default action as
clicking the popup body and dismisses the notification. Each tap handles one
popup; closing, expired, dismissed, and Control Center history entries are
excluded. If the oldest popup has no default action, nothing happens; Escape
can hide the popups. Action buttons are never chosen implicitly.

For a bare Super tap, use Hyprland's modifier-only release binding:

```lua
hl.bind("Super_L", function() desktopShell.notifications.activateOldest() end, { release = true })
hl.bind("Super_R", function() desktopShell.notifications.activateOldest() end, { release = true })
```

The key choice belongs to the compositor configuration. A regular key or chord
can call the same function without `release = true`.

## Workspace bindings

The [workspace list](configuration.md#workspaces) and the Hyprland bindings
should use the same numbered workspace IDs.

For example:

```lua
hl.bind("SUPER + 1", hl.dsp.focus({ workspace = 1 }))
hl.bind("SUPER + 2", hl.dsp.focus({ workspace = 2 }))
hl.bind("SUPER + SHIFT + 1", hl.dsp.window.move({ workspace = 1, follow = false }))
hl.bind("SUPER + SHIFT + 2", hl.dsp.window.move({ workspace = 2, follow = false }))
hl.bind("SUPER + apostrophe", function() desktopShell.workspaceMode.cycle() end)
```

`cycle()` changes the focused numbered workspace through Tile (`dwindle`),
Scroll (`scrolling`), and Focus (`monocle`). The choice survives empty
workspaces, config reloads, and new sessions. A scrolling-layout shortcut
can call `desktopShell.workspaceMode.scroll("colresize +conf")` to run a
layout message only when the current workspace uses Scroll.

Shell action buttons support Space, Return, and keypad Enter, including
checkable actions. Holding Enter activates once per physical press.

The power menu starts on Lock when opened from a keyboard command. Up/Down
move between available actions; Tab/Shift+Tab traverse them, and Enter or
Space activates the focused action. Calendar controls support Tab and
Enter/Space, alongside Left/Right for month navigation and Home for today.
