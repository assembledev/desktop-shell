# Design notes

The launcher and clipboard history share a layout because they share an
interaction: type, move through a list, press Enter. The window switcher
preserves the layout of each workspace because position helps you recognize
windows. For a new surface, start with the closest interaction and adapt
the layout to what people need to see.

## What will Enter do?

In the [launcher](src/modules/launcher/LauncherView.qml), you can type in
the search field, move the highlight with the arrow keys, and hover over
a different row. These cues answer different questions:

| Cue | Question it answers |
| --- | --- |
| Caret or focus outline | Which control receives keyboard input? |
| Leading stripe (`PickerHighlight`) | Which row will Enter activate? |
| Neutral hover fill | What will a click activate? |
| Checkmark (`ShellChoice`) | Which device or profile is currently in use? |
| Accent outline around a preview | Which window or wallpaper is selected? |

Bind the highlight and the action to the same item. Filtering can move a
row under a stationary pointer. [InputIntent](src/modules/common/InputIntent.qml)
tracks pointer movement and wheel input on the surface so a delegate's
hover event alone doesn't take over keyboard navigation.

A new query may select the best match. A background refresh should keep
the current target if it still exists.
[Clipboard history](src/modules/clipboard_history/ClipboardPicker.qml)
tracks the entry ID so a new item at the top doesn't change what Enter copies.
In nested views, let Escape back out one step, from a preview to the list
or from a submenu to its parent.

## Choosing a surface

- **Searchable lists.** [PickerPanel](src/modules/common/PickerPanel.qml)
  keeps the search field and tabs still as the list shrinks. Supply the
  results, modes, and action label. Make the label specific to the target:
  the launcher changes it from “Launch” to “Focus” or “Apply profile”.
- **Visual browsing.** The
  [wallpaper picker](src/modules/wallpaper_picker/WallpaperPicker.qml)
  uses a carousel with `ShellSearch` and `KeyHint`. The searchable path sits
  below each image so users can tell similar results apart without covering
  the artwork. Moving the selection updates the desktop preview. Enter
  applies the wallpaper.
- **Bar popups.** The [profile menu](src/modules/network/NetworkProfiles.qml)
  combines `BarPopupPlacement` for the anchor, `BarOverlayWindow` for input,
  and `ShellPanel` for the card. Anchor to the trigger's layout bounds so its
  hover animation doesn't move the popup. Passive previews leave keyboard
  focus with the application.

For settings, choose a [shared control](src/modules/common) by what changes:
`ShellTaskButton` for a page or action, `ShellChoice` for one of several
values, `ShellSwitch` for on/off, and `ShellSlider` for a range. A switch
requests a change on click. Bind `checked` to the observed state and show
progress or failure separately.

## Layout and legibility

Group rows with alignment, spacing, and `PanelTitle` headings. Save fills
and outlines for identifying a field, showing focus, or separating a panel
from the desktop. Let long lists scroll within the available space.
`ThemedScrollBar` appears only on overflow.

At narrow widths, drop secondary hints before hiding the primary action or
the text that distinguishes results. Give icon-only actions an accessible
name. For empty states, say which case applies: “Clipboard is empty”,
“No matches”, or “History unavailable”.

- Use `textPrimary` for emphasis, `textSecondary` for ordinary text, and
  `textMuted` for supporting detail. Reserve `textDisabled` for unavailable
  controls.
- Use `accent` for focus and navigation. Pair status colors with a label or
  symbol so the outcome stays clear with a custom palette. The
  [media player](src/modules/now_playing/MediaRow.qml) uses cover art colors
  for its controls but keeps the track title in `textPrimary`.
- Surface colors include opacity. Fading the entire panel also fades its
  text. Check translucent surfaces in Hyprland over light and dark backgrounds
  with blur on and off.

## Where to make a change

- **Theme.** [nix/theme.nix](nix/theme.nix) defines the palette and fonts.
  The [backend](src/backend/config.rs) merges
  [overrides](docs/configuration.md#theme) at startup.
  [Theme.qml](src/modules/config/Theme.qml) exposes the result and defines
  shared type sizes and radii. Use `uiFontFamily` for text and `ShellSymbol`
  for icons. The separate `fontFamily` setting supplies icon glyphs.
- **Spacing.** Keep geometry with the component.
  [BarSpacing.qml](src/modules/bar/BarSpacing.qml) defines the bar's spacing
  and target sizes across compact and portrait layouts.
- **Motion.** Choose a role from [Motion.qml](src/modules/common/Motion.qml)
  rather than copying a duration. With
  [MotionTransition](src/modules/common/MotionTransition.qml), use `requested`
  for input and `presented` for visibility. A closing popup can finish fading
  without intercepting the next click.
- **Compositor effects.** [Hyprland layer rules](src/hyprland/init.lua)
  control backdrop blur and disable compositor animation on layers that QML
  already animates. The wallpaper picker skips blur to keep the preview sharp.
