{
  pkgs,
  home-manager,
  nixosSystem,
  shell,
}:
let
  user = "desktop-shell-test";
  home = home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      ../nix/home-manager-module.nix
      {
        home = {
          username = user;
          homeDirectory = "/home/${user}";
          stateVersion = "26.05";
        };
        programs.desktop-shell = {
          enable = true;
          package = shell;
          bluetooth.agent.enable = false;
          launcher = {
            profiles.demo = {
              label = "Demo";
              icon = "applications-other";
              applications = [
                {
                  id = "org.example.Demo.desktop";
                  workspace = 1;
                }
              ];
            };
            autoStartProfile = "demo";
          };
        };
      }
    ];
  };
  example = home.extendModules {
    modules = [
      ../examples/home.nix
      {
        xdg.stateHome = "/home/${user}/.state";
        programs.desktop-shell.wallpaper.default = pkgs.writeText "wallpaper.svg" ''
          <svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>
        '';
      }
    ];
  };
  custom =
    (example.extendModules {
      modules = [
        {
          programs.desktop-shell = {
            bar.networkControls = [
              {
                id = "tailscale";
                label = "Tail";
              }
            ];
            theme = {
              surface = "#db102030";
              accent = "#123456";
              uiFontFamily = "Example Sans";
            };
          };
          programs.hyprtoolkit.settings.rounding_small = 9;
        }
      ];
    }).config;
  system =
    (nixosSystem {
      system = pkgs.stdenv.hostPlatform.system;
      modules = [
        ../nix/nixos-module.nix
        {
          system.stateVersion = "25.11";
          users.users.${user}.isNormalUser = true;
          programs.desktop-shell = {
            enable = true;
            package = shell;
            greeter = {
              enable = true;
              inherit user;
              wallpaperPath = "/var/lib/desktop-shell-greeter/wallpaper";
            };
          };
        }
      ];
    }).config;
  cfg = example.config;
  hyprland = cfg.wayland.windowManager.hyprland;
  launch = home.config.systemd.user.services.desktop-shell-launch-profile.Unit;
  has = config: package: builtins.elem (toString package) (map toString config.home.packages);
  inherit (pkgs.lib) hasInfix escapeShellArg;
in
assert home.config.programs.hyprtoolkit.settings.background == "0xdb1a1b26";
assert home.config.programs.hyprtoolkit.settings.font_family == "Fira Sans";
assert custom.programs.hyprtoolkit.settings.background == "0xdb102030";
assert custom.programs.hyprtoolkit.settings.accent == "0xff123456";
assert custom.programs.hyprtoolkit.settings.font_family == "Example Sans";
assert custom.programs.hyprtoolkit.settings.rounding_small == 9;
assert home.config.programs.desktop-shell.bar.networkControls == [ ];
assert !has home.config pkgs.tailscale && !has cfg pkgs.tailscale && has custom pkgs.tailscale;
assert builtins.elem "graphical-session.target" launch.After;
assert builtins.elem "desktop-shell.service" launch.After;
assert builtins.elem "desktop-shell.service" launch.Wants && !(launch ? Requires);
assert hyprland.package == null && hyprland.portalPackage == null && !hyprland.systemd.enable;
assert hasInfix "desktopShell = dofile" hyprland.extraConfig;
assert
  toString cfg.xdg.configFile."desktop-shell/hyprland".source
  == "${shell}/share/desktop-shell/hyprland";
assert cfg.fonts.fontconfig.enable && has cfg pkgs.fira-sans;
assert hasInfix "${cfg.xdg.stateHome}/desktop-shell" cfg.home.activation.seedDesktopShellState.data;
assert builtins.elem "seedDesktopShellState" cfg.home.activation.seedDesktopShellWallpaper.after;
assert system.services.greetd.enable && !system.services.displayManager.sddm.enable;
assert system.services.greetd.settings.default_session.user == "greeter";
assert system.systemd.services.greetd.serviceConfig.Type == "simple";
pkgs.runCommand "desktop-shell-modules" { nativeBuildInputs = [ pkgs.hyprland ]; } ''
  export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
  mkdir -m 0700 "$HOME" "$XDG_RUNTIME_DIR"
  test -d ${home.activationPackage}
  test -d ${example.activationPackage}
  # Resolve the example's XDG link inside the build sandbox.
  substitute ${cfg.xdg.configFile."hypr/hyprland.lua".source} "$TMPDIR/hyprland.lua" \
    --replace-fail ${escapeShellArg "${cfg.xdg.configHome}/desktop-shell/hyprland"} \
    ${escapeShellArg "${shell}/share/desktop-shell/hyprland"}
  Hyprland --verify-config --config "$TMPDIR/hyprland.lua"
  touch "$out"
''
