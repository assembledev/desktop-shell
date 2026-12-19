import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"
import "../config"

Scope {
  ScreenPlacement {
    id: placement
    configuration: ShellConfig
  }

  IpcHandler {
    target: "lockPreview"
    function open(): void { placement.capture(); }
    function close(): void { placement.clear(); }
    function toggle(): void {
      if (placement.matches())
        placement.clear();
      else
        placement.capture();
    }
  }

  Loader {
    active: placement.screen !== null
    sourceComponent: PanelWindow {
      screen: placement.screen
      visible: true
      color: "transparent"
      WlrLayershell.namespace: "quickshell:lockPreview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.exclusionMode: ExclusionMode.Ignore
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }

      SystemClock {
        id: clock
        precision: SystemClock.Minutes
      }

      LockView {
        anchors.fill: parent
        wallpaperPath: WallpaperSelection.savedPath
        clockText: Qt.formatDateTime(clock.date, "HH:mm")
        dateText: Qt.formatDateTime(clock.date, "dddd, MMMM dd")
        userText: Quickshell.env("USER") || Quickshell.env("LOGNAME")
        keyboardText: ShellConfig.keyboardLayoutLabel(0)
        batteryVisible: true
        batteryText: "44%"
        batteryIcon: "󰂄"
        compactStatus: Quickshell.env("DESKTOP_SHELL_BAR_COMPACT") === "1"
        passwordLength: 0
        message: ""
        failed: false
        authRunning: false

        onClear: placement.clear()
      }
    }
  }
}
