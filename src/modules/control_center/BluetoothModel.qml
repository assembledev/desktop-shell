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
  property string pendingBluetoothForgetAddress: ""
  readonly property bool bluetoothBusy: bluetoothOperation.length > 0
  property double lastBluetoothPageTick: 0
  function bluetoothConnectedDevices() {
    return bluetoothDevices.filter(function (device) {
      return Boolean(device?.connected);
    });
  }

  function bluetoothPairedDevices() {
    return bluetoothDevices.filter(function (device) {
      return Boolean(device?.paired);
    });
  }

  function bluetoothNearbyDevices() {
    return bluetoothDevices.filter(function (device) {
      return !Boolean(device?.paired);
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
    return "On · private";
  }

  function bluetoothHeaderSubtitle() {
    if (!bluetoothAvailable)
      return "No Bluetooth adapter is available";
    if (bluetoothOperation === "enable")
      return "Turning Bluetooth on…";
    if (bluetoothOperation === "disable")
      return "Turning Bluetooth off…";
    if (!bluetoothEnabled)
      return "Radio is disabled";

    const connected = bluetoothConnectedDevices().length;
    if (bluetoothDiscoverable)
      return connected > 0 ? connected + " connected · visible for pairing" : "Visible for pairing";
    return connected > 0 ? connected + " connected · hidden" : "On · hidden from new devices";
  }

  function bluetoothDeviceIcon(device) {
    const icon = String(device?.icon || "").toLowerCase();
    if (icon.includes("audio") || icon.includes("headset") || icon.includes("headphones"))
      return "";
    if (icon.includes("keyboard"))
      return "";
    if (icon.includes("mouse") || icon.includes("pointing"))
      return "󰍽";
    if (icon.includes("game"))
      return "";
    if (icon.includes("phone"))
      return "";
    if (icon.includes("computer"))
      return "";
    return "󰂯";
  }

  function bluetoothDeviceDescription(device) {
    const details = [];
    if (device?.connected)
      details.push("Connected");
    else if (device?.paired)
      details.push("Paired");
    else
      details.push("Nearby");

    if (device?.batteryAvailable)
      details.push(Math.round(device.battery * 100) + "% battery");
    return details.join(" · ");
  }

  function bluetoothDeviceAction(device) {
    if (bluetoothOperationAddress === device?.address) {
      if (bluetoothOperation === "pair")
        return "Pairing…";
      if (bluetoothOperation === "connect")
        return "Connecting…";
      if (bluetoothOperation === "disconnect")
        return "Disconnecting…";
    }
    if (device?.connected)
      return "Disconnect";
    if (device?.paired)
      return "Connect";
    return "Pair";
  }

  function cleanBluetoothError(message, fallback) {
    const cleaned = String(message || "").replace(/\x1b\[[0-9;]*m/g, "").replace(/^\s*Failed to [^:]+:\s*/i, "").replace(/^\s*Error:\s*/i, "").replace(/org\.bluez\.Error\.[A-Za-z]+\s*/g, "").replace(/\s+/g, " ").trim();
    return cleaned.length > 0 ? cleaned : fallback;
  }

  function beginBluetoothSession() {
    if (!active || !bluetoothEnabled || bluetoothOperation === "disable" || bluetoothOperation === "enable")
      return;
    if (bluetoothSessionActive || bluetoothSessionProc.running)
      return;

    bluetoothSessionClosing = false;
    bluetoothSessionProc.output = "";
    bluetoothSessionProc.exec([backend, "bluetooth", "session"]);
  }

  function endBluetoothSession() {
    bluetoothSessionActive = false;
    bluetoothDiscoveryRestartTimer.stop();
    stopBluetoothDiscovery();
    if (bluetoothSessionProc.running) {
      bluetoothSessionClosing = true;
      bluetoothSessionProc.write("close\n");
      bluetoothSessionStopTimer.restart();
    } else {
      bluetoothSessionClosing = false;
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
    if (bluetoothDiscoveryProc.running)
      return;

    bluetoothDiscoveryStarted = false;
    bluetoothDiscoveryStopRequested = false;
    bluetoothDiscoveryStopTimer.stop();
    bluetoothDiscoveryProc.running = true;
  }

  function restartBluetoothDiscovery() {
    if (!bluetoothSessionActive) {
      beginBluetoothSession();
      return;
    }
    if (bluetoothDiscoveryProc.running)
      stopBluetoothDiscovery();
    else
      bluetoothDiscoveryRestartTimer.restart();
  }

  function toggleBluetooth() {
    if (bluetoothBusy || !bluetoothAvailable)
      return;
    bluetoothError = "";
    bluetoothOperation = bluetoothEnabled ? "disable" : "enable";
    bluetoothOperationAddress = "";
    if (bluetoothEnabled)
      endBluetoothSession();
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
    bluetoothToggleProc.output = "";
    bluetoothToggleProc.exec(Backend.command(backend, ["bluetooth", bluetoothOperation === "disable" ? "off" : "on"], 15));
  }

  function runBluetoothDeviceAction(device) {
    if (bluetoothBusy || !bluetoothEnabled || !device?.address)
      return;

    bluetoothError = "";
    bluetoothOperation = device.connected ? "disconnect" : (device.paired ? "connect" : "pair");
    bluetoothOperationAddress = String(device.address);
    bluetoothActionProc.output = "";
    bluetoothActionProc.exec(Backend.command(backend, ["bluetooth", bluetoothOperation, bluetoothOperationAddress], 35));
  }

  function forgetBluetoothDevice(device) {
    if (bluetoothBusy || !bluetoothEnabled || !device?.paired || !device?.address)
      return;

    bluetoothError = "";
    bluetoothOperation = "remove";
    bluetoothOperationAddress = String(device.address);
    bluetoothActionProc.output = "";
    bluetoothActionProc.exec(Backend.command(backend, ["bluetooth", "remove", bluetoothOperationAddress], 20));
  }

  function requestForgetBluetoothDevice(device) {
    if (bluetoothBusy || !bluetoothEnabled || !device?.paired || !device?.address)
      return;

    const address = String(device.address);
    if (pendingBluetoothForgetAddress === address) {
      pendingBluetoothForgetAddress = "";
      bluetoothForgetTimer.stop();
      forgetBluetoothDevice(device);
      return;
    }

    pendingBluetoothForgetAddress = address;
    bluetoothForgetTimer.restart();
  }

  function finishBluetoothOperation(exitCode, output, fallbackError) {
    const resumePairing = bluetoothOperation === "enable" || (bluetoothOperation === "disable" && exitCode !== 0);
    if (exitCode !== 0)
      bluetoothError = cleanBluetoothError(output, fallbackError);
    bluetoothOperation = "";
    bluetoothOperationAddress = "";
    pendingBluetoothForgetAddress = "";
    bluetoothForgetTimer.stop();
    if (resumePairing)
      beginBluetoothSession();
  }

  onActiveChanged: {
    lastBluetoothPageTick = Date.now();
    if (active)
      beginBluetoothSession();
    else {
      pendingBluetoothForgetAddress = "";
      bluetoothForgetTimer.stop();
      endBluetoothSession();
    }
  }

  onBluetoothEnabledChanged: {
    if (bluetoothEnabled)
      beginBluetoothSession();
    else if (active)
      endBluetoothSession();
  }

  Timer {
    // A suspend can invalidate the discovery session while this page is open.
    interval: 3000
    running: root.active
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
    interval: 1200
    repeat: false
    onTriggered: {
      if (bluetoothSessionProc.running)
        bluetoothSessionProc.running = false;
    }
  }

  Timer {
    id: bluetoothDiscoveryRestartTimer
    interval: 350
    repeat: false
    onTriggered: {
      if (root.bluetoothSessionActive && root.active)
        root.startBluetoothDiscovery();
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

  Timer {
    id: bluetoothForgetTimer
    interval: 4000
    repeat: false
    onTriggered: root.pendingBluetoothForgetAddress = ""
  }

  Process {
    id: bluetoothSessionProc
    property string output: ""
    stdinEnabled: true
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function (data) {
        const line = String(data).trim();
        bluetoothSessionProc.output = (bluetoothSessionProc.output + "\n" + line).trim();
        if (line === "ready" && !root.bluetoothSessionClosing && root.bluetoothOperation !== "disable" && root.active && root.bluetoothEnabled) {
          root.bluetoothSessionActive = true;
          root.startBluetoothDiscovery();
        }
      }
    }
    stderr: StdioCollector {
      onStreamFinished: bluetoothSessionProc.output = (bluetoothSessionProc.output + "\n" + text).trim()
    }
    onExited: function (exitCode) {
      const wasClosing = root.bluetoothSessionClosing;
      bluetoothSessionStopTimer.stop();
      root.bluetoothSessionClosing = false;
      root.bluetoothSessionActive = false;
      root.stopBluetoothDiscovery();
      root.startBluetoothToggle();

      if (!wasClosing && root.active && root.bluetoothEnabled)
        root.bluetoothError = root.cleanBluetoothError(output, "Pairing mode ended unexpectedly");
      else if (wasClosing && root.active && root.bluetoothEnabled)
        Qt.callLater(function () {
          root.beginBluetoothSession();
        });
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
          root.bluetoothError = root.cleanBluetoothError(line, "Bluetooth discovery failed");
          bluetoothDiscoveryProc.write("quit\n");
        }
      }
    }
    onExited: {
      bluetoothDiscoveryStopTimer.stop();
      root.bluetoothDiscoveryStarted = false;
      root.bluetoothDiscoveryStopRequested = false;
      root.startBluetoothToggle();
      if (root.bluetoothSessionActive && root.active)
        bluetoothDiscoveryRestartTimer.restart();
    }
  }

  Process {
    id: bluetoothToggleProc
    property string output: ""
    stdout: StdioCollector {
      onStreamFinished: bluetoothToggleProc.output = (bluetoothToggleProc.output + "\n" + text).trim()
    }
    stderr: StdioCollector {
      onStreamFinished: bluetoothToggleProc.output = (bluetoothToggleProc.output + "\n" + text).trim()
    }
    onExited: function (exitCode) {
      root.finishBluetoothOperation(exitCode, output, "Could not change Bluetooth state");
    }
  }

  Process {
    id: bluetoothActionProc
    property string output: ""
    stdout: StdioCollector {
      onStreamFinished: bluetoothActionProc.output = (bluetoothActionProc.output + "\n" + text).trim()
    }
    stderr: StdioCollector {
      onStreamFinished: bluetoothActionProc.output = (bluetoothActionProc.output + "\n" + text).trim()
    }
    onExited: function (exitCode) {
      const action = root.bluetoothOperation;
      const fallback = action === "pair" ? "Could not pair with this device" : (action === "connect" ? "Could not connect to this device" : (action === "disconnect" ? "Could not disconnect this device" : "Could not forget this device"));
      root.finishBluetoothOperation(exitCode, output, fallback);
    }
  }
}
