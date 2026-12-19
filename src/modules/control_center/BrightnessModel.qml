import QtQuick
import Quickshell
import Quickshell.Io
import "Backend.js" as Backend

Scope {
  id: root

  required property string backend
  signal levelChanged(real level)

  Component.onCompleted: refreshBrightnessCapabilities()

  property real brightness: 0
  property string brightnessBackend: "backlight"
  property string brightnessValuePath: ""
  property bool brightnessSupported: false
  property bool brightnessWritable: false
  property int pendingBrightnessPercent: 0
  property bool brightnessReady: false
  property string brightnessActionError: ""
  property string brightnessReadError: ""
  readonly property string brightnessError: brightnessActionError || brightnessReadError
  property bool brightnessPending: false
  readonly property bool brightnessBusy: brightnessPending || brightnessProc.running
  function refreshBrightnessCapabilities() {
    if (brightnessBackendProc.running) {
      brightnessBackendProc.refreshPending = true;
      return;
    }
    brightnessBackendProc.output = "";
    brightnessBackendProc.requested = true;
    brightnessBackendProc.running = true;
  }

  function finishBrightnessCapabilities(capabilities) {
    if (brightnessBackendProc.refreshPending) {
      brightnessBackendProc.refreshPending = false;
      Qt.callLater(root.refreshBrightnessCapabilities);
      return;
    }
    const backend = String(capabilities?.backend || "");
    const supported = Boolean(capabilities?.supported) && (backend === "backlight" || backend === "ddc");
    if (!supported || backend !== brightnessBackend)
      brightnessActionError = "";
    brightnessSupported = supported;
    brightnessWritable = supported && Boolean(capabilities.writable);
    brightnessBackend = supported ? backend : "";
    brightnessValuePath = supported && backend === "ddc" ? String(capabilities.valuePath || "") : "";
    brightnessReady = false;
    if (!supported) {
      brightness = 0;
      brightnessPending = false;
      brightnessSetTimer.stop();
      brightnessReadError = capabilities === null ? "Could not detect brightness controls" : "";
    }
    if (brightnessBackend !== "backlight") {
      brightnessWatchRestartTimer.stop();
      brightnessWatchProc.running = false;
    }
    if (supported) {
      if (backend === "backlight" && Number.isFinite(capabilities.percent) && !brightnessBusy) {
        brightnessReadError = "";
        updateBrightness(capabilities.percent);
      } else {
        refreshBrightness();
      }
      if (backend === "backlight" && !brightnessWatchProc.running)
        brightnessWatchProc.running = true;
    }
  }

  function refreshBrightness() {
    if (brightnessProc.running) {
      brightnessProc.refreshPending = true;
      return;
    }
    brightnessProc.output = "";
    brightnessProc.requested = true;
    brightnessProc.running = true;
  }

  function updateBrightness(value, readback = false) {
    if (!brightnessSupported)
      return;
    if (!readback && brightnessBackend === "ddc" && brightnessBusy)
      return;
    const raw = String(value).trim();
    if (raw.length === 0 || !isFinite(Number(raw)))
      return;
    const nextValue = Math.max(0, Math.min(1, Number(raw) / 100));
    if (brightnessReady && Math.abs(nextValue - brightness) > 0.005)
      levelChanged(nextValue);
    brightness = nextValue;
    brightnessReady = true;
  }

  function setBrightness(value) {
    if (!brightnessSupported || !brightnessWritable)
      return;
    pendingBrightnessPercent = Math.round(Math.max(0, Math.min(1, value)) * 100);
    brightnessActionError = "";
    brightnessPending = true;
    brightnessSetTimer.restart();
  }

  Process {
    id: brightnessProc
    property string output: ""
    property bool requested: false
    property bool refreshPending: false
    command: [backend, "brightness", "get"]
    stdout: StdioCollector {
      onStreamFinished: brightnessProc.output = text
    }
    onRunningChanged: {
      // FailedToStart has no exited signal.
      if (!running && requested) {
        requested = false;
        refreshPending = false;
        if (root.brightnessSupported)
          root.brightnessReadError = "Could not start brightness command";
        if (!setBrightnessProc.running && !brightnessSetTimer.running)
          root.brightnessPending = false;
      }
    }
    onExited: function (exitCode, exitStatus) {
      requested = false;
      const raw = output.trim();
      const finished = !refreshPending && !setBrightnessProc.running && !brightnessSetTimer.running;
      if (root.brightnessSupported) {
        if (exitCode !== 0 || exitStatus !== 0 || raw.length === 0 || !isFinite(Number(raw))) {
          root.brightnessReadError = "Could not read brightness";
        } else {
          root.brightnessReadError = "";
          if (finished)
            root.updateBrightness(raw, true);
        }
      }
      if (finished)
        root.brightnessPending = false;
      if (refreshPending) {
        refreshPending = false;
        Qt.callLater(root.refreshBrightness);
      }
    }
  }

  FileView {
    id: brightnessValueFile
    path: root.brightnessBackend === "ddc" && root.brightnessReady ? root.brightnessValuePath : ""
    preload: path.length > 0
    watchChanges: path.length > 0
    onFileChanged: reload()
    onLoaded: {
      if (root.brightnessSupported && root.brightnessBackend === "ddc")
        root.updateBrightness(text());
    }
  }

  Process {
    id: brightnessBackendProc
    property string output: ""
    property bool requested: false
    property bool refreshPending: false
    command: [backend, "brightness", "capabilities-json"]
    stdout: StdioCollector {
      onStreamFinished: brightnessBackendProc.output = text
    }
    onRunningChanged: {
      if (!running && requested) {
        requested = false;
        root.finishBrightnessCapabilities(null);
      }
    }
    onExited: function (exitCode, exitStatus) {
      requested = false;
      root.finishBrightnessCapabilities(exitCode === 0 && exitStatus === 0 ? Backend.parseJson(output, null) : null);
    }
  }

  Process {
    id: brightnessWatchProc
    command: [backend, "brightness", "watch"]
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function (data) {
        if (root.brightnessBackend === "backlight")
          root.updateBrightness(data);
      }
    }
    onExited: function (exitCode) {
      if (root.brightnessSupported && root.brightnessBackend === "backlight" && exitCode !== 3)
        brightnessWatchRestartTimer.restart();
    }
  }

  Timer {
    id: brightnessWatchRestartTimer
    interval: 1000
    onTriggered: {
      if (root.brightnessSupported && root.brightnessBackend === "backlight")
        brightnessWatchProc.running = true;
    }
  }

  Process {
    id: setBrightnessProc
    property int requestedPercent: -1
    onRunningChanged: {
      if (!running && requestedPercent >= 0) {
        requestedPercent = -1;
        brightnessSetTimer.stop();
        root.brightnessActionError = "Could not start brightness command";
        root.brightnessPending = false;
        root.refreshBrightness();
      }
    }
    onExited: function (exitCode, exitStatus) {
      const requested = requestedPercent;
      requestedPercent = -1;
      if (!root.brightnessSupported) {
        root.brightnessPending = false;
        return;
      }
      if (exitCode !== 0 || exitStatus !== 0)
        root.brightnessActionError = "Could not change brightness";
      if (root.pendingBrightnessPercent !== requested) {
        if (!brightnessSetTimer.running)
          brightnessSetTimer.restart();
      } else {
        brightnessSetTimer.stop();
        root.refreshBrightness();
      }
    }
  }

  Timer {
    id: brightnessSetTimer
    interval: root.brightnessBackend === "ddc" ? 250 : 0
    onTriggered: {
      if (setBrightnessProc.running)
        return;
      if (!root.brightnessSupported || !root.brightnessWritable) {
        root.brightnessPending = false;
        return;
      }
      setBrightnessProc.requestedPercent = root.pendingBrightnessPercent;
      root.brightnessActionError = "";
      setBrightnessProc.exec([backend, "brightness", "set", String(root.pendingBrightnessPercent)]);
    }
  }
}
