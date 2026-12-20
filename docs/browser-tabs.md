# Browser tabs

Desktop Shell can include open tabs in the launcher's `Focus` results. The
integration is optional and consists of a Firefox-compatible WebExtension and
a native messaging host built by the same flake.

## Launcher behavior

Normal `Focus` search combines open Hyprland windows with inactive browser
tabs. Active tabs stay represented by their browser window, avoiding duplicate
results. Prefix a query with `!` to search tabs only; a bare `!` lists recent
tabs.

Selecting a tab asks the extension to activate it and focus its browser
window. Set the [browser options](configuration.md#browser-tabs) to match the
desktop-entry ID, display name, and icon of the browser receiving the extension.

## Tab data

The extension publishes the following fields for each non-private tab:

- title;
- `host:port`, derived with the URL parser;
- tab-group title and color, when supported;
- tab and window navigation IDs;
- active, focused, pinned, audible, and muted state;
- the browser-provided last-access time.

Full URLs are omitted. The extension is disabled in private windows.

The native host writes a mode-`0600` snapshot and Unix socket below:

```text
$XDG_RUNTIME_DIR/desktop-shell/
├── browser-tabs.json
└── browser-tabs.sock
```

The directory is mode `0700`. `desktop-shell start --foreground` creates it before starting
QML, so the launcher can watch for a browser connection even when the browser
starts later. The snapshot is removed when the browser-native connection closes.
Activation requests include a per-connection session ID so stale launcher results
cannot address a later browser session.

## Installation

Use the native messaging host and Mozilla-signed extension from the same
Desktop Shell input. For example, in Home Manager:

```nix
{ inputs, pkgs, ... }:
let
  shellPackages = inputs.desktop-shell.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  programs.firefox = {
    enable = true;
    nativeMessagingHosts = [ shellPackages.browser-native-host ];
    policies.ExtensionSettings."desktop-shell-tabs@desktop-shell.local" = {
      installation_mode = "normal_installed";
      install_url = "file://${shellPackages.browser-extension}";
      updates_disabled = true;
    };
  };
  programs.desktop-shell.browserTabs.enable = true;
}
```

The browser installs the signed XPI at startup. Updating the flake input
updates the host and extension together. Users can disable the extension in
the add-on manager.

After installation, restart the browser and verify the bridge:

```console
$ desktop-shell debug browser-tabs state-path
```

The printed snapshot appears only while the extension is connected. If it does
not, run `desktop-shell doctor` and inspect the browser's extension diagnostics
for a native-host registration error. The doctor distinguishes disabled integration,
a disconnected browser, a stale snapshot left by a disconnected host, missing or
invalid snapshot data, and state that the running launcher has not loaded. A
ready result means the host, snapshot, and launcher agree on the connection and
snapshot revision; it does not test tab activation. Snapshot comparison can race
an update, so rerun a mismatch before treating it as persistent. Diagnostics
never print tab titles or URLs.

## Signing a release

Bump the version in `browser-extension/extension/manifest.json`, then build
the unsigned submission from the Desktop Shell checkout:

```sh
nix build --quiet "path:$PWD#browser-extension-unsigned" --no-link --print-out-paths
```

Upload that XPI as a new **unlisted** version of the existing Desktop Shell
Tabs add-on in the Mozilla Add-ons Developer Hub. After approval, save the
signed download as `browser-extension/desktop-shell-tabs.xpi` and include it
with the matching source in the release. The `browser-extension` package
distributes those exact bytes to every host.

## Compatibility

The extension requires Firefox 140 or a compatible Gecko-derived browser. It
uses Manifest V3, Firefox `browser.*` APIs, and native messaging. Tab groups are
included when the browser provides them. The native host accepts one connected
browser profile at a time; close the first profile's bridge connection before
connecting another.
