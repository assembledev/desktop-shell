import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "Backend.js" as Backend

Scope {
  id: root

  required property string backend
  required property bool active
  signal outputsChanged()

  Component.onCompleted: displayRestoreProc.running = true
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
  readonly property bool displayHasChanges: displayPrimary !== displayInitialPrimary || displays.some(function (output) {
    const draft = displayDraft[output.name] || {};
    return String(draft.mode) !== String(output.mode) || Number(draft.scale) !== Number(output.scale) || String(draft.position) !== String(output.position || "0x0");
  })

  function displayOutput(name) {
    return displays.find(function (output) {
      return String(output?.name || "") === String(name || "");
    }) || null;
  }

  function selectedDisplayOutput() {
    return displayOutput(displaySelected);
  }

  function displayName(output) {
    const description = String(output?.description || "").trim();
    return description.length > 0 ? description : String(output?.name || "Display");
  }

  function displayModeLabel(mode) {
    return String(mode || "preferred").replace("@", " @ ") + (String(mode || "").includes("@") ? " Hz" : "");
  }

  function displayDraftValue(name, field, fallback) {
    const outputDraft = displayDraft[String(name || "")] || {};
    return outputDraft[field] === undefined ? fallback : outputDraft[field];
  }

  function setDisplayDraftValue(name, field, value) {
    const next = Object.assign({}, displayDraft);
    const outputDraft = Object.assign({}, next[String(name)] || {});
    outputDraft[field] = value;
    next[String(name)] = outputDraft;
    displayDraft = next;
  }

  function parseDisplayPosition(position) {
    const match = /^(-?\d+)x(-?\d+)$/.exec(String(position || ""));
    return match ? {
      x: Number(match[1]),
      y: Number(match[2])
    } : {
      x: 0,
      y: 0
    };
  }

  function moveDisplayDraft(name, x, y) {
    const next = Object.assign({}, displayDraft);
    const moved = Object.assign({}, next[String(name)] || {});
    moved.position = Math.round(x) + "x" + Math.round(y);
    next[String(name)] = moved;

    let minX = Number.POSITIVE_INFINITY;
    let minY = Number.POSITIVE_INFINITY;
    for (let i = 0; i < displays.length; i++) {
      const output = displays[i];
      if (!output.enabled)
        continue;
      const draft = next[String(output.name)] || {};
      const position = parseDisplayPosition(draft.position === undefined ? output.position : draft.position);
      minX = Math.min(minX, position.x);
      minY = Math.min(minY, position.y);
    }
    if (!Number.isFinite(minX) || !Number.isFinite(minY))
      return;

    for (let i = 0; i < displays.length; i++) {
      const output = displays[i];
      if (!output.enabled)
        continue;
      const key = String(output.name);
      const draft = Object.assign({}, next[key] || {});
      const position = parseDisplayPosition(draft.position === undefined ? output.position : draft.position);
      draft.position = Math.round(position.x - minX) + "x" + Math.round(position.y - minY);
      next[key] = draft;
    }
    displayDraft = next;
  }

  function rebuildDisplayDraft() {
    const next = {};
    for (let i = 0; i < displays.length; i++) {
      const output = displays[i];
      next[String(output.name)] = {
        mode: String(output.mode),
        scale: Number(output.scale),
        position: String(output.position || "0x0")
      };
    }
    displayDraft = next;
  }

  function displayCurrentPreset() {
    const active = displays.filter(function (output) {
      return Boolean(output.enabled);
    });
    if (active.length === 0)
      return "";
    if (active.some(function (output) {
      return String(output.mirror || "").length > 0;
    }))
      return "duplicate";
    if (active.every(function (output) {
      return Boolean(output.internal);
    }))
      return "internal";
    if (active.every(function (output) {
      return !output.internal;
    }))
      return "external";
    return "extend";
  }

  function adoptDisplaySnapshot(snapshot) {
    if (!snapshot || !Array.isArray(snapshot.outputs))
      return;

    displays = snapshot.outputs;
    displayProfileAvailable = Boolean(snapshot.profileAvailable);
    const selected = displayOutput(displayPrimary);
    if (!selected || !selected.enabled) {
      const focused = displays.find(function (output) {
        return Boolean(output.focused && output.enabled);
      });
      const active = displays.find(function (output) {
        return Boolean(output.enabled);
      });
      displayPrimary = String((focused || active || displays[0])?.name || "");
    }
    const selectedOutput = displayOutput(displaySelected);
    if (!selectedOutput || !selectedOutput.enabled)
      displaySelected = displayPrimary;
    displayInitialPrimary = displayPrimary;
    rebuildDisplayDraft();
    displaysReady = true;

    if (snapshot.pending && snapshot.pending.token) {
      displayPendingToken = String(snapshot.pending.token);
      displayConfirmSeconds = Math.max(0, Number(snapshot.pending.expiresIn || 0));
      if (displayConfirmSeconds > 0)
        displayConfirmTimer.restart();
    } else if (displayPendingToken.length > 0) {
      displayPendingToken = "";
      displayConfirmSeconds = 0;
      displayConfirmTimer.stop();
    }
  }

  function refreshDisplays() {
    if (displayStatusProc.running) {
      displayRefreshPending = true;
      return;
    }
    displayRefreshPending = false;
    displayStatusProc.output = "";
    displayStatusProc.errorOutput = "";
    displayStatusProc.running = true;
  }

  function finishDisplayRefresh() {
    if (displayRefreshPending) {
      displayRefreshPending = false;
      Qt.callLater(root.refreshDisplays);
    }
  }

  function displayRequest(preset) {
    return {
      preset: preset,
      primary: displayPrimary,
      changes: displayDraft
    };
  }

  function applyDisplayPreset(preset) {
    if (displayOperation.length > 0 || displayPendingToken.length > 0)
      return;
    displayError = "";
    displayOperation = "apply";
    displayApplyProc.output = "";
    displayApplyProc.errorOutput = "";
    displayApplyProc.exec([backend, "display", "apply", JSON.stringify(displayRequest(preset))]);
  }

  function cleanDisplayError(text, fallback) {
    const cleaned = String(text || "").replace(/^jq: error \(at [^)]*\):\s*/m, "").replace(/^desktop-shell:\s*/m, "").trim();
    return cleaned.length > 0 ? cleaned : fallback;
  }

  function keepDisplayLayout() {
    if (displayPendingToken.length === 0 || displayOperation.length > 0)
      return;
    displayOperation = "keep";
    displayDecisionProc.output = "";
    displayDecisionProc.errorOutput = "";
    displayDecisionProc.exec([backend, "display", "keep", displayPendingToken]);
  }

  function revertDisplayLayout() {
    if (displayPendingToken.length === 0 || displayOperation.length > 0)
      return;
    displayOperation = "rollback";
    displayDecisionProc.output = "";
    displayDecisionProc.errorOutput = "";
    displayDecisionProc.exec([backend, "display", "rollback", displayPendingToken]);
  }

  function resetDisplayProfiles() {
    if (displayOperation.length > 0 || displayPendingToken.length > 0)
      return;
    displayError = "";
    displayOperation = "reset";
    displayResetProc.output = "";
    displayResetProc.errorOutput = "";
    displayResetProc.running = true;
  }

  Connections {
    target: Hyprland

    function onRawEvent(event) {
      const name = String(event?.name || "");
      if (name === "monitoradded" || name === "monitoraddedv2" || name === "monitorremoved" || name === "monitorremovedv2")
        displayHotplugTimer.restart();
    }
  }

  Timer {
    id: displayHotplugTimer
    interval: 280
    repeat: false
    onTriggered: {
      root.outputsChanged();
      if (root.displayPendingToken.length > 0 || root.displayOperation.length > 0)
        root.refreshDisplays();
      else
        displayRestoreProc.running = true;
    }
  }

  Timer {
    id: displayRefreshTimer
    interval: 420
    repeat: false
    onTriggered: root.refreshDisplays()
  }

  Timer {
    id: displayConfirmTimer
    interval: 1000
    repeat: true
    onTriggered: {
      root.displayConfirmSeconds = Math.max(0, root.displayConfirmSeconds - 1);
      if (root.displayConfirmSeconds === 0) {
        displayConfirmTimer.stop();
        root.revertDisplayLayout();
      }
    }
  }

  Process {
    id: displayStatusProc
    property string output: ""
    property string errorOutput: ""
    command: Backend.command(backend, ["display", "status-json"])
    stdout: StdioCollector {
      onStreamFinished: displayStatusProc.output = text
    }
    stderr: StdioCollector {
      onStreamFinished: displayStatusProc.errorOutput = text
    }
    onExited: function (exitCode) {
      if (exitCode === 0) {
        const snapshot = Backend.parseJson(output, null);
        if (snapshot)
          root.adoptDisplaySnapshot(snapshot);
      } else if (root.active) {
        root.displayError = root.cleanDisplayError(errorOutput, "Could not read display state");
      }
      root.finishDisplayRefresh();
    }
  }

  Process {
    id: displayApplyProc
    property string output: ""
    property string errorOutput: ""
    stdout: StdioCollector {
      onStreamFinished: displayApplyProc.output = text
    }
    stderr: StdioCollector {
      onStreamFinished: displayApplyProc.errorOutput = text
    }
    onExited: function (exitCode) {
      if (exitCode === 0) {
        const pending = Backend.parseJson(output, null);
        if (pending && pending.token) {
          root.displayPendingToken = String(pending.token);
          root.displayConfirmSeconds = Math.max(0, Number(pending.expiresIn || 0));
          displayConfirmTimer.restart();
        }
      } else {
        root.displayError = root.cleanDisplayError(errorOutput, "Could not apply display layout");
      }
      root.displayOperation = "";
      displayRefreshTimer.restart();
    }
  }

  Process {
    id: displayDecisionProc
    property string output: ""
    property string errorOutput: ""
    stdout: StdioCollector {
      onStreamFinished: displayDecisionProc.output = text
    }
    stderr: StdioCollector {
      onStreamFinished: displayDecisionProc.errorOutput = text
    }
    onExited: function (exitCode) {
      if (exitCode !== 0)
        root.displayError = root.cleanDisplayError(errorOutput, "Could not confirm display layout");
      root.displayPendingToken = "";
      root.displayConfirmSeconds = 0;
      displayConfirmTimer.stop();
      root.displayOperation = "";
      displayRefreshTimer.restart();
    }
  }

  Process {
    id: displayRestoreProc
    property string errorOutput: ""
    command: [backend, "display", "restore"]
    stderr: StdioCollector {
      onStreamFinished: displayRestoreProc.errorOutput = text
    }
    onExited: function (exitCode) {
      if (exitCode !== 0 && root.active)
        root.displayError = root.cleanDisplayError(errorOutput, "Could not restore display profile");
      displayRefreshTimer.restart();
    }
  }

  Process {
    id: displayResetProc
    property string output: ""
    property string errorOutput: ""
    command: [backend, "display", "reset"]
    stdout: StdioCollector {
      onStreamFinished: displayResetProc.output = text
    }
    stderr: StdioCollector {
      onStreamFinished: displayResetProc.errorOutput = text
    }
    onExited: function (exitCode) {
      if (exitCode !== 0)
        root.displayError = root.cleanDisplayError(errorOutput, "Could not restore the startup layout");
      root.displayOperation = "";
      displayRefreshTimer.restart();
    }
  }
}
