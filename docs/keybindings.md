# Keybindings

The [Home Manager example](../examples/home.nix) includes a starter subset of
these bindings and matching cheat-sheet entries. Import it as described in
[Installation](installation.md), or choose bindings for your existing key map.
The shell's Lua integration supplies contextual popup Escape handling.

## Suggested bindings

| Key | Command | Action |
| --- | --- | --- |
| `Alt+Space` | `desktop-shell launcher toggle` | Open the launcher |
| `Super+N` | `desktop-shell toggle` | Toggle the control center |
| `Super+V` | `desktop-shell clipboard open` | Open clipboard history |
| `Super+W` | `desktop-shell pick` | Open the wallpaper picker |
| `Super+/` | `desktop-shell cheatsheet toggle` | Open the keybinding reference |
| `Super+L` | `desktop-shell lock` | Lock the session |
| `Alt+Tab` | `desktop-shell alttab next` | Select the next window |
| `Alt+Shift+Tab` | `desktop-shell alttab prev` | Select the previous window |
| `Alt+Arrow` | `desktop-shell direction l|r|u|d` | Focus spatially |
| `Super+'` | `desktopShell.workspaceMode.cycle()` (Lua) | Cycle the current workspace layout |
| `XF86AudioRaiseVolume` | `desktop-shell volume up` | Raise output volume |
| `XF86AudioLowerVolume` | `desktop-shell volume down` | Lower output volume |
| `XF86AudioMute` | `desktop-shell volume mute` | Toggle output mute |
| `XF86MonBrightnessUp` | `desktop-shell brightness up` | Raise brightness |
| `XF86MonBrightnessDown` | `desktop-shell brightness down` | Lower brightness |

The spatial switcher commits its current selection when either Alt key is
released. Bind the modifier keys with a release target and make those bindings
transparent:

```lua
hl.bind("ALT + ALT_L", hl.dsp.exec_cmd("desktop-shell alttab commit"), {
  release = true,
  transparent = true,
  ignore_mods = true,
})
hl.bind("ALT + ALT_R", hl.dsp.exec_cmd("desktop-shell alttab commit"), {
  release = true,
  transparent = true,
  ignore_mods = true,
})
```

## Hyprland Lua example

For the launcher, clipboard history, and control center, native events avoid
starting a command process for each shortcut. These bindings require the shell
service to be running; the CLI commands above can also start it when needed.

Add this fragment to your Hyprland configuration alongside your application
and workspace bindings.

```lua
local function shell(command)
  return hl.dsp.exec_cmd("desktop-shell " .. command)
end

hl.bind("ALT + SPACE", hl.dsp.event("desktop-shell:launcher:toggle"))
hl.bind("SUPER + N", hl.dsp.event("desktop-shell:control-center:toggle"))
hl.bind("SUPER + V", hl.dsp.event("desktop-shell:clipboard-history:open"))
hl.bind("SUPER + W", shell("pick"))
hl.bind("SUPER + slash", shell("cheatsheet toggle"))
hl.bind("SUPER + L", shell("lock"))

hl.bind("ALT + TAB", shell("alttab next"))
hl.bind("ALT + SHIFT + TAB", shell("alttab prev"))
hl.bind("ALT + ALT_L", shell("alttab commit"), {
  release = true,
  transparent = true,
  ignore_mods = true,
})
hl.bind("ALT + ALT_R", shell("alttab commit"), {
  release = true,
  transparent = true,
  ignore_mods = true,
})

hl.bind("ALT + left", shell("direction l"))
hl.bind("ALT + right", shell("direction r"))
hl.bind("ALT + up", shell("direction u"))
hl.bind("ALT + down", shell("direction d"))

hl.bind("XF86AudioRaiseVolume", shell("volume up"), { repeating = true })
hl.bind("XF86AudioLowerVolume", shell("volume down"), { repeating = true })
hl.bind("XF86AudioMute", shell("volume mute"))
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
