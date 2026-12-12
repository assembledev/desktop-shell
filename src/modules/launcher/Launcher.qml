import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Scope {
  id: root
  property var taskHost: null

  LauncherView { id: view; taskHost: root.taskHost }

  IpcHandler {
    target: "launcher"
    function open(): void { view.openLauncher(); }
    function focus(): void { view.openFocusLauncher(); }
    function close(): void { view.closeLauncher(); }
    function toggle(): void { view.toggleLauncher(); }
    function browserStatus(): string {
      return JSON.stringify({ ready: true, enabled: view.browserTabsEnabled,
        connected: view.browserTabState?.connected === true,
        session: view.browserTabState?.session || "",
        generatedAt: view.browserTabState?.generatedAt || 0 });
    }
    function profileReady(profile: string): bool { return view.profileReady(profile); }
    function applyProfile(profile: string): void { view.applyProfile(profile); }
    function profileStatus(profile: string, refresh: bool): string {
      return JSON.stringify(view.profileStatus(profile, refresh));
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "custom" && event.data === "desktop-shell:launcher:toggle")
        view.toggleLauncher();
    }
  }
}
