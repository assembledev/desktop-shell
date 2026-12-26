pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../common/HyprlandWorkspace.js" as HyprlandWorkspaceModel

QtObject {
  id: root

  readonly property string outputName: Quickshell.env("DESKTOP_SHELL_OUTPUT")
  readonly property var screens: Quickshell.screens || []
  readonly property string focusedOutputName: String(Hyprland.focusedMonitor?.name || "")
  readonly property var barScreens: {
    if (outputName.length === 0)
      return screens;
    const configured = screens.find(candidate => String(candidate.name) === outputName);
    return configured ? [configured] : screens.slice(0, 1);
  }

  readonly property var workspaces: {
    const raw = Quickshell.env("DESKTOP_SHELL_WORKSPACES_JSON");
    try {
      const parsed = JSON.parse(raw || "[]").filter(function(item) {
        return Number.isInteger(Number(item?.id)) && Number(item.id) > 0;
      }).map(function(item, index) {
        return {
          id: Number(item.id),
          label: String(item.label || item.id),
          x: Number.isFinite(Number(item.x)) ? Number(item.x) : index,
          y: Number.isFinite(Number(item.y)) ? Number(item.y) : 0
        };
      });
      if (parsed.length > 0)
        return parsed;
    } catch (error) {
      console.error("desktop-shell: invalid workspace topology: " + error);
    }
    return [];
  }

  function workspaceItems(outputName) {
    return HyprlandWorkspaceModel.items(workspaces, Hyprland.workspaces.values, outputName);
  }

  readonly property var keyboardLayoutLabels: {
    try {
      const parsed = JSON.parse(Quickshell.env("DESKTOP_SHELL_KEYBOARD_LABELS_JSON") || "[]");
      if (Array.isArray(parsed) && parsed.length > 0)
        return parsed.map(function(label) { return String(label); });
    } catch (error) {
      console.error("desktop-shell: invalid keyboard layout labels: " + error);
    }
    return ["EN"];
  }

  function keyboardLayoutLabel(index) {
    const numericIndex = Math.max(0, Number(index || 0));
    const label = String(keyboardLayoutLabels[numericIndex] || "").trim();
    return label.length > 0 ? label : "--";
  }

  function workspace(id) {
    const numericId = Number(id);
    return workspaces.find(function(item) { return item.id === numericId; }) || null;
  }

  function workspaceLabel(id) {
    const item = workspace(id);
    return item ? item.label : String(id);
  }
}
