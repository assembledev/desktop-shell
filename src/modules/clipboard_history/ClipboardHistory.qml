pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../common"
import "../config"

Scope {
  id: root
  property var taskHost: null

  function openPicker(screen) {
    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    picker.open = true;
    picker.focusSearch();
  }

  function cancelTask() {
    picker.open = false;
    surfaceTransition.snapDismissed();
  }

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: picker.open = false
  }

  MotionTransition {
    id: surfaceTransition
    requested: picker.open
    onPresentedChanged: if (!presented) picker.reset()
  }

  IpcHandler {
    target: "clipboardHistory"
    function open(): void { root.openPicker(); }
    function close(): void { picker.open = false; }
    function toggle(): void {
      if (picker.open && placement.matches())
        picker.open = false;
      else
        root.openPicker();
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "custom" && event.data === "desktop-shell:clipboard-history:open")
        root.openPicker();
    }
  }

  PanelWindow {
    screen: placement.screen
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.namespace: "quickshell:clipboardHistory"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: picker.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    Rectangle {
      anchors.fill: parent
      color: Theme.surfaceScrim
      opacity: surfaceTransition.progress
    }

    MouseArea {
      anchors.fill: parent
      enabled: picker.open
      onClicked: picker.open = false
    }

    ClipboardPicker {
      id: picker
      opacity: surfaceTransition.panelOpacity
      onOpenChanged: if (!open && root.taskHost) root.taskHost.releaseTask(root)
    }
  }
}
