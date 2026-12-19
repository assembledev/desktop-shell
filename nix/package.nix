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
  backend = pkgs.rustPlatform.buildRustPackage {
    pname = "desktop-shell";
    version = (builtins.fromTOML (builtins.readFile ../src/backend/Cargo.toml)).package.version;
    src = lib.fileset.toSource {
      root = ../src/backend;
      fileset = lib.fileset.unions [
        ../src/backend/Cargo.toml
        ../src/backend/Cargo.lock
        (lib.fileset.fileFilter (file: file.hasExt "rs") ../src/backend)
      ];
    };
    cargoLock.lockFile = ../src/backend/Cargo.lock;
  };
  scripts = lib.fileset.toSource {
    root = ../src/backend;
    fileset = lib.fileset.unions [
      ../src/backend/actions.sh
      ../src/backend/lib
    ];
  };
  runtime = lib.makeBinPath (
    with pkgs;
    [
      bash
      brightnessctl
      bluez
      cliphist
      coreutils
      curl
      ddcutil
      findutils
      gawk
      glib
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
      hyprlandPackage
    ]
  );
  cli = pkgs.runCommand "desktop-shell-cli" { nativeBuildInputs = [ pkgs.makeBinaryWrapper ]; } ''
    makeWrapper ${backend}/bin/desktop-shell "$out/bin/desktop-shell" \
      --prefix PATH : "${runtime}" \
      --set LC_ALL C.UTF-8 \
      --set DESKTOP_SHELL_EXECUTABLE "$out/bin/desktop-shell" \
      --set DESKTOP_SHELL_ACTIONS ${scripts}/actions.sh \
      --set DESKTOP_SHELL_QML ${qml}/share/desktop-shell/qml \
      --set DESKTOP_SHELL_DEFAULT_CONFIG ${defaultConfig}/share/desktop-shell/default-config.json \
      --set DESKTOP_SHELL_BROWSER_BRIDGE ${browserTabBridge.host}/bin/desktop-shell-browser-bridge \
      --set DESKTOP_SHELL_NOTIFICATION_SOUND ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/message-new-instant.oga
  '';
in
pkgs.symlinkJoin {
  inherit (backend) pname version;
  paths = [
    cli
    qml
    hyprland
    defaultConfig
  ];
  passthru = { inherit browserTabBridge backend qml; };
  meta = {
    description = "A keyboard-first Quickshell desktop shell for Hyprland";
    license = lib.licenses.gpl3Plus;
    mainProgram = "desktop-shell";
    platforms = lib.platforms.linux;
  };
}
