# Design notes

Desktop Shell is a compact, keyboard-first desktop control surface with cool
neutral text, semantic accents, and translucent surfaces.

Defaults live in [nix/theme.nix](nix/theme.nix). Runtime theme resolution and
shared shape tokens belong to [Theme.qml](src/modules/config/Theme.qml);
configured theme overrides take precedence over defaults. See
[Configuration](docs/configuration.md#theme) for the supported interface.
Change defaults in those files.

## Shared surfaces

Start with the [common controls](src/modules/common) rather than drawing a
local version. Use the same interaction for the same job:

| Job | Control |
| --- | --- |
| Floating panel | `ShellPanel` |
| Page or section heading | `PanelTitle`; set `section` for the smaller heading |
| Search a list and act on a result | `PickerPanel` with `PickerHighlight` and `KeyHint` |
| Edit text or filter a custom view | `ShellField`, `ShellSearch` |
| Run an action or open a page | `ShellButton`, `ShellTaskButton` |
| Choose one device or profile | `ShellChoice` with a check on the current value |
| Copy a name or address | `CopyValue` |

Use the theme's title, result, body, detail and caption sizes for their
respective roles. Keep the search field and tabs still while results change.
In menus and pickers the leading stripe marks the keyboard target from the
moment the menu opens. Hover is neutral. A check marks a saved choice. Use
`ThemedScrollBar` for overflow and let Escape back out of nested views first.

Group related rows with alignment, spacing and occasional dividers. Keep
icons and shortcut hints on the panel itself. `KeyHint` uses type weight
and modifier colors to separate keys from actions. Reserve fills and outlines
inside a panel for things like selection, hover, focus and editable fields.
An empty search needs one clear message; name the cause if a service is unavailable.

The bar and Control Center sit flush against the screen edge. Outline the
selected preview in the window switcher and wallpaper picker. Show the path
that search matches below each wallpaper, never over the artwork. Media
controls take their colors from the artwork.

## Color, input and motion

- Use text roles consistently across surfaces: `textPrimary` for emphasis,
  `textSecondary` for ordinary content, `textMuted` for supporting detail, and
  `textDisabled` only for unavailable controls. Empty states remain readable
  content. Avoid reducing text contrast with additional opacity.
- Use `accent` for navigation and focus, domain accents for icons and section
  markers, and state colors for outcomes or problems. Error and status colors
  take precedence; keep long text neutral.
- Use semantic surface tokens and borders for depth. Surface tokens own
  opacity; the compositor owns backdrop blur. Check light and dark backgrounds
  in Hyprland with the shell's blur rules enabled and with blur off.
- Use `uiFontFamily` for UI text and `fontFamily` for existing font icons.
  Reuse shared controls and `ShellSymbol`; keep symbols centered and hover
  feedback covering the clickable area.
- Keep keyboard focus visible and give controls accessible names. Show action
  progress and failures from the backend. Update keyboard selection immediately
  so the highlighted item always matches the action Enter will invoke.
- Keep content legible through page changes. Use at most one spatial effect
  per transition and let QML own motion on animated shell layers.
- Keep related controls compact and groups distinguishable. Components own
  their geometry; bar spacing belongs to
  [BarSpacing.qml](src/modules/bar/BarSpacing.qml), and animation roles belong
  to [Motion.qml](src/modules/common/Motion.qml).
