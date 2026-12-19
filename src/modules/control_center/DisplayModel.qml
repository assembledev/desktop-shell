import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Backend.js" as Backend
import "DisplayGeometry.js" as Geometry

Scope {
  id: root

  required property string backend
  required property bool active
  signal outputsChanged()

  Component.onCompleted: run("restore")
  onActiveChanged: if (active) refreshDisplays()

  property bool displaysReady: false
  property var displays: []
  property bool displayProfileAvailable: false
  property string displayPrimary: ""
  property string displayInitialPrimary: ""
  property string displaySelected: ""
  property var displayDraft: ({})
  property string displayOperation: ""
  property string displayError: ""
  property string displayPendingToken: ""
  property int displayConfirmSeconds: 0
  property bool displayRefreshPending: false
  readonly property bool displayEditorLocked: displayPendingToken.length > 0 || displayOperation.length > 0
  readonly property bool displayHasChanges: displayPrimary !== displayInitialPrimary || displays.some(output => {
    const change = displayDraft[output.name];
    return change && Object.keys(change).some(field => change[field] !== output[field]);
  })
  readonly property string displayCurrentPreset: {
    const enabled = displays.filter(output => output.enabled);
    if (!enabled.length)
      return "";
    if (enabled.some(output => output.mirror))
      return "duplicate";
    if (enabled.every(output => output.internal))
      return "internal";
    return enabled.every(output => !output.internal) ? "external" : "extend";
  }

  function displayOutput(name) {
    return displays.find(output => output.name === name) || null;
  }

  function selectedDisplayOutput() {
    return displayOutput(displaySelected);
  }

  function displayName(output) {
    return output?.description || output?.name || "Display";
  }

  function displayModeLabel(mode) {
    return String(mode || "preferred").replace("@", " @ ") + (String(mode || "").includes("@") ? " Hz" : "");
  }

  function displayDraftValue(name, field, fallback) {
    return displayDraft[name]?.[field] ?? fallback;
  }

  function setDisplayDraftValue(name, field, value) {
    const next = Object.assign({}, displayDraft);
    next[name] = Object.assign({}, next[name], { [field]: value });
    displayDraft = next;
  }

  function moveDisplayDraft(name, x, y) {
    const next = Object.assign({}, displayDraft);
    next[name] = Object.assign({}, next[name], { position: Math.round(x) + "x" + Math.round(y) });

    // Keep the top-left corner of the whole arrangement at the origin.
    const enabled = displays.filter(output => output.enabled);
    const bounds = Geometry.bounds(enabled, next);
    if (bounds.minX || bounds.minY) {
      for (const output of enabled) {
        const change = next[output.name];
        const at = Geometry.position(change?.position ?? output.position);
        next[output.name] = Object.assign({}, change, {
          position: (at.x - bounds.minX) + "x" + (at.y - bounds.minY)
        });
      }
    }
    displayDraft = next;
  }

  function setPending(pending) {
    displayPendingToken = pending?.token || "";
    displayConfirmSeconds = Math.max(0, pending?.expiresIn || 0);
    if (displayPendingToken && (displayConfirmSeconds > 0 || !displayError))
      displayConfirmTimer.restart();
    else
      displayConfirmTimer.stop();
  }

  function adoptDisplaySnapshot(snapshot) {
    displays = snapshot.outputs;
    displayProfileAvailable = snapshot.profileAvailable;
    if (!displayOutput(displayPrimary)?.enabled) {
      const focused = displays.find(output => output.enabled && output.focused);
      const enabled = displays.find(output => output.enabled);
      displayPrimary = (focused || enabled || displays[0])?.name || "";
    }
    if (!displayOutput(displaySelected)?.enabled)
      displaySelected = displayPrimary;
    displayInitialPrimary = displayPrimary;
    displayDraft = {};
    displaysReady = true;
    setPending(snapshot.pending);
  }

  function refreshDisplays() {
    // Every write triggers its own readback. Ignore older snapshots in flight.
    if (displayOperation)
      return;
    if (status.running) {
      displayRefreshPending = true;
      return;
    }
    displayRefreshPending = false;
    status.running = true;
  }

  function run(action, arg) {
    if (displayOperation)
      return;
    displayError = "";
    displayOperation = action;
    const command = [backend, "display", action];
    if (arg !== undefined)
      command.push(arg);
    operation.exec(command);
  }

  function applyDisplayPreset(preset) {
    if (!displayEditorLocked)
      run("apply", JSON.stringify({ preset, primary: displayPrimary, changes: preset === "custom" ? displayDraft : {} }));
  }

  function keepDisplayLayout() {
    if (displayPendingToken)
      run("keep", displayPendingToken);
  }

  function revertDisplayLayout() {
    if (displayPendingToken)
      run("rollback", displayPendingToken);
  }

  function resetDisplayProfiles() {
    if (!displayEditorLocked)
      run("reset");
  }

  Connections {
    target: Hyprland

    function onRawEvent(event) {
      const name = String(event?.name || "");
      if (name === "monitoradded" || name === "monitoraddedv2" || name === "monitorremoved" || name === "monitorremovedv2")
        displayHotplugTimer.restart();
      else if (name === "configreloaded" && root.active && !root.displayHasChanges)
        root.refreshDisplays();
    }
  }

  Timer {
    id: displayHotplugTimer
    interval: 280
    onTriggered: {
      root.outputsChanged();
      if (root.displayEditorLocked)
        root.refreshDisplays();
      else
        root.run("restore");
    }
  }

  Timer {
    id: displayConfirmTimer
    interval: 1000
    repeat: true
    onTriggered: {
      root.displayConfirmSeconds = Math.max(0, root.displayConfirmSeconds - 1);
      if (root.displayConfirmSeconds === 0) {
        stop();
        root.revertDisplayLayout();
      }
    }
  }

  Process {
    id: status
    command: ["timeout", "--kill-after=1s", "4s", root.backend, "display", "status-json"]
    stdout: StdioCollector { id: snapshotOutput }
    stderr: StdioCollector { id: snapshotError }
    onExited: function (exitCode) {
      if (root.displayOperation)
        return;
      if (root.displayRefreshPending) {
        Qt.callLater(root.refreshDisplays);
        return;
      }
      const snapshot = exitCode === 0 ? Backend.parseJson(snapshotOutput.text, null) : null;
      if (Array.isArray(snapshot?.outputs))
        root.adoptDisplaySnapshot(snapshot);
      else if (root.active)
        root.displayError = snapshotError.text.trim().replace(/^desktop-shell:\s*/, "") || "Could not read display state";
    }
  }

  Process {
    id: operation
    stdout: StdioCollector { id: operationOutput }
    stderr: StdioCollector { id: operationError }
    onExited: function (exitCode) {
      const action = root.displayOperation;
      if (exitCode !== 0) {
        if (action !== "restore" || root.active)
          root.displayError = operationError.text.trim().replace(/^desktop-shell:\s*/, "") || "Could not " + action + " display layout";
      } else if (action === "apply") {
        root.setPending(Backend.parseJson(operationOutput.text, null));
      } else if (action === "keep" || action === "rollback") {
        root.setPending(null);
      }
      root.displayOperation = "";
      root.refreshDisplays();
    }
  }
}
