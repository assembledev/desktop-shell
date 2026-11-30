import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../common"
import "../common/HyprlandWindow.js" as HyprlandWindow
import "../network"
import "../tailscale"

Scope {
  id: root

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property string stateDir: Quickshell.env("CONTROL_CENTER_STATE_DIR")
  property string preferencesDir: Quickshell.env("DESKTOP_SHELL_PREFERENCES_DIR")
  property bool metricsVisible: false
  property bool ramDetailsVisible: false
  property bool vramVisible: false
  readonly property var topProcesses: ram.topProcesses
  readonly property var metrics: ({ ram: ram.data.ram, ramText: ram.data.ramText, ramDetails: ram.data.details,
    hasVram: vram.data.hasVram, vram: vram.data.vram, vramText: vram.data.vramText })
  property double previousClockTick: 0
  property var notificationStatus: ({ text: "", class: "normal", tooltip: "Control center" })
  property bool notificationUnread: false
  property bool dnd: false
  property bool recording: false
  property double recordingStartedAt: 0
  property string recordingElapsed: "00:00"
  property bool barOpen: true
  readonly property var clockState: clock
  readonly property var batteryState: batterySampler
  readonly property var keyboardState: keyboardSampler
  readonly property var network: networkState
  readonly property var connection: connectionState
  readonly property var tailscale: tailscaleState
  readonly property var windowsByWorkspace: HyprlandWindow.indexWindowsByWorkspace(
    Hyprland.toplevels.values, null, window => Number(window.workspace?.id || window.lastIpcObject?.workspace?.id || 0)
  )
  readonly property var microphoneLinks: Pipewire.linkGroups.values.filter(link => Boolean(link.source?.audio && !link.source.isStream && !link.source.isSink))
  signal powerRequested(string action)

  NetworkState {
    id: networkState
    backend: root.backend
    configPath: Quickshell.env("DESKTOP_SHELL_NETWORK_CONTROLS")
    tailscaleDetailsActive: tailscaleState.detailsActive
  }

  NetworkModel { id: connectionState }
  TailscaleModel {
    id: tailscaleState
    networkController: networkState
    enabled: Boolean(networkState.tailscaleControl)
  }

  IpcHandler {
    target: "desktopBar"
    function reveal(): void { root.barOpen = true; }
    function conceal(): void { root.barOpen = false; }
    function toggle(): void { root.barOpen = !root.barOpen; }
    function powerOpen(): void { root.powerRequested("open"); }
    function powerClose(): void { root.powerRequested("close"); }
    function powerToggle(): void { root.powerRequested("toggle"); }
  }

  Component.onCompleted: {
    updateNotificationStatus();
  }

  function updateNotificationStatus() {
    const nextDnd = dndFile.text().trim() === "1";
    const count = Number(countFile.text().trim() || "0");
    dnd = nextDnd;
    notificationUnread = count > 0;

    if (dnd && notificationUnread) {
      notificationStatus = {
        text: "",
        class: "dnd-unread",
        tooltip: "Control center"
      };
    } else if (dnd) {
      notificationStatus = {
        text: "",
        class: "dnd",
        tooltip: "Control center"
      };
    } else if (notificationUnread) {
      notificationStatus = {
        text: "",
        class: "unread",
        tooltip: "Control center"
      };
    } else {
      notificationStatus = {
        text: "",
        class: "normal",
        tooltip: "Control center"
      };
    }
  }

  function updateRecordingState() {
    const startedAt = Number(recordingStateFile.text().trim() || "0");
    recording = isFinite(startedAt) && startedAt > 0;
    recordingStartedAt = recording ? startedAt : 0;
    updateRecordingElapsed();
  }

  function padRecordingUnit(value) {
    return String(Math.max(0, value)).padStart(2, "0");
  }

  function updateRecordingElapsed() {
    if (!recording || recordingStartedAt <= 0) {
      recordingElapsed = "00:00";
      return;
    }

    const elapsed = Math.max(0, Math.floor(Date.now() / 1000 - recordingStartedAt));
    const hours = Math.floor(elapsed / 3600);
    const minutes = Math.floor((elapsed % 3600) / 60);
    const seconds = elapsed % 60;
    recordingElapsed = hours > 0 ? padRecordingUnit(hours) + ":" + padRecordingUnit(minutes) + ":" + padRecordingUnit(seconds) : padRecordingUnit(minutes) + ":" + padRecordingUnit(seconds);
  }

  function refreshTelemetry() {
    ram.refresh();
    vram.refresh();
  }

  SystemClock {
    id: clock
    // Qt timers pause during suspend; seconds precision bounds the stale time
    // after wake without a separate resume listener. Display remains HH:mm.
    precision: SystemClock.Seconds
  }

  BatteryState { id: batterySampler; statistics: batteryHistory.data }
  BatteryHistory { id: batteryHistory; sample: batterySampler.telemetry }

  KeyboardState { id: keyboardSampler }

  Timer {
    interval: 1000
    running: root.recording
    repeat: true
    triggeredOnStart: true
    onTriggered: root.updateRecordingElapsed()
  }

  RamState { id: ram; active: root.metricsVisible; detailsVisible: root.ramDetailsVisible }
  VramState { id: vram; backend: root.backend; active: root.metricsVisible && root.vramVisible }

  Connections {
    target: clock
    function onDateChanged() {
      const now = clock.date.getTime();
      // Reuse the existing second clock to refresh after suspend or a long
      // event-loop pause. No additional resume monitor or periodic wakeup.
      if (root.previousClockTick > 0 && now - root.previousClockTick > 2000)
        root.refreshTelemetry();
      root.previousClockTick = now;
    }
  }

  FileView {
    id: dndFile
    path: preferencesDir + "/dnd"
    preload: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.updateNotificationStatus()
    onLoadFailed: function () {
      setText("0");
    }
  }

  FileView {
    id: recordingStateFile
    path: Quickshell.env("DESKTOP_SHELL_RECORDING_STATE")
    preload: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.updateRecordingState()
    onLoadFailed: function () {
      root.recording = false;
    }
  }

  FileView {
    id: countFile
    path: stateDir + "/count"
    preload: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.updateNotificationStatus()
    onLoadFailed: function () {
      setText("0");
    }
  }

  PwObjectTracker {
    objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource].concat(root.microphoneLinks.map(link => link.target))
  }

  PwObjectTracker {
    objects: root.microphoneLinks
  }

}
