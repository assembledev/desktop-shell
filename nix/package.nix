{
  pkgs,
  lib ? pkgs.lib,
  hyprlandPackage ? pkgs.hyprland,
}:

let
  browserTabBridge = import ./browser-tab-bridge.nix { inherit pkgs; };
  defaultConfig = pkgs.writeTextDir "share/desktop-shell/default-config.json" (
    builtins.toJSON (import ./default-config.nix)
  );
  qmlSource = lib.fileset.toSource {
    root = ../src;
    fileset = lib.fileset.unions [
      ../src/modules
      ../src/greeter.qml
      ../src/lock.qml
      ../src/shell.qml
    ];
  };
  qml =
    pkgs.runCommand "desktop-shell-qml"
      {
        nativeBuildInputs = [ pkgs.kdePackages.qtdeclarative ];
      }
      ''
        export LANG=C.UTF-8
        mapfile -d $'\0' -t files < <(find ${qmlSource} -type f -name '*.qml' -print0)
        qmllint \
          --ignore-settings \
          --import error \
          --Quick.layout-positioning error \
          --unqualified disable \
          --missing-property disable \
          --incompatible-type disable \
          --uncreatable-type disable \
          -I ${pkgs.kdePackages.qtdeclarative}/lib/qt-6/qml \
          -I ${pkgs.quickshell}/lib/qt-6/qml \
          "''${files[@]}"

        mkdir -p "$out/share/desktop-shell"
        cp -R ${qmlSource} "$out/share/desktop-shell/qml"
      '';
  hyprland = pkgs.runCommand "desktop-shell-hyprland" { nativeBuildInputs = [ pkgs.lua5_4 ]; } ''
    for file in ${../src/hyprland}/*.lua; do luac -p "$file"; done
    mkdir -p "$out/share/desktop-shell"
    cp -R ${../src/hyprland} "$out/share/desktop-shell/hyprland"
  '';
  tools = pkgs.rustPlatform.buildRustPackage {
    pname = "desktop-shell-tools";
    version = "0.1.0";
    src = lib.fileset.toSource {
      root = ../src/backend;
      fileset = lib.fileset.unions [
        ../src/backend/Cargo.toml
        ../src/backend/Cargo.lock
        ../src/backend/clipboard.rs
        ../src/backend/display
        ../src/backend/network.rs
      ];
    };
    cargoLock.lockFile = ../src/backend/Cargo.lock;
  };
  backend = lib.fileset.toSource {
    root = ../src/backend;
    fileset = lib.fileset.unions [
      ../src/backend/desktop-shell.sh
      ../src/backend/lib
    ];
  };
  cli = pkgs.writeShellApplication {
    name = "desktop-shell";
    bashOptions = [
      "errexit"
      "nounset"
    ];
    runtimeInputs =
      with pkgs;
      [
        brightnessctl
        bluez
        cliphist
        coreutils
        curl
        ddcutil
        findutils
        gawk
        glib
        gnugrep
        gnused
        imagemagick
        inotify-tools
        iproute2
        iputils
        jq
        libnotify
        networkmanager
        nix
        pamixer
        pipewire
        procps
        quickshell
        systemd
        util-linux
        uwsm
        wl-clipboard
      ]
      ++ [
        hyprlandPackage
        tools
      ];
    text = ''
      export LC_ALL=C.UTF-8
      export DESKTOP_SHELL_EXECUTABLE="$0"
      export DESKTOP_SHELL_QML=${lib.escapeShellArg "${qml}/share/desktop-shell/qml"}
      export DESKTOP_SHELL_DEFAULT_CONFIG=${lib.escapeShellArg "${defaultConfig}/share/desktop-shell/default-config.json"}
      export DESKTOP_SHELL_BROWSER_BRIDGE=${lib.escapeShellArg "${browserTabBridge.host}/bin/desktop-shell-browser-bridge"}
      export DESKTOP_SHELL_NOTIFICATION_SOUND=${lib.escapeShellArg "${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/message-new-instant.oga"}
      # shellcheck source=/dev/null
      source ${backend}/desktop-shell.sh
    '';
  };
in
pkgs.symlinkJoin {
  name = "desktop-shell";
  paths = [
    cli
    qml
    hyprland
    defaultConfig
  ];
  passthru = { inherit browserTabBridge tools qml; };
  meta = {
    description = "A keyboard-first Quickshell desktop shell for Hyprland";
    license = lib.licenses.gpl3Plus;
    mainProgram = "desktop-shell";
    platforms = lib.platforms.linux;
  };
}
