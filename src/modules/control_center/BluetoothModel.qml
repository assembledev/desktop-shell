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
  // Only release a scan we requested. BlueZ can confirm StartDiscovery after
  // Add device closes; setting discovering=false before then is a no-op.
  property BluetoothAdapter discoveryAdapter: null
  readonly property bool bluetoothDiscoveryStarted: bluetoothSessionActive && !!bluetoothAdapter?.discovering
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
    bluetoothSessionProc.exec([backend, "internal", "bluetooth", "session"]);
  }

  function endBluetoothSession() {
    bluetoothSessionActive = false;
    if (bluetoothSessionClosing)
      return;
    if (bluetoothSessionProc.running) {
      bluetoothSessionClosing = true;
      bluetoothSessionProc.write("close\n");
      bluetoothSessionStopTimer.restart();
    }
  }

  onBluetoothSessionActiveChanged: if (!bluetoothSessionActive) stopBluetoothDiscovery()
  Connections {
    target: root.discoveryAdapter
    function onDiscoveringChanged() {
      if (!root.bluetoothSessionActive || root.discoveryAdapter !== root.bluetoothAdapter)
        root.stopBluetoothDiscovery();
    }
  }

  function stopBluetoothDiscovery() {
    if (discoveryAdapter?.discovering) {
      discoveryAdapter.discovering = false;
      discoveryAdapter = null;
    }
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
    if (bluetoothOperation === "disable" && bluetoothSessionProc.running)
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
  Component.onDestruction: stopBluetoothDiscovery()
  onBluetoothAdapterChanged: if (adding) adding = false
  onBluetoothEnabledChanged: if (!bluetoothEnabled) adding = false
  onPairingRequestedChanged: {
    if (pairingRequested) {
      clearError();
      beginBluetoothSession();
    } else {
      endBluetoothSession();
    }
  }

  Timer {
    // A suspend can invalidate the discovery session while this page is open.
    interval: 3000
    running: root.bluetoothSessionActive || !!root.discoveryAdapter
    repeat: true
    onTriggered: {
      if (!root.bluetoothSessionActive) {
        // A cancelled start never reached the adapter.
        root.discoveryAdapter = null;
        return;
      }
      const now = Date.now();
      if (now - root.lastBluetoothPageTick > 10000) {
        root.endBluetoothSession();
        root.beginBluetoothSession();
      } else if (!root.bluetoothDiscoveryStarted) {
        root.pairingFailed("Couldn’t search for devices. Try Add device again.");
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

  Process {
    id: bluetoothSessionProc
    stdinEnabled: true
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function (data) {
        const line = String(data).trim();
        if (line === "ready" && !root.bluetoothSessionClosing && root.pairingRequested) {
          root.bluetoothSessionActive = true;
          if (!root.bluetoothAdapter.discovering) {
            root.discoveryAdapter = root.bluetoothAdapter;
            root.discoveryAdapter.discovering = true;
          }
          root.lastBluetoothPageTick = Date.now();
        }
      }
    }
    onExited: function (exitCode) {
      const wasClosing = root.bluetoothSessionClosing;
      bluetoothSessionStopTimer.stop();
      root.bluetoothSessionClosing = false;
      root.bluetoothSessionActive = false;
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
    id: bluetoothToggleProc
    onExited: exitCode => root.finishBluetoothOperation(exitCode)
  }

  Process {
    id: bluetoothActionProc
    onExited: exitCode => root.finishBluetoothOperation(exitCode)
  }
}
