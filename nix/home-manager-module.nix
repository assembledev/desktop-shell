{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  cfg = config.programs.desktop-shell;
  defaultConfig = import ./default-config.nix;
  defaultTheme = import ./theme.nix;
  themeNames = builtins.attrNames defaultTheme;
  hyprColor =
    color:
    "0x${lib.optionalString (builtins.stringLength color == 7) "ff"}${lib.removePrefix "#" color}";

  workspaceType = types.submodule {
    options = {
      id = mkOption {
        type = types.ints.positive;
        description = "Hyprland workspace ID.";
      };
      label = mkOption {
        type = types.str;
        description = "Label shown in the bar and workspace overview.";
      };
      x = mkOption {
        type = types.int;
        description = "Horizontal coordinate used by spatial navigation.";
      };
      y = mkOption {
        type = types.int;
        default = 0;
        description = "Vertical coordinate used by spatial navigation.";
      };
    };
  };

  displayRuleType = types.submodule {
    options = {
      output = mkOption {
        type = types.str;
        description = "Hyprland output name, description selector, or empty fallback selector.";
      };
      mode = mkOption {
        type = types.str;
        default = "preferred";
        description = "Configured startup mode.";
      };
      position = mkOption {
        type = types.str;
        default = "auto";
        description = "Configured startup position.";
      };
      scale = mkOption {
        type = types.number;
        default = 1;
        description = "Configured startup scale.";
      };
      bitdepth = mkOption {
        type = types.nullOr (
          types.enum [
            8
            10
          ]
        );
        default = null;
        description = "Optional configured startup bit depth.";
      };
    };
  };

  networkControlType = types.submodule {
    options = {
      id = mkOption {
        type = types.strMatching "^[A-Za-z0-9_.-]+$";
        description = "Stable provider identifier.";
      };
      label = mkOption {
        type = types.str;
        description = "Fallback label shown in the bar.";
      };
      icon = mkOption {
        type = types.str;
        default = "";
        description = "Icon path or URL understood by QML Image.";
      };
      statusCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Argv command returning a JSON status object.";
      };
      toggleCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Argv command toggling the provider.";
      };
      selectCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Optional custom-provider argv prefix selecting a profile; its ID is appended as one argument.";
      };
      unit = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "System service whose state is displayed by this provider.";
      };
      startCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Explicit argv used to start service provider.";
      };
      stopCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Explicit argv used to stop service provider.";
      };
      retryCommand = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Explicit argv used to retry a failed service provider.";
      };
    };
  };

  hotkeyType = types.submodule {
    options = {
      key = mkOption { type = types.str; };
      title = mkOption { type = types.str; };
      category = mkOption {
        type = types.str;
        default = "Other";
      };
      description = mkOption {
        type = types.str;
        default = "";
      };
      hidden = mkOption {
        type = types.bool;
        default = false;
      };
    };
  };

  desktopEntryIdType = types.strMatching "^[A-Za-z0-9_.+-]+\\.desktop$";
  launchProfileIdPattern = "^[a-z0-9][a-z0-9-]*$";
  launchProfileIdType = types.strMatching launchProfileIdPattern;
  launchProfileApplicationType = types.submodule {
    options = {
      id = mkOption {
        type = desktopEntryIdType;
        description = "Desktop entry file ID.";
      };
      workspace = mkOption {
        type = types.ints.positive;
        description = "Workspace where the application belongs.";
      };
    };
  };
  launchProfileType = types.submodule (
    { name, ... }:
    {
      options = {
        label = mkOption {
          type = types.nonEmptyStr;
          default = name;
          description = "Human-facing profile label.";
        };
        icon = mkOption {
          type = types.nullOr types.nonEmptyStr;
          default = null;
          description = "Optional freedesktop icon name; the first application icon is the fallback.";
        };
        description = mkOption {
          type = types.nullOr types.nonEmptyStr;
          default = null;
          description = "Optional human-facing profile description.";
        };
        applications = mkOption {
          type = types.nonEmptyListOf launchProfileApplicationType;
          description = "Applications and their target workspaces.";
        };
      };
    }
  );

  colorType = types.strMatching "^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$";
  themeOptions = lib.mapAttrs (
    name: value:
    mkOption {
      type =
        if
          builtins.elem name [
            "fontFamily"
            "uiFontFamily"
          ]
        then
          types.str
        else
          colorType;
      default = value;
      description = "Desktop Shell ${name} theme value.";
    }
  ) defaultTheme;

  generatedConfig = {
    workspaces = {
      items = cfg.workspaces.items;
      scrolling = cfg.workspaces.scrolling;
    };
    inherit (cfg) output;
    display.startupLayout = cfg.display.startupLayout;
    wallpaper = {
      inherit (cfg.wallpaper) directory default;
    };
    bar = {
      inherit (cfg.bar)
        compact
        networkControls
        showVram
        workspaceIcons
        ;
    };
    battery = { inherit (cfg.battery) lowPercentage criticalPercentage; };
    keyboard.layoutLabels = cfg.keyboard.layoutLabels;
    browserTabs = {
      inherit (cfg.browserTabs)
        desktopEntryId
        displayName
        enable
        icon
        ;
    };
    launcher = {
      inherit (cfg.launcher)
        autoStartProfile
        profiles
        ;
    };
    lock.keyboardLayoutIndex = cfg.lock.keyboardLayoutIndex;
    integrations = {
      tailscaleCommand = if builtinTailscaleEnabled then lib.getExe cfg.tailscalePackage else null;
      inherit (cfg.integrations)
        hotkeys
        privilegedHelper
        recordingStateFile
        loginWallpaperSync
        ;
    };
    theme = lib.getAttrs themeNames cfg.theme;
  };
  configFile = pkgs.writeText "desktop-shell-config.json" (builtins.toJSON generatedConfig);
  finalPackage =
    if cfg.package != null then
      cfg.package
    else
      import ./package.nix {
        inherit pkgs;
        source = ../.;
        inherit (cfg) hyprlandPackage;
      };
  builtinTailscale =
    provider:
    provider.id == "tailscale"
    && provider.unit == null
    && provider.statusCommand == [ ]
    && provider.toggleCommand == [ ]
    && provider.selectCommand == [ ]
    && provider.startCommand == [ ]
    && provider.stopCommand == [ ]
    && provider.retryCommand == [ ];
  commandProvider =
    provider:
    provider.unit == null
    && provider.statusCommand != [ ]
    && provider.toggleCommand != [ ]
    && provider.startCommand == [ ]
    && provider.stopCommand == [ ]
    && provider.retryCommand == [ ];
  serviceProvider =
    provider:
    provider.unit != null
    && provider.unit != ""
    && provider.statusCommand == [ ]
    && provider.toggleCommand == [ ]
    && provider.selectCommand == [ ]
    && provider.startCommand != [ ]
    && provider.stopCommand != [ ]
    && provider.retryCommand != [ ];
  builtinTailscaleEnabled = lib.any builtinTailscale cfg.bar.networkControls;
  command = "${finalPackage}/bin/desktop-shell";
  serviceTarget = cfg.systemd.target;
