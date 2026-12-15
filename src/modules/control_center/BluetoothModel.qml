import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import "Backend.js" as Backend

Scope {
  id: root

  required property string backend
  required property bool active

  readonly property BluetoothAdapter bluetoothAdapter: Bluetooth.defaultAdapter
  readonly property bool bluetoothAvailable: bluetoothAdapter !== null
  readonly property bool bluetoothEnabled: bluetoothAdapter?.enabled ?? false
  readonly property bool bluetoothDiscoverable: bluetoothAdapter?.discoverable ?? false
  readonly property var bluetoothDevices: bluetoothEnabled
    ? Array.from(bluetoothAdapter.devices.values).sort(function (a, b) {
      if (a.connected !== b.connected)
        return a.connected ? -1 : 1;
      return a.name.localeCompare(b.name);
    }) : []
  property string bluetoothOperation: ""
  property string bluetoothOperationAddress: ""
  property string bluetoothError: ""
  property bool bluetoothSessionActive: false
  property bool bluetoothSessionClosing: false
  property bool bluetoothDiscoveryStarted: false
  property bool bluetoothDiscoveryStopRequested: false
  property bool adding: false
  property string errorAddress: ""
  readonly property bool pairingRequested: active && adding && bluetoothEnabled && bluetoothOperation !== "disable"
  readonly property bool bluetoothBusy: bluetoothOperation.length > 0
  property double lastBluetoothPageTick: 0
  function bluetoothConnectedDevices() {
    return bluetoothDevices.filter(function (device) {
      return Boolean(device?.connected);
    });
  }

  function bluetoothSavedDevices() {
    return bluetoothDevices.filter(function (device) {
      return device?.paired && !device.connected;
    });
  }

  function bluetoothNearbyDevices() {
    return bluetoothDevices.filter(function (device) {
      return device && !device.paired && !device.connected;
    });
  }

  function bluetoothSummaryText() {
    if (!bluetoothAvailable)
      return "Unavailable";
    if (bluetoothOperation === "enable")
      return "Turning on";
    if (bluetoothOperation === "disable")
      return "Turning off";
    if (!bluetoothEnabled)
      return "Off";

    const connected = bluetoothConnectedDevices();
    if (connected.length === 1)
      return connected[0].name;
    if (connected.length > 1)
      return connected.length + " connected";
    return bluetoothDiscoverable ? "On · visible" : "On · private";
  }

  function bluetoothDeviceIcon(device) {
    const icon = String(device?.icon || "").toLowerCase();
    if (icon.includes("speaker") || icon === "audio-card")
      return "speaker";
    if (icon.includes("display") || icon.includes("television"))
      return "display";
    if (icon.includes("audio") || icon.includes("headset") || icon.includes("headphones"))
      return "headphones";
    if (icon.includes("keyboard"))
      return "keyboard";
    if (icon.includes("mouse") || icon.includes("pointing"))
      return "mouse";
    if (icon.includes("game"))
      return "game";
    if (icon.includes("phone"))
      return "phone";
    if (icon.includes("computer"))
      return "display";
    return "bluetooth";
  }

  function bluetoothDeviceAction(device) {
    if (bluetoothOperationAddress === device.address) {
      switch (bluetoothOperation) {
      case "pair": return "Pairing…";
      case "connect": return "Connecting…";
      case "disconnect": return "Disconnecting…";
      case "remove": return "Forgetting…";
      }
    }
    return device.connected ? "" : device.paired ? "Connect" : "Pair";
  }

  function clearError() {
    bluetoothError = "";
    errorAddress = "";
  }

  function pairingFailed(message) {
    adding = false;
    errorAddress = "";
    bluetoothError = message;
  }

  function beginBluetoothSession() {
    if (!pairingRequested)
      return;
    if (bluetoothSessionActive || bluetoothSessionProc.running)
      return;

    bluetoothSessionClosing = false;
    bluetoothSessionProc.exec([backend, "bluetooth", "session"]);
  }

  function endBluetoothSession() {
    bluetoothSessionActive = false;
    stopBluetoothDiscovery();
    if (bluetoothSessionClosing)
      return;
    if (bluetoothSessionProc.running) {
      bluetoothSessionClosing = true;
      bluetoothSessionProc.write("close\n");
      bluetoothSessionStopTimer.restart();
    }
  }

  function stopBluetoothDiscovery() {
    if (!bluetoothDiscoveryProc.running)
      return;
    if (bluetoothDiscoveryStopRequested)
      return;

    bluetoothDiscoveryStopRequested = true;
    bluetoothDiscoveryStopTimer.restart();
    if (bluetoothDiscoveryStarted)
      bluetoothDiscoveryProc.write("scan off\n");
  }

  function startBluetoothDiscovery() {
    if (!pairingRequested || !bluetoothSessionActive || bluetoothDiscoveryProc.running)
      return;

    bluetoothDiscoveryStarted = false;
    bluetoothDiscoveryStopRequested = false;
    bluetoothDiscoveryStopTimer.stop();
    bluetoothDiscoveryProc.running = true;
  }

  function toggleBluetooth() {
    if (bluetoothBusy || !bluetoothAvailable)
      return;
    clearError();
    adding = false;
    bluetoothOperation = bluetoothEnabled ? "disable" : "enable";
    bluetoothOperationAddress = "";
    startBluetoothToggle();
  }

  function startBluetoothToggle() {
    if (bluetoothOperation !== "enable" && bluetoothOperation !== "disable")
      return;
    if (bluetoothToggleProc.running)
      return;
    // Session cleanup changes the same adapter properties as the off command.
    if (bluetoothOperation === "disable" && (bluetoothSessionProc.running || bluetoothDiscoveryProc.running))
      return;
    bluetoothToggleProc.exec(Backend.command(backend, ["bluetooth", bluetoothOperation === "disable" ? "off" : "on"], 15));
  }

  function runBluetoothDeviceAction(device, remove = false) {
    if (bluetoothBusy || !bluetoothEnabled || !device?.address)
      return;
    if (remove && !device.paired)
      return;
    const action = remove ? "remove" : device.connected ? "disconnect" : device.paired ? "connect" : "pair";
    if (action === "pair" && (!pairingRequested || !bluetoothSessionActive))
      return;
    clearError();
    bluetoothOperation = action;
    bluetoothOperationAddress = String(device.address);
    bluetoothActionProc.exec(Backend.command(backend, ["bluetooth", action, bluetoothOperationAddress], action === "pair" ? 35 : 20));
  }

  function finishBluetoothOperation(exitCode) {
    if (exitCode !== 0) {
      errorAddress = bluetoothOperationAddress;
      switch (bluetoothOperation) {
      case "pair":
        bluetoothError = exitCode === 3 ? "Paired, but couldn’t connect."
          : exitCode === 4 ? "Paired, but couldn’t trust this device."
          : "Couldn’t pair. Check pairing mode.";
        break;
      case "connect": bluetoothError = "Couldn’t connect. Check device range."; break;
      case "disconnect": bluetoothError = "Couldn’t disconnect this device."; break;
      case "remove": bluetoothError = "Couldn’t forget this device."; break;
      default: bluetoothError = "Couldn’t change Bluetooth state.";
      }
    }
    bluetoothOperation = "";
    bluetoothOperationAddress = "";
  }

  onActiveChanged: if (!active) {
    adding = false;
    clearError();
  }
  onBluetoothEnabledChanged: if (!bluetoothEnabled) adding = false
  onPairingRequestedChanged: {
    if (pairingRequested) {
      clearError();
      lastBluetoothPageTick = Date.now();
      beginBluetoothSession();
    } else {
      endBluetoothSession();
    }
  }

  Timer {
    // A suspend can invalidate the discovery session while this page is open.
    interval: 3000
    running: root.pairingRequested
    repeat: true
    onTriggered: {
      const now = Date.now();
      if (now - root.lastBluetoothPageTick > 10000) {
        root.endBluetoothSession();
        root.beginBluetoothSession();
      }
      root.lastBluetoothPageTick = now;
    }
  }

  Timer {
    id: bluetoothSessionStopTimer
    // Starting and restoring both adapter properties can each take 1.2 s.
    interval: 5500
    repeat: false
    onTriggered: {
      if (bluetoothSessionProc.running)
        bluetoothSessionProc.running = false;
    }
  }

  Timer {
    id: bluetoothDiscoveryStopTimer
    interval: 1500
    repeat: false
    onTriggered: {
      if (bluetoothDiscoveryProc.running)
        bluetoothDiscoveryProc.running = false;
    }
  }

  Process {
    id: bluetoothSessionProc
    stdinEnabled: true
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function (data) {
        const line = String(data).trim();
        if (line === "ready" && !root.bluetoothSessionClosing && root.pairingRequested) {
          root.bluetoothSessionActive = true;
          root.startBluetoothDiscovery();
        }
      }
    }
    onExited: function (exitCode) {
      const wasClosing = root.bluetoothSessionClosing;
      bluetoothSessionStopTimer.stop();
      root.bluetoothSessionClosing = false;
      root.bluetoothSessionActive = false;
      root.stopBluetoothDiscovery();
      root.startBluetoothToggle();

      if (!wasClosing && root.pairingRequested)
        root.pairingFailed("Couldn’t keep pairing mode active. Try Add device again.");
      else if (wasClosing && exitCode !== 0 && root.bluetoothEnabled)
        root.pairingFailed("Couldn’t restore Bluetooth privacy. Check adapter visibility.");
      else if (root.pairingRequested)
        Qt.callLater(root.beginBluetoothSession);
    }
  }

  Process {
    id: bluetoothDiscoveryProc
    command: [backend, "bluetooth", "discover"]
    stdinEnabled: true
    onStarted: bluetoothDiscoveryProc.write("scan on\n")
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function (data) {
        const line = String(data).replace(/\x1b\[[0-9;]*m/g, "").trim();
        if (line.includes("Discovery started")) {
          root.bluetoothDiscoveryStarted = true;
          if (root.bluetoothDiscoveryStopRequested)
            bluetoothDiscoveryProc.write("scan off\n");
        } else if (line.includes("Discovery stopped")) {
          root.bluetoothDiscoveryStarted = false;
          bluetoothDiscoveryProc.write("quit\n");
        } else if (line.includes("Failed to start discovery") || line.includes("Failed to stop discovery")) {
          if (!root.bluetoothDiscoveryStopRequested)
            root.pairingFailed("Couldn’t search for devices. Try Add device again.");
          bluetoothDiscoveryProc.write("quit\n");
        }
      }
    }
    onExited: {
      const stopped = root.bluetoothDiscoveryStopRequested;
      bluetoothDiscoveryStopTimer.stop();
      root.bluetoothDiscoveryStarted = false;
      root.bluetoothDiscoveryStopRequested = false;
      root.startBluetoothToggle();
      if (stopped)
        root.startBluetoothDiscovery();
      else if (root.pairingRequested)
        root.pairingFailed("Discovery stopped. Try Add device again.");
    }
  }

  Process {
    id: bluetoothToggleProc
    onExited: exitCode => root.finishBluetoothOperation(exitCode)
  }

  Process {
    id: bluetoothActionProc
    onExited: exitCode => root.finishBluetoothOperation(exitCode)
  }
}
