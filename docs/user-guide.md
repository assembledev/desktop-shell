# User guide

The examples below use the [suggested keybindings](keybindings.md). Bindings
belong to your Hyprland configuration; the shell also exposes each action
through the [command line](commands.md).

## Open an application or find a window

Press **Alt+Space** to open the launcher. Type an application's name, select a
result with **Up/Down** or **Ctrl+K/J**, and press **Enter** to launch it.
**Escape** closes the launcher. In both the launcher and clipboard history,
**Page Up** and **Page Down** move by a page of results. With an empty search,
**Home** and **End** jump to the first and last results.

**Tab** switches between **Launch** and **Focus**:

- **Launch** opens a new application instance. Frequently launched applications
  move up the list.
- **Focus** finds existing windows by application or window title. **Enter**
  switches to that window. When the window matches a desktop entry,
  **Ctrl+Enter** opens a new instance of its application.

With [browser tabs](browser-tabs.md) enabled, Focus also searches inactive tabs.
Start a query with **!** to search only tabs. **Enter** activates the selected tab
and its browser window.

## Switch and move windows

Hold **Alt** and press **Tab** to open the workspace overview. Press Tab again
to advance, or **Shift+Tab** to go back. Use the **arrow keys** or **H/J/K/L**
to select spatially. Release Alt or press **Enter** to focus the selected window.
Clicking outside the overview cancels it.

