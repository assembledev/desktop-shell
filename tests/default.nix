{
  pkgs,
  packages,
  home-manager,
  nixosSystem,
}:
let
  shell = packages.default;
  check =
    name: tools: script:
    pkgs.runCommand "desktop-shell-${name}" { nativeBuildInputs = tools; } ''
      ${script}
      touch "$out"
    '';
in
{
  modules = import ./modules.nix {
    inherit
      pkgs
      home-manager
      nixosSystem
      shell
      ;
  };

  lint =
    check "lint"
      (with pkgs; [
        nixfmt
        deadnix
        statix
        shellcheck
        shfmt
        rustfmt
        ripgrep
      ])
      ''
        cd ${../.}
        find . -type f -name '*.nix' -exec nixfmt --check {} +
        deadnix --fail .
        statix check --unrestricted .
        shellcheck -x --source-path=SCRIPTDIR src/backend/actions.sh
        find src/backend tests -name '*.sh' -exec shfmt -d -i 2 -ci {} +
        rustfmt --edition 2021 --check src/backend/main.rs
        if rg -n '[Tt]heme\.(foreground|text|muted|mutedAlt|blue|terminalBlue|green|yellow|orange|red|brightRed|purple)\b' \
          src/modules --glob '*.qml' --glob '!Theme.qml'; then
          echo 'shell components must use semantic theme roles' >&2
          exit 1
        fi
      '';

  backend =
    check "backend"
      (with pkgs; [
        bash
        gawk
        inotify-tools
        jq
        python3
        util-linux
        cliphist
      ])
      ''
        export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
        export XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
        mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
        export DESKTOP_SHELL_EXECUTABLE=${shell.backend}/bin/desktop-shell
        export DESKTOP_SHELL_ACTIONS=${../src/backend}/actions.sh
        cli=${shell}/bin/desktop-shell
        "$cli" help | grep -F 'restart'
        "$cli" config show | jq -e '(.workspaces.items | length) == 5 and .keyboard.layoutLabels == ["EN"]'
        printf 'clipboard test' | cliphist store
        "$cli" clipboard list | jq -e '.[0] | .label == "clipboard test" and .kind == "text" and (.entryId | length > 0)'
        if "$cli" definitely-not-a-command; then exit 1; fi
        bash ${./backend.sh} ${../.} ${shell}/share/desktop-shell/default-config.json
        python3 ${./config.py} ${shell}/share/desktop-shell/default-config.json
        python3 ${../.}/tests/display.py
        python3 ${./hardware.py}
        python3 ${./network-controls.py}
      '';

  hyprland = check "hyprland" [ pkgs.lua5_4 ] ''
    lua ${./hyprland.lua} ${../.} ${shell}/share/desktop-shell/hyprland/init.lua
  '';

  qml = check "qml" [ pkgs.kdePackages.qtdeclarative ] ''
    export HOME="$TMPDIR/home" XDG_CACHE_HOME="$TMPDIR/cache"
    export LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen
    mkdir -p "$HOME" "$XDG_CACHE_HOME"
    qmltestrunner -import ${pkgs.kdePackages.qtdeclarative}/lib/qt-6/qml -input ${../.}/tests/qml

    # Substitute the compositor imports without editing the controller.
    mkdir launcher common
    cp ${../src/modules/launcher}/{ProfileController.qml,ProfileLogic.js,LauncherSearch.js} launcher/
    cp ${../src/modules/common}/HyprlandWindow.js ${./profile}/Hyprland*.qml common/
    cp ${./profile}/tst_profilecontroller.qml .
    qmltestrunner -import ${pkgs.kdePackages.qtdeclarative}/lib/qt-6/qml -import ${./profile} -input tst_profilecontroller.qml
  '';

  resource-telemetry = check "resource-telemetry" [ pkgs.quickshell pkgs.python3 ] ''
    python3 ${./native/resource-telemetry.py} ${../.}
  '';

  browser-tab-bridge =
    check "browser-tab-bridge"
      (with pkgs; [
        quickshell
        jq
        python3
        nodejs
        unzip
        web-ext
      ])
      ''
        export NO_UPDATE_NOTIFIER=1
        web-ext lint --source-dir ${../browser-extension/extension} \
          --self-hosted --warnings-as-errors --no-config-discovery --no-input --boring
        node ${./browser-tab-bridge.js} ${../.}
        DESKTOP_SHELL_EXECUTABLE=${shell.backend}/bin/desktop-shell python3 ${./native/browser-tabs-startup.py} ${../.}
        unzip -q ${packages.browser-extension-unsigned} -d unsigned
        unzip -q ${packages.browser-extension} -d signed
        test -s signed/META-INF/mozilla.rsa
        for dir in unsigned signed; do
          jq -S . "$dir/manifest.json" > "$dir/manifest.normalized"
          mv "$dir/manifest.normalized" "$dir/manifest.json"
        done
        diff -ru --exclude=META-INF unsigned signed
      '';
}
