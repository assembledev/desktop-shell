import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "NetworkStatus.js" as Status

Scope {
  id: root

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property bool detailsActive: false
  property var data: ({ available: false, connected: false, interface: "", type: "" })
  property var previousCounters: null
  property var receiveRate: null
  property var transmitRate: null
  property var ping: ({ target: "1.1.1.1", state: "idle", milliseconds: null })
  property var publicIp: ({ state: "idle", address: "" })
  property int epoch: 0
  property int snapshotRevision: 0
  readonly property string countersPath: (Quickshell.env("DESKTOP_SHELL_PROC_ROOT") || "/proc") + "/net/dev"
  readonly property bool connected: Boolean(data.connected)
  readonly property var device: Networking.devices.values.find(candidate => candidate.name === root.data.interface) || null
  readonly property var activeNetwork: device && device.type === DeviceType.Wifi
    ? device.networks.values.find(candidate => candidate.connected) || null : null
  readonly property string ssid: String(activeNetwork?.name || data.connection || "")
  readonly property var signalStrength: activeNetwork ? Math.round(activeNetwork.signalStrength * 100) : null
  readonly property string security: {
    if (!activeNetwork)
      return "";
    const value = activeNetwork.security;
    if (value === WifiSecurityType.Sae || value === WifiSecurityType.Wpa3SuiteB192)
      return "WPA3";
    if (value === WifiSecurityType.Wpa2Psk || value === WifiSecurityType.Wpa2Eap)
      return "WPA2";
    if (value === WifiSecurityType.Open)
      return "Open";
    if (value === WifiSecurityType.Owe)
      return "Enhanced open";
    return value === WifiSecurityType.Unknown ? "" : "Secured";
  }
  readonly property string icon: !connected ? "network-off" : data.type === "ethernet" ? "ethernet" : Status.signalLevel(signalStrength)
  readonly property string tooltip: !data.available ? "Network service unavailable" : !connected ? "Disconnected"
    : data.type === "ethernet" ? "Ethernet · " + data.interface : (ssid || "Wi-Fi") + (signalStrength === null ? "" : " · " + signalStrength + "%")
  readonly property string nativeState: JSON.stringify(Networking.devices.values
    .filter(candidate => candidate.type === DeviceType.Wifi || candidate.type === DeviceType.Wired)
    .map(candidate => [candidate.name, candidate.connected, candidate.state]))

  function scheduleRefresh() {
    snapshotRevision++;
    snapshotTimer.restart();
  }

  function refresh() {
    if (sample.running)
      return;
    sample.revision = snapshotRevision;
    sample.exec(["timeout", "--kill-after=1s", "5s", backend, "internal", "network", "snapshot", detailsActive ? "details" : "link"]);
  }

  function resetCounters() {
    previousCounters = null;
    receiveRate = null;
    transmitRate = null;
  }

  function updateCounters() {
    if (!detailsActive || !connected)
      return;
    const counters = Status.interfaceCounters(countersFile.text(), data.interface);
    const traffic = Status.traffic(previousCounters, counters, Date.now());
    previousCounters = traffic.baseline;
    receiveRate = traffic.receive;
    transmitRate = traffic.transmit;
  }

  function refreshPing() {
    probe.refreshPending = detailsActive && connected && probe.running && probe.requestEpoch !== epoch;
    if (!detailsActive || !connected || probe.running)
      return;
    probe.requestEpoch = epoch;
    probe.exec(["timeout", "--kill-after=1s", "3s", backend, "internal", "network", "ping"]);
  }

  function refreshPublicIP() {
    publicProbe.refreshPending = detailsActive && connected && publicProbe.running && publicProbe.requestEpoch !== epoch;
    if (!detailsActive || !connected || publicProbe.running)
      return;
    publicProbe.requestEpoch = epoch;
    publicProbe.exec(["timeout", "--kill-after=1s", "10s", backend, "internal", "network", "public-ip"]);
  }

  function snapshot() {
    return Object.assign({}, data, { ssid: ssid, signal: signalStrength, security: security,
      detailsActive: detailsActive, rxBytes: previousCounters?.rx ?? null, txBytes: previousCounters?.tx ?? null,
      receiveBytesPerSecond: receiveRate, transmitBytesPerSecond: transmitRate, ping: ping, publicIp: publicIp });
  }

  onNativeStateChanged: scheduleRefresh()
  onActiveNetworkChanged: if (detailsActive) scheduleRefresh()
  Component.onCompleted: scheduleRefresh()
  onDetailsActiveChanged: {
    epoch++;
    resetCounters();
    probeReset();
    ipConfigMonitor.running = detailsActive;
    if (detailsActive) {
      // Only debounce bursts of route changes. A user just asked for details.
      snapshotTimer.stop();
      snapshotRevision++;
      refresh();
    } else if (sample.running) {
      scheduleRefresh();
    }
    if (!detailsActive && data.detailed)
      data = Object.assign({}, data, { detailed: false });
    refreshPing();
    refreshPublicIP();
  }

  Timer {
    id: snapshotTimer
    interval: 100
    onTriggered: root.refresh()
  }
  Timer {
    id: routeRestartTimer
    interval: 5000
    onTriggered: routeMonitor.running = true
  }
  Process {
    id: routeMonitor
    running: true
    command: ["stdbuf", "-oL", "ip", "-o", "monitor", "route", "address"]
    onStarted: root.scheduleRefresh()
    onExited: routeRestartTimer.restart()
    stdout: SplitParser {
      onRead: data => {
        const line = String(data).trim();
        // Main-table default routes can change the uplink even when both
        // devices remain connected. Address changes matter to the details.
        if (/^(?:Deleted )?default\s/.test(line)
            || (root.detailsActive && /^(?:Deleted )?\d+: \S+\s+inet6?\s/.test(line)))
          root.scheduleRefresh();
      }
    }
  }
  Process {
    id: ipConfigMonitor
    command: ["stdbuf", "-oL", "gdbus", "monitor", "--system", "--dest", "org.freedesktop.NetworkManager"]
    stdout: SplitParser {
      onRead: data => {
        // DHCP and DNS updates may leave the interface and routes unchanged.
        if (root.detailsActive && /^\/org\/freedesktop\/NetworkManager\/IP[46]Config\/[^:]+: org\.freedesktop\.DBus\.Properties\.PropertiesChanged\s/.test(String(data)))
          root.scheduleRefresh();
      }
    }
  }
  FileView {
    id: countersFile
    path: root.detailsActive && root.connected ? root.countersPath : ""
    preload: true
    blockLoading: false
    blockAllReads: false
    onLoaded: root.updateCounters()
    onLoadFailed: root.resetCounters()
  }
  Timer {
    interval: 2000
    running: root.detailsActive && root.connected
    repeat: true
    onTriggered: countersFile.reload()
  }
  Timer {
    interval: 2000
    running: root.detailsActive && root.connected
    repeat: true
    onTriggered: root.refreshPing()
  }
  Timer {
    interval: 30000
    running: root.detailsActive && root.connected
    repeat: true
    onTriggered: root.refreshPublicIP()
  }
  Process {
    id: sample
    property int revision: 0
    stdout: StdioCollector { id: sampleOutput }
    onExited: function(exitCode) {
      if (revision !== root.snapshotRevision) {
        if (!snapshotTimer.running)
          Qt.callLater(root.refresh);
        return;
      }
      let next;
      try {
        next = exitCode === 0 ? JSON.parse(sampleOutput.text) : null;
      } catch (error) { next = null; }
      if (!next || typeof next.connected !== "boolean")
        next = { available: false, connected: false, interface: "", type: "" };
      const changed = next.interface !== root.data.interface || next.connected !== root.connected;
      if (changed) {
        root.epoch++;
        root.resetCounters();
        root.probeReset();
      }
      root.data = next;
      if (changed) {
        if (root.detailsActive && root.connected)
          countersFile.reload();
        root.refreshPing();
        root.refreshPublicIP();
      }
    }
  }
  function probeReset() {
    probe.running = false;
    publicProbe.running = false;
    publicIp = { state: detailsActive ? "pending" : "idle", address: "" };
    ping = { target: "1.1.1.1", state: detailsActive ? "pending" : "idle", milliseconds: null };
  }
  Process {
    id: probe
    property bool refreshPending: false
    onRunningChanged: {
      if (!running && refreshPending)
        root.refreshPing();
    }
    property int requestEpoch: 0
    stdout: StdioCollector { id: probeOutput }
    onExited: function(exitCode) {
      if (requestEpoch !== root.epoch || !root.detailsActive || !root.connected)
        return;
      try {
        root.ping = exitCode === 0 ? JSON.parse(probeOutput.text) : { target: "1.1.1.1", state: "unavailable", milliseconds: null };
      } catch (error) {
        root.ping = { target: "1.1.1.1", state: "unavailable", milliseconds: null };
      }
    }
  }
  Process {
    id: publicProbe
    property bool refreshPending: false
    onRunningChanged: {
      if (!running && refreshPending)
        root.refreshPublicIP();
    }
    property int requestEpoch: 0
    stdout: StdioCollector { id: publicOutput }
    onExited: function(exitCode) {
      if (requestEpoch !== root.epoch || !root.detailsActive || !root.connected)
        return;
      let result;
      try {
        result = exitCode === 0 ? JSON.parse(publicOutput.text) : null;
      } catch (error) { result = null; }
      if (result && result.state === "ready" && typeof result.address === "string" && result.address.length > 0)
        root.publicIp = result;
      else
        root.publicIp = { state: "unavailable", address: "", error: exitCode === 124 ? "timeout" : result?.error || "connection" };
    }
  }
}
