import QtQuick
import Quickshell

ShellRoot {
  id: suite
  readonly property string scenario: Quickshell.env("SCAN_SCENARIO")
  property int step: 0
  BluetoothModel {
    id: model
    active: true
    backend: Quickshell.env("XDG_RUNTIME_DIR") + "/backend"
  }
  Timer {
    interval: 50; running: true; repeat: true
    onTriggered: {
      if (suite.step === 0 && model.bluetoothEnabled) {
        model.adding = true;
        suite.step++;
      } else if (suite.step === 1 && (suite.scenario === "cancel" ? model.bluetoothSessionActive : model.bluetoothDiscoveryStarted)) {
        model.active = false;
        suite.step++;
      } else if (suite.step === 2 && !model.bluetoothSessionClosing &&
                 !model.discoveryAdapter && model.bluetoothAdapter.discovering === (suite.scenario === "existing")) {
        Qt.quit();
      }
    }
  }
  Timer { interval: 4500; running: true; onTriggered: Qt.exit(1) }
}
