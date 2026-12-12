-- Load this file from the Hyprland Lua configuration and keep its returned API.
local directory = debug.getinfo(1, "S").source:sub(2):match("(.*/)")
local desktopShell = {
  windowPopout = dofile(directory .. "window-popout.lua"),
  workspaceMode = dofile(directory .. "workspace-mode.lua"),
  notifications = {
    activateOldest = function()
      local monitor = hl.get_active_monitor()
      if monitor then
        hl.dispatch(hl.dsp.event("desktop-shell:activate-notification-popup:" .. monitor.name))
      end
    end,
  },
}

dofile(directory .. "popup-escape.lua")

-- Shell-owned surfaces share the same glass treatment in every installation.
local blurLayers = {
  "quickshell:bar",
  "quickshell:batteryAnalysis",
  "quickshell:calendar",
  "quickshell:trayMenu",
  "quickshell:trayShelf",
  "quickshell:powerMenu",
  "quickshell:launcher",
  "quickshell:controlCenter",
  "quickshell:network",
  "quickshell:network-profiles",
  "quickshell:tailscale",
  "quickshell:controlCenterOsd",
  "quickshell:notificationPopups",
  "quickshell:nowPlaying",
  "quickshell:clipboardHistory",
  "quickshell:cheatsheet",
  "quickshell:windowSwitcher",
}

-- These layers already animate in QML.
for _, namespace in ipairs(blurLayers) do
  hl.layer_rule({
    match = { namespace = namespace },
    blur = true,
    ignore_alpha = 0.5,
    no_anim = true,
  })
end

-- Keep the wallpaper preview sharp behind the picker.
hl.layer_rule({ match = { namespace = "quickshell:wallpaperPicker" }, no_anim = true })

return desktopShell
