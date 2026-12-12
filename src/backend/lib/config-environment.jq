# Fixed variable names only; values are transported as data, never shell code.
def config_string: if type == "string" then . else "" end;
def config_integer: if type == "number" and floor == . then tostring else "" end;
def config_boolean($path; $default):
  getpath($path) |
  if . == null then $default
  elif type == "boolean" then .
  else error(($path | join(".")) + " must be a boolean or null") end;

if type != "object" then error("configuration must be an object") else . end |
($ARGS.named.defaults[0] // {}) as $defaults |
{
  DESKTOP_SHELL_WORKSPACES_JSON: (.workspaces.items | if type == "array" and length > 0 then . else ($defaults.workspaces.items // []) end | tojson),
  DESKTOP_SHELL_OUTPUT: (.output | config_string),
  DESKTOP_SHELL_BAR_COMPACT: (if config_boolean(["bar", "compact"]; false) then "1" else "0" end),
  DESKTOP_SHELL_BAR_SHOW_VRAM: (if config_boolean(["bar", "showVram"]; true) then "1" else "0" end),
  DESKTOP_SHELL_BAR_WORKSPACE_ICONS: (if config_boolean(["bar", "workspaceIcons"]; true) then "1" else "0" end),
  DESKTOP_SHELL_BATTERY_LOW: ((.battery.lowPercentage // 30) | config_integer),
  DESKTOP_SHELL_BATTERY_CRITICAL: ((.battery.criticalPercentage // 15) | config_integer),
  DESKTOP_SHELL_KEYBOARD_LABELS_JSON: (.keyboard.layoutLabels // ["EN"] | tojson),
  DESKTOP_SHELL_BROWSER_TABS: (if config_boolean(["browserTabs", "enable"]; false) then "1" else "0" end),
  DESKTOP_SHELL_BROWSER_ENTRY_ID: (.browserTabs.desktopEntryId | config_string),
  DESKTOP_SHELL_BROWSER_NAME: (.browserTabs.displayName | config_string),
  DESKTOP_SHELL_BROWSER_ICON: (.browserTabs.icon | config_string),
  DESKTOP_SHELL_LAUNCH_PROFILES_JSON: (.launcher.profiles // {} | tojson),
  DESKTOP_SHELL_THEME_JSON: (($defaults.theme // {}) + (.theme // {}) | tojson),
  DESKTOP_SHELL_LOCK_KEYBOARD_INDEX: (.lock.keyboardLayoutIndex | config_integer),
  DESKTOP_SHELL_LOGIN_WALLPAPER_SYNC: (.integrations.loginWallpaperSync | config_string),
  DESKTOP_SHELL_PRIVILEGED_HELPER: (.integrations.privilegedHelper | config_string),
  DESKTOP_SHELL_TAILSCALE_COMMAND: (.integrations.tailscaleCommand | config_string),
  recording_state_file: (.integrations.recordingStateFile | config_string),
  wallpaper_dir: (.wallpaper.directory | config_string),
  default_wallpaper: (.wallpaper.default | config_string)
} |
to_entries |
map(if .value | contains("\u0000") then error("NUL in configuration value") else . end) |
.[] | .key, "\u0000", .value, "\u0000"
