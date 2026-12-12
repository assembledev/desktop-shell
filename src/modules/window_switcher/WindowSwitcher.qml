import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "../common"

Scope {
  id: root
  property var taskHost: null

  HyprlandAdapter { id: hyprland }

  WindowSwitcherView { id: view; taskHost: root.taskHost }

  function routeDirection(code) {
    const directions = {
      l: "left",
      r: "right",
      u: "up",
      d: "down"
    };
    const direction = directions[code];
    if (!direction)
      return;

    if (view.sessionActive) {
      view.selectDirection(direction);
      return;
    }

    hyprland.focusDirection(code);
  }

  IpcHandler {
    target: "windowSwitcher"
    function alttab(action: string): void { view.altTab(action); }
    function commit(): void { view.commit(); }
    function cancel(): void { view.cancel(); }
    function direction(code: string): void {
      root.routeDirection(code);
    }
  }

  Connections {
    target: Hyprland

    function onRawEvent(event) {
      if (event.name !== "custom")
        return;

      const prefix = "desktop-shell:window-switcher:";
      const payload = String(event.data || "");
      if (!payload.startsWith(prefix))
        return;

      const action = payload.slice(prefix.length);
      if (action === "next" || action === "prev")
        view.altTab(action);
      else if (action === "commit")
        view.commit();
      else if (action === "cancel")
        view.cancel();
      else if (action.startsWith("direction:"))
        root.routeDirection(action.slice("direction:".length));
    }
  }
}
