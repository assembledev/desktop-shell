import QtQuick
import Quickshell
import Quickshell.Networking
import Quickshell.Io
import "Backend.js" as Backend

Scope {
  id: root

  required property string backend
  property bool scannerActive: false
  property bool commandScanActive: false
  property var scannerDevice: null

  readonly property bool backendAvailable: Networking.backend === NetworkBackendType.NetworkManager
  readonly property bool enabled: Networking.wifiEnabled
  readonly property bool hardwareEnabled: Networking.wifiHardwareEnabled
  readonly property var devices: Networking.devices.values.filter(function(candidate) {
    return candidate && candidate.type === DeviceType.Wifi;
  })
  readonly property var device: {
    for (const candidate of devices) {
      if (candidate.connected)
        return candidate;
    }
    return devices.length > 0 ? devices[0] : null;
  }
  readonly property bool adapterAvailable: backendAvailable && hardwareEnabled && device !== null
  readonly property bool connected: Boolean(device?.connected)
  readonly property var networks: {
    if (!device)
      return [];

    return [...device.networks.values].sort(function(left, right) {
      if (left.connected !== right.connected)
        return left.connected ? -1 : 1;
      if (left.known !== right.known)
        return left.known ? -1 : 1;
      return Number(right.signalStrength || 0) - Number(left.signalStrength || 0);
    });
  }
  readonly property var activeNetwork: {
    for (const network of networks) {
      if (network.connected)
        return network;
    }
    return null;
  }
  readonly property var changingNetwork: {
    for (const network of networks) {
      if (network.stateChanging)
        return network;
    }
    return null;
  }
  readonly property string ssid: String(activeNetwork?.name || "")
  readonly property int signal: Math.round(Number(activeNetwork?.signalStrength || 0) * 100)
  readonly property bool busy: changingNetwork !== null || connecting || disconnecting
  readonly property bool connecting: device?.state === ConnectionState.Connecting
    || changingNetwork?.state === ConnectionState.Connecting
  readonly property bool disconnecting: device?.state === ConnectionState.Disconnecting
    || changingNetwork?.state === ConnectionState.Disconnecting

  readonly property bool toggleAvailable: adapterAvailable && !busy
  property var target: null
  property string prompt: ""
  property string errorMessage: ""
  property bool savedAtSelection: false
  property string refreshMessage: ""

  function saved(network) {
    // NetworkManager can create a profile before authentication finishes.
    return target === network && prompt === "password" ? savedAtSelection : network.known;
  }

  function select(network, mode) {
    if (target !== network) {
      prompt = "";
      savedAtSelection = Boolean(network?.known);
      target = network;
    }
    prompt = mode;
    errorMessage = "";
  }

  function clearConnectionRequest() {
    select(null, "");
  }

  onNetworksChanged: {
    if (target && (target.connected || !networks.includes(target)))
      clearConnectionRequest();
  }
  onAdapterAvailableChanged: if (!adapterAvailable) clearConnectionRequest()

  function summaryText() {
    if (!root.backendAvailable || !root.hardwareEnabled || !root.device)
      return "Unavailable";
    if (!root.enabled)
      return "Off";
    if (root.connecting)
      return root.changingNetwork?.name ? "Joining " + root.changingNetwork.name : "Connecting";
    if (root.disconnecting)
      return "Disconnecting";
    if (root.connected)
      return root.ssid.length > 0 ? root.ssid : "Connected";
    return "On · no network";
  }

  function canScan() {
    return root.enabled && root.adapterAvailable;
  }

  function networkSignal(network) {
    return Math.round(Number(network?.signalStrength || 0) * 100);
  }

  function needsPsk(network) {
    return network?.security === WifiSecurityType.WpaPsk || network?.security === WifiSecurityType.Wpa2Psk || network?.security === WifiSecurityType.Sae;
  }

  function openNetwork(network) {
    return network.security === WifiSecurityType.Open || network.security === WifiSecurityType.Owe;
  }

  function join(network) {
    if (!canScan() || busy || network.connected)
      return;
    if (network.known) {
      select(network, "");
      network.connect();
    } else if (needsPsk(network)) {
      select(network, "password");
    } else if (openNetwork(network)) {
      select(network, "open");
    } else {
      select(network, "error");
      errorMessage = "Set up this network in NetworkManager first.";
    }
  }

  function connectionFailed(network, reason) {
    if (network !== target)
      return;
    const authentication = reason === ConnectionFailReason.NoSecrets
      || reason === ConnectionFailReason.WifiAuthTimeout || reason === ConnectionFailReason.WifiClientFailed;
    if (authentication && needsPsk(network)) {
      prompt = "password";
      errorMessage = "Couldn’t sign in. Check the password and try again.";
    } else {
      prompt = "error";
      errorMessage = reason === ConnectionFailReason.WifiNetworkLost ? "Network out of range."
        : reason === ConnectionFailReason.NoSecrets ? "Update credentials in NetworkManager."
        : "Couldn’t connect. Try again.";
    }
  }

  function connectWifi(network, password) {
    if (!canScan() || busy || target !== network || network.connected)
      return;
    errorMessage = "";
    if (prompt === "password" && password && needsPsk(network)) {
      if (network.security !== WifiSecurityType.Sae && (password.length < 8
          || (password.length > 63 && !/^[0-9a-fA-F]{64}$/.test(password)))) {
        errorMessage = "Use 8–63 characters or a 64-digit hexadecimal key.";
        return;
      }
      network.connectWithPsk(password);
    } else if (prompt === "open" && openNetwork(network)) {
      prompt = "";
      network.connect();
    }
  }

  function forget(network) {
    if (busy || target !== network || !network.known || network.connected)
      return;
    clearConnectionRequest();
    network.forget();
  }

  function disconnectWifi(network) {
    if (busy || !network?.connected)
      return;
    clearConnectionRequest();
    network.disconnect();
  }

  function toggle() {
    if (!toggleAvailable)
      return;
    clearConnectionRequest();
    setEnabled(!enabled);
  }

  // Switching scannerEnabled off also removes unsaved networks from the
  // model. Request an explicit scan without dropping their delegates.
  function scan() {
    if (!canScan() || busy || refresh.running || !device.name)
      return;
    refreshFeedback.stop();
    refreshMessage = "Requesting refresh…";
    refresh.exec(Backend.command(backend, ["network", "rescan", device.name]));
  }

  Process {
    id: refresh
    onExited: exitCode => {
      root.refreshMessage = exitCode === 0 ? "Refresh requested" : "Couldn’t refresh networks";
      refreshFeedback.restart();
    }
  }

  Timer {
    id: refreshFeedback
    interval: 2000
    onTriggered: root.refreshMessage = ""
  }

  IpcHandler {
    target: "wifi"
    function status(): string { return JSON.stringify(root.snapshot()); }
    function command(action: string, network: string): string {
      return JSON.stringify(root.command(action, network));
    }
  }

  function syncScanner() {
    if (scannerDevice && scannerDevice !== device)
      scannerDevice.scannerEnabled = false;

    scannerDevice = device;
    if (!scannerDevice)
      return;

    scannerDevice.scannerEnabled = (scannerActive || commandScanActive) && enabled && hardwareEnabled;
  }

  function setEnabled(nextEnabled) {
    Networking.wifiEnabled = nextEnabled;
  }

  function snapshot() {
    return {
      available: backendAvailable && device !== null, hardwareEnabled: hardwareEnabled,
      enabled: enabled, connected: connected, busy: busy, ssid: ssid, signal: signal,
      scanning: enabled && hardwareEnabled && (commandScanActive || scannerActive),
      networks: networks.map(function(network) {
        return { ssid: String(network.name || ""), known: Boolean(network.known),
                 connected: Boolean(network.connected), busy: Boolean(network.stateChanging),
                 signal: Math.round(Number(network.signalStrength || 0) * 100) };
      })
    };
  }

  function command(action, name) {
    if (!backendAvailable || !device || !hardwareEnabled)
      return { error: { code: "unavailable", message: "Wi-Fi adapter is unavailable or hardware-blocked" } };
    if (action === "on" || action === "off") {
      setEnabled(action === "on");
      return { accepted: true, enabled: action === "on" };
    }
    if (!enabled)
      return { error: { code: "unavailable", message: "Wi-Fi is disabled" } };
    if (action === "scan") {
      if (scannerActive || commandScanActive)
        scan();
      commandScanActive = true;
      commandScanTimer.restart();
      return { accepted: true, action: "scan" };
    }
    const matches = networks.filter(function(network) { return network.name === name; });
    if (matches.length !== 1)
      return { error: { code: "not-found", message: "No unique visible Wi-Fi network matches the SSID" } };
    const network = matches[0];
    if (busy || network.stateChanging)
      return { error: { code: "busy", message: "A Wi-Fi operation is already in progress" } };
    if (action === "connect") {
      if (network.connected)
        return { accepted: true, ssid: name, connected: true };
      if (!network.known)
        return { error: { code: "authentication-required", message: "Authenticate in the Wi-Fi panel first; CLI connects saved networks" } };
      network.connect();
    } else if (action === "disconnect") {
      network.disconnect();
    } else {
      return { error: { code: "invalid-argument", message: "Unknown Wi-Fi operation" } };
    }
    return { accepted: true, ssid: name, action: action };
  }

  Timer {
    id: commandScanTimer
    interval: 15000
    onTriggered: root.commandScanActive = false
  }

  onCommandScanActiveChanged: syncScanner()
  onDeviceChanged: syncScanner()
  onScannerActiveChanged: {
    if (!scannerActive)
      clearConnectionRequest();
    syncScanner();
  }
  onEnabledChanged: {
    if (!enabled)
      clearConnectionRequest();
    syncScanner();
  }
  onHardwareEnabledChanged: syncScanner()

  Component.onCompleted: syncScanner()
  Component.onDestruction: {
    if (scannerDevice)
      scannerDevice.scannerEnabled = false;
  }
}