Drag a window preview onto another workspace to move it. The overview follows
the workspace arrangement in
[`workspaces.items`](configuration.md#workspaces), including its two-dimensional
coordinates, and wraps rows to fit narrow displays. It includes numbered
workspaces on every display.

An unlabeled workspace uses **Tile** and shows the split geometry. Other
layouts show their name next to the workspace number. **Scroll** keeps the
columns at a readable scale, follows the selection along the tape, and
outlines the monitor viewport in the track below. **Focus** shows individual
app cards. Left and Right step between them.

Each bar shows the workspaces Hyprland has assigned to its display. Configured
numbers that have no workspace yet appear on every bar. Click one to open it on
that display. For example, with I on the laptop and III on an external monitor,
clicking an unused IV on the external bar leaves I visible on the laptop.
To move an existing workspace and its windows, right-click its button on the bar
where it currently appears and choose the destination display.

The optional [pop-out bindings](keybindings.md#window-pop-outs) turn a window
into a pinned floating window and return it to tiling when toggled again.

## Use the bar and control center

Click the **clock** for the calendar, the **network icon** for connection
details, the **notification bell** for the control center, and the **power
icon** for lock, suspend, restart, and shutdown. **Super+N** also opens the
control center. Opening it from the bar or **Super+N** starts at the overview.
The network details shortcut opens its Wi-Fi page directly.

Press **Enter** on the overview's initial keyboard selection to open Wi-Fi.
Click the icon, name or status in a Wi-Fi or Bluetooth row to open details.
Use the switch at the right to turn the radio on or off. The arrows beside
the sliders open display or sound settings. Going back restores keyboard
focus to the corresponding settings row.

- **Wi-Fi:** select a network to connect. Open networks ask for confirmation.
  Use **…** beside a saved network to update its password or forget all of its
  saved profiles. Disconnect first if it is the active network. **Esc** closes
  the inline prompt and returns focus to its row.
- **Bluetooth:** select a saved device to connect, or open **…** to disconnect
  or forget a device. Choose **Add device** to search and make this computer
  visible for pairing. **Done**, **Esc** from the search, or leaving the page
  ends discovery and restores privacy. Saved devices can still reconnect.
- **Sound:** choose input and output devices, set levels, and control individual
  playback or recording streams. The bar's microphone badge shows when an
  application is using an audio source; hover it for application names.
- **Display:** drag displays into position, choose modes and scales, or select
  a layout preset. Test the layout, then choose **Keep** within 20 seconds;
  otherwise the previous layout returns. Confirmed layouts are remembered for
  that set of displays.

Network details include addresses, DNS, link rate, and live traffic. Click an
address to copy it. Opening this panel also queries `ip.me` for the public IP
address through your current connection. See [network commands](commands.md#network)
for refresh intervals and data sources.

**Now Playing** shows the current title and the controls the player supports.
Pause or resume from the popup, or use Control Center for previous and next.
The row stays available while paused when the panel has room. Duration appears
when the player provides it. The ring around Play or Pause shows progress
when the player reports both position and duration. Do Not Disturb and open
panels on the same display suppress the popup.

Notification popups from the same app and priority group stack on each display.
An updated message moves to the front of its stack and history group.
Hover a stack to see its other cards and pause their countdowns. The countdowns
resume when you move away. In Control Center, select the count badge to expand
or collapse a group. History shows the complete messages and scrolls as needed.

Opening a panel or picker clears ordinary popups on that display. New
messages still go to history unless marked transient. Closing the panel
doesn't replay them. Critical alerts can still appear over other tools.
Control Center shows them in its own history.

**Do Not Disturb** hides existing popups and suppresses new notification
popups and sounds without clearing history. Turning it off does not replay
hidden popups.
**Focus** hides the bar. These settings survive shell restarts. To
bring back a hidden bar from a terminal:

```console
$ desktop-shell focus off
```

Opening another panel or picker closes the previous one on that display.
Pinned battery details and a pinned tray shelf hide temporarily and return
afterward.
A tray menu keeps its tray shelf visible.

**Escape** goes back one level in Control Center, Tailscale, a clipboard preview
or a tray submenu. At the top level, it closes the panel or picker on the focused
display. If none is open, it dismisses notification and Now Playing popups.

## Clipboard and wallpapers

Press **Super+V** and start typing. Search matches words in any order within
each clipboard label, including text beyond the visible row. The picker asks
cliphist for a preview width of 1,024 rather than searching entire documents.
**Tab** and **Shift+Tab** cycle through All, Text, Links and Images. Use
**↑** and **↓** to select an entry. You can keep typing as you move.

Press **Enter** or click a row to copy it, then paste normally in your
application. Links are copied as text, not opened.

- **Ctrl+P** or the eye button previews an image or the first 32 KiB of text.
  Use **↑** and **↓** to browse, **Page Up** and **Page Down** to scroll text,
  and **Escape** to return to the list. Copy always uses the complete entry.
- **Ctrl+D** or the row's trash button deletes one entry. **Clear all** asks
  for a second click and includes entries hidden by the current filter.

Text and image history are stored locally by cliphist. To clear that history:

```console
$ desktop-shell clipboard wipe
```

Press **Super+W** and type to filter the names and folders shown below the
previews. Use **Left/Right** to browse. **Up** or **Down** moves focus to the
previews, where **H/L** also browse. Press **Enter** to apply an image.
**Escape** cancels the preview. Once confirmed, applying the image continues
even if you open another panel. Add images to the configured
[wallpaper directory](configuration.md#wallpaper); its default is `~/Wallpapers`.

## Lock the session

Press **Super+L**, or choose **Lock** from the power menu. Enter your account
password to unlock. Locking uses the NixOS PAM integration installed with the
shell's system module.

Automatic locking and locking before suspend belong to your idle manager.
Configure those separately; [Session lock](lock-security.md#system-integration)
describes the Hypridle integration.

## Multiple displays

By default, each connected display gets a bar. Keyboard actions open on the
display that has Hyprland focus; clicking a bar opens its menus on that display.
Notifications appear once on the focused display and stay there until dismissed.
The launcher and other shared panels move when opened again on another display.
Changing focus alone leaves them in place. Disconnecting a display closes its
panels.

The wallpaper choice is shared across displays. Configure workspace placement
and monitor rules in Hyprland, and use the shell's Display page for interactive
layout changes. **Duplicate** shows the main display on every connected screen.
Each active screen keeps its own resolution, refresh rate, and scale.

## Make it yours

The first useful options are [workspaces](configuration.md#workspaces),
[wallpapers](configuration.md#wallpaper),
[keyboard labels](configuration.md#keyboard-layout-labels), and
[theme](configuration.md#theme). Optional network providers can be added later.
**Super+/** opens the keybinding reference populated by your
`integrations.hotkeys` entries.
