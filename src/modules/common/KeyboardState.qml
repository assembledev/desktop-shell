import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../config"

Scope {
  id: root

  property int layoutIndex: -1
  readonly property string label: layoutIndex >= 0 ? ShellConfig.keyboardLayoutLabel(layoutIndex) : "--"
  property bool refreshPending: false

  function refresh() {
    refreshPending = !sample.request();
  }

  function finish(index) {
    if (refreshPending)
      refresh();
    else
      layoutIndex = Number.isInteger(index) ? index : -1;
  }

  Timer {
    interval: 300000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "activelayout")
        root.refresh();
    }
  }

  HyprlandSnapshot {
    id: sample
    query: "devices"
    onSucceeded: function(devices) {
      root.finish(devices.keyboards.find(k => k.main === true)?.active_layout_index);
    }
    onFailed: root.finish(-1)
  }
}
