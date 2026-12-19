import QtQuick
import Quickshell
import Quickshell.Io

Scope {
  id: root
  property var taskHost: null

  function loadView() {
    loader.active = true;
    return loader.item;
  }

  function toggle() { loadView().toggleSheet(); }

  IpcHandler {
    target: "cheatsheet"
    function open(): void { root.loadView().openSheet(); }
    function close(): void { loader.item?.closeSheet(); }
    function toggle(): void { root.toggle(); }
  }

  Loader {
    id: loader
    active: false
    sourceComponent: CheatSheetView { taskHost: root.taskHost }
  }

  Timer {
    interval: 1200
    running: loader.item !== null && !loader.item.open
    onTriggered: loader.active = false
  }
}
