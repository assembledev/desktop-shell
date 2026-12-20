pkgs:
pkgs.mkShell {
  DESKTOP_SHELL_THEME_JSON = builtins.toJSON (import ./theme.nix);
  DESKTOP_SHELL_WORKSPACES_JSON = builtins.toJSON (import ./default-config.nix).workspaces.items;
  packages = with pkgs; [
    cargo
    dbus
    deadnix
    jq
    kdePackages.qtdeclarative
    libnotify
    nixfmt
    (python3.withPackages (ps: [
      ps.dbus-python
      ps.pygobject3
    ]))
    quickshell
    rustc
    rustfmt
    shellcheck
    shfmt
    statix
    web-ext
  ];
}