in
{
  imports = [
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "foreground" ]
      [ "programs" "desktop-shell" "theme" "textPrimary" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "text" ]
      [ "programs" "desktop-shell" "theme" "textSecondary" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "mutedAlt" ]
      [ "programs" "desktop-shell" "theme" "textMuted" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "muted" ]
      [ "programs" "desktop-shell" "theme" "textDisabled" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "terminalBlue" ]
      [ "programs" "desktop-shell" "theme" "accent" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "blue" ]
      [ "programs" "desktop-shell" "theme" "info" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "green" ]
      [ "programs" "desktop-shell" "theme" "success" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "yellow" ]
      [ "programs" "desktop-shell" "theme" "warning" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "orange" ]
      [ "programs" "desktop-shell" "theme" "caution" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "red" ]
      [ "programs" "desktop-shell" "theme" "danger" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "brightRed" ]
      [ "programs" "desktop-shell" "theme" "dangerStrong" ]
    )
    (lib.mkRenamedOptionModule
      [ "programs" "desktop-shell" "theme" "purple" ]
      [ "programs" "desktop-shell" "theme" "special" ]
    )
  ];

  options.programs.desktop-shell = {
    enable = mkEnableOption "Desktop Shell";

    package = mkOption {
      type = types.nullOr types.package;
      default = null;
      description = "Desktop Shell package; null builds the package from this module.";
    };

    hyprlandPackage = mkOption {
      type = types.package;
      default = pkgs.hyprland;
      defaultText = lib.literalExpression "pkgs.hyprland";
      description = "Hyprland package whose hyprctl is placed on the shell PATH.";
    };

    finalPackage = mkOption {
      type = types.package;
      readOnly = true;
      description = "Resolved package used by the module.";
    };

    systemd = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Run Desktop Shell as a systemd user service.";
      };
      target = mkOption {
        type = types.str;
        default = "graphical-session.target";
        description = "User target that owns the shell service.";
      };
    };

    workspaces = {
      items = mkOption {
        type = types.nonEmptyListOf workspaceType;
        default = defaultConfig.workspaces.items;
        description = "Ordered workspace topology used by all shell surfaces.";
      };
      scrolling = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "Workspace using scrolling/tape navigation, if any.";
      };
    };

    output = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Restrict bars to this output; null shows bars on all outputs. Keyboard surfaces follow compositor focus.";
    };

    display.startupLayout = mkOption {
      type = types.listOf displayRuleType;
      default = defaultConfig.display.startupLayout;
      description = "Declarative startup monitor rules shown as the restore target in display settings.";
    };

    wallpaper = {
      directory = mkOption {
        type = types.str;
        default = "${config.home.homeDirectory}/Wallpapers";
        description = "Directory scanned by the wallpaper picker.";
      };
      default = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "Wallpaper seeded and used when no choice has been saved.";
      };
    };

    tailscalePackage = mkOption {
      type = types.package;
      default = pkgs.tailscale;
      defaultText = lib.literalExpression "pkgs.tailscale";
      description = "Client installed only when the built-in Tailscale bar provider is configured.";
    };

    bar = {
      compact = mkOption {
        type = types.bool;
        default = false;
      };
      showVram = mkOption {
        type = types.bool;
        default = true;
      };
      workspaceIcons = mkOption {
        type = types.bool;
        default = true;
      };
      networkControls = mkOption {
        type = types.listOf networkControlType;
        default = [ ];
        description = "Trusted generic status/toggle providers shown in the bar.";
      };
    };

    battery = {
      lowPercentage = mkOption {
        type = types.ints.between 1 100;
        default = defaultConfig.battery.lowPercentage;
        description = "Battery percentage at which the low warning is shown.";
      };
      criticalPercentage = mkOption {
        type = types.ints.between 1 100;
        default = defaultConfig.battery.criticalPercentage;
        description = "Battery percentage at which the persistent critical warning is shown.";
      };
    };

    keyboard.layoutLabels = mkOption {
      type = types.nonEmptyListOf (types.strMatching "^.{1,4}$");
      default = defaultConfig.keyboard.layoutLabels;
      description = "Short labels indexed in the same order as the compositor keyboard layouts.";
    };

    browserTabs = {
      enable = mkEnableOption "the experimental Firefox-compatible browser tab bridge";
      desktopEntryId = mkOption {
        type = types.str;
        default = "firefox";
      };
      displayName = mkOption {
        type = types.str;
        default = "Firefox";
      };
      icon = mkOption {
        type = types.str;
        default = "firefox";
      };
    };

    launcher = {
      profiles = mkOption {
        type = types.attrsOf launchProfileType;
        default = { };
        example = {
          work = {
            label = "Work";
            icon = "applications-office";
            applications = [
              {
                id = "firefox.desktop";
                workspace = 2;
              }
              {
                id = "org.wezfurlong.wezterm.desktop";
                workspace = 1;
              }
            ];
          };
        };
        description = "Launcher profiles with presentation metadata and workspace-owned applications.";
      };

      autoStartProfile = mkOption {
        type = types.nullOr launchProfileIdType;
        default = null;
        description = "Profile applied once at graphical session startup.";
      };
    };

    lock.keyboardLayoutIndex = mkOption {
      type = types.nullOr types.ints.unsigned;
      default = null;
      description = "Keyboard layout selected while locked; null preserves the active layout.";
    };

    integrations = {
      hotkeys = mkOption {
        type = types.listOf hotkeyType;
        default = [ ];
        description = "Entries displayed by the in-shell cheatsheet.";
      };
      privilegedHelper = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      recordingStateFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Optional absolute path, or filename below XDG_RUNTIME_DIR, containing a recording start timestamp.";
      };
      loginWallpaperSync = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Command invoked with the selected wallpaper path to update a login greeter cache.";
      };
    };

    theme = themeOptions;

    clipboard.watch.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Store text and image clipboard changes through cliphist.";
    };

    bluetooth.agent.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Run Blueman as the pairing agent without a duplicate tray icon.";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.battery.criticalPercentage < cfg.battery.lowPercentage;
        message = "Desktop Shell critical battery percentage must be below the low percentage.";
      }

      {
        assertion =
          let
            ids = map (workspace: workspace.id) cfg.workspaces.items;
          in
          builtins.length ids == builtins.length (lib.unique ids);
        message = "programs.desktop-shell.workspaces.items must use unique IDs";
      }
      {
        assertion =
          cfg.workspaces.scrolling == null
          || lib.any (workspace: workspace.id == cfg.workspaces.scrolling) cfg.workspaces.items;
        message = "programs.desktop-shell.workspaces.scrolling must name a configured workspace";
      }
      {
        assertion = lib.all (
          provider: builtinTailscale provider || commandProvider provider || serviceProvider provider
        ) cfg.bar.networkControls;
        message = "Desktop Shell providers require a complete command pair, built-in Tailscale, or a unit with start/stop/retry commands";
      }
      {
        assertion =
          let
            ids = map (provider: provider.id) cfg.bar.networkControls;
          in
          builtins.length ids == builtins.length (lib.unique ids);
        message = "Desktop Shell network providers must use unique IDs";
      }
      {
        assertion =
          !config.wayland.windowManager.hyprland.enable
          || config.wayland.windowManager.hyprland.configType == "lua";
        message = "Desktop Shell's Hyprland integration requires wayland.windowManager.hyprland.configType = lua";
      }
      {
        assertion = lib.all (name: builtins.match launchProfileIdPattern name != null) (
          builtins.attrNames cfg.launcher.profiles
        );
        message = "Desktop Shell launch profile IDs must match ${launchProfileIdPattern}";
      }
      {
        assertion = lib.all (
          profile:
          let
            ids = map (application: application.id) profile.applications;
          in
          builtins.length ids == builtins.length (lib.unique ids)
        ) (builtins.attrValues cfg.launcher.profiles);
        message = "Desktop Shell launch profiles must not repeat desktop-entry IDs";
      }
      {
        assertion = lib.all (
          profile:
          lib.all (
            application: lib.any (workspace: workspace.id == application.workspace) cfg.workspaces.items
          ) profile.applications
        ) (builtins.attrValues cfg.launcher.profiles);
        message = "Desktop Shell launch profile workspaces must name configured workspaces";
      }
      {
        assertion =
          cfg.launcher.autoStartProfile == null
          || builtins.hasAttr cfg.launcher.autoStartProfile cfg.launcher.profiles;
        message = "programs.desktop-shell.launcher.autoStartProfile must name a configured profile";
      }
    ];

    programs.desktop-shell.finalPackage = finalPackage;
    home = {
      packages = [
        finalPackage
        pkgs.fira-sans
        pkgs.nerd-fonts.fira-code
      ]
      ++ lib.optional builtinTailscaleEnabled cfg.tailscalePackage;

      activation.seedDesktopShellState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        desktop_shell_state_dir=${lib.escapeShellArg "${config.xdg.stateHome}/desktop-shell"}
        $DRY_RUN_CMD mkdir -p "$desktop_shell_state_dir/wallpaper" "$desktop_shell_state_dir/preferences"
        for preference in dnd focus; do
          legacy="$desktop_shell_state_dir/$preference"
          target="$desktop_shell_state_dir/preferences/$preference"
          if [ ! -e "$target" ] && [ -r "$legacy" ]; then
            $DRY_RUN_CMD cp "$legacy" "$target"
          fi
        done
        $DRY_RUN_CMD mkdir -p ${lib.escapeShellArg cfg.wallpaper.directory}
      '';

      activation.seedDesktopShellWallpaper = mkIf (cfg.wallpaper.default != null) (
        lib.hm.dag.entryAfter [ "seedDesktopShellState" ] ''
          if [ ! -e ${lib.escapeShellArg "${cfg.wallpaper.directory}/wallpaper.jpg"} ]; then
            $DRY_RUN_CMD cp ${cfg.wallpaper.default} ${lib.escapeShellArg "${cfg.wallpaper.directory}/wallpaper.jpg"}
          fi
        ''
      );
    };

    fonts.fontconfig.enable = lib.mkDefault true;

    programs.hyprtoolkit = {
      enable = lib.mkDefault true;
      package = lib.mkDefault null;
      settings = lib.mapAttrs (_: lib.mkDefault) {
        background = hyprColor cfg.theme.surface;
        base = hyprColor cfg.theme.bgRaised;
        alternate_base = hyprColor cfg.theme.bgMuted;
        text = hyprColor cfg.theme.textSecondary;
        bright_text = hyprColor cfg.theme.textPrimary;
        accent = hyprColor cfg.theme.accent;
        accent_secondary = hyprColor cfg.theme.info;
        link_text = hyprColor cfg.theme.info;
        font_family = cfg.theme.uiFontFamily;
        rounding_large = 14;
        rounding_small = 6;
      };
    };

    xdg.configFile = {
      "desktop-shell/config.json".source = configFile;
      "desktop-shell/hyprland".source = "${finalPackage}/share/desktop-shell/hyprland";
      "autostart/blueman.desktop" = mkIf cfg.bluetooth.agent.enable {
        text = ''
          [Desktop Entry]
          Type=Application
          Hidden=true
        '';
      };
    };
    wayland.windowManager.hyprland.extraConfig = mkIf config.wayland.windowManager.hyprland.enable (
      lib.mkAfter ''
        desktopShell = dofile(${
          lib.generators.toLua { } "${config.xdg.configHome}/desktop-shell/hyprland/init.lua"
        })
      ''
    );

    systemd.user.services = {
      desktop-shell = mkIf cfg.systemd.enable {
        Unit = {
          Description = "Quickshell desktop shell";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [ serviceTarget ];
          PartOf = [ serviceTarget ];
          StartLimitIntervalSec = 60;
          StartLimitBurst = 3;
          X-SwitchMethod = "restart";
          X-Restart-Triggers = [
            configFile
            finalPackage
          ];
        };
        Service = {
          ExecStart = "${command} run";
          ExecStartPost = "${command} wait-ready";
          Restart = "on-failure";
          RestartSec = 1;
          TimeoutStartSec = 8;
          TimeoutStopSec = 5;
        };
        Install.WantedBy = [ serviceTarget ];
      };

      desktop-shell-launch-profile = mkIf (cfg.systemd.enable && cfg.launcher.autoStartProfile != null) {
        Unit = {
          Description = "Apply the Desktop Shell launch profile for this graphical session";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [
            serviceTarget
            "desktop-shell.service"
          ];
          Requires = [ "desktop-shell.service" ];
          PartOf = [ serviceTarget ];
          # Keep an already-completed profile application complete across Home
          # Manager activations and Desktop Shell restarts. The next graphical
          # login picks up the new definition.
          X-SwitchMethod = "keep-old";
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${command} profile apply ${cfg.launcher.autoStartProfile}";
          RemainAfterExit = true;
          TimeoutStartSec = 8;
        };
        Install.WantedBy = [ serviceTarget ];
      };

      desktop-shell-bluetooth-private = mkIf cfg.systemd.enable {
        Unit = {
          Description = "Establish Desktop Shell Bluetooth privacy baseline";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [ serviceTarget ];
          PartOf = [ serviceTarget ];
          X-SwitchMethod = "restart";
          X-Restart-Triggers = [ finalPackage ];
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${command} bluetooth session-close";
          RemainAfterExit = true;
          TimeoutStartSec = 2;
        };
        Install.WantedBy = [ serviceTarget ];
      };

      desktop-shell-clipboard-text = mkIf cfg.clipboard.watch.enable {
        Unit = {
          Description = "Desktop Shell text clipboard watcher";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [ serviceTarget ];
          PartOf = [ serviceTarget ];
        };
        Service = {
          ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type text --watch ${pkgs.cliphist}/bin/cliphist store";
          Restart = "on-failure";
          RestartSec = 1;
        };
        Install.WantedBy = [ serviceTarget ];
      };

      desktop-shell-clipboard-image = mkIf cfg.clipboard.watch.enable {
        Unit = {
          Description = "Desktop Shell image clipboard watcher";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [ serviceTarget ];
          PartOf = [ serviceTarget ];
        };
        Service = {
          ExecStart = "${pkgs.wl-clipboard}/bin/wl-paste --type image --watch ${pkgs.cliphist}/bin/cliphist store";
          Restart = "on-failure";
          RestartSec = 1;
        };
        Install.WantedBy = [ serviceTarget ];
      };

      blueman-applet = mkIf cfg.bluetooth.agent.enable {
        Unit = {
          Description = "Bluetooth pairing agent";
          ConditionEnvironment = "WAYLAND_DISPLAY";
          After = [ serviceTarget ];
          PartOf = [ serviceTarget ];
        };
        Service = {
          ExecStart = "${pkgs.blueman}/bin/blueman-applet";
          Restart = "on-failure";
          RestartSec = 2;
        };
        Install.WantedBy = [ serviceTarget ];
      };
    };

    dconf.settings."org/blueman/general".plugin-list = mkIf cfg.bluetooth.agent.enable [
      "!ShowConnected"
      "!StatusIcon"
      "!StatusNotifierItem"
    ];

  };
}
