# Import alongside desktop-shell.homeManagerModules.default in an existing home.
{ config, lib, ... }:
let
  shell = lib.getExe config.programs.desktop-shell.finalPackage;
in
{
  programs.desktop-shell = {
    enable = true;
    integrations.hotkeys = [
      {
        key = "ALT + SPACE";
        title = "Launcher";
      }
      {
        key = "SUPER + N";
        title = "Control center";
      }
      {
        key = "SUPER + V";
        title = "Clipboard history";
      }
      {
        key = "SUPER + W";
        title = "Wallpapers";
      }
      {
        key = "SUPER + slash";
        title = "Keybindings";
      }
      {
        key = "SUPER + L";
        title = "Lock";
      }
      {
        key = "SUPER + apostrophe";
        title = "Cycle workspace layout";
      }
      {
        key = "ALT + TAB";
        title = "Switch windows";
      }
    ];
  };

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";
    # NixOS owns the compositor package, portals and UWSM session.
    package = null;
    portalPackage = null;
    systemd.enable = false;

    extraConfig = ''
      hl.bind("ALT + SPACE", hl.dsp.event("desktop-shell:launcher:toggle"))
      hl.bind("SUPER + N", hl.dsp.event("desktop-shell:control-center:toggle"))
      hl.bind("SUPER + V", hl.dsp.event("desktop-shell:clipboard-history:open"))
      hl.bind("SUPER + W", hl.dsp.event("desktop-shell:wallpaper:open"))
      hl.bind("SUPER + slash", hl.dsp.event("desktop-shell:cheatsheet:toggle"))
      hl.bind("SUPER + L", hl.dsp.exec_cmd("${shell} lock"))
      hl.bind("SUPER + apostrophe", function() desktopShell.workspaceMode.cycle() end)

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
    '';
  };
}
