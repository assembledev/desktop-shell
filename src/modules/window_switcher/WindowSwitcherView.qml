import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import "../common"
import "../common/HyprlandWindow.js" as HyprlandWindow
import "../launcher/LauncherSearch.js" as LauncherSearch
import "SwitcherLayout.js" as SwitcherLayout
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { cancel(); }
  onSessionActiveChanged: { if (!sessionActive && taskHost) taskHost.releaseTask(root); }

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.cancel()
  }
  HyprlandAdapter { id: hyprland }
  HyprlandSnapshot {
    query: "clients"
    id: clientSnapshot
    onSucceeded: function(clients) { root.acceptClientSnapshot(clients); }
    onFailed: function(reason) { root.rejectClientSnapshot(reason); }
  }
  MotionTransition {
    id: surfaceTransition
    requested: root.open
  }

  FileView {
    path: surfaceTransition.presented ? root.workspaceLayoutsPath : ""
    preload: true
    blockLoading: false
    blockAllReads: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.savedLayouts = SwitcherLayout.savedLayouts(text())
    onLoadFailed: root.savedLayouts = ({})
  }

  readonly property var workspaceItems: ShellConfig.workspaceItems()
  readonly property var workspaces: workspaceItems.map(item => item.id)
  readonly property var workspaceRows: SwitcherLayout.workspaceRows(workspaceItems)
  readonly property int panelInset: 16
  readonly property int cardGap: 12
  readonly property int availableWidth: {
    const width = placement.screen?.width || 1440;
    return width - Math.min(64, width * 0.1);
  }
  readonly property int rowCapacity: Math.max(1, Math.floor((availableWidth - 2 * panelInset + cardGap) / (222 + cardGap)))
  readonly property var previewRows: SwitcherLayout.workspaceRows(workspaceItems, rowCapacity)
  readonly property int previewColumns: Math.max(1, ...previewRows.map(row => row.length))
  readonly property int overviewWidth: Math.min(availableWidth,
    2 * panelInset + previewColumns * 324 + (previewColumns - 1) * cardGap)
  readonly property var layoutsByWorkspace: {
    const layouts = Object.create(null);
    for (const workspace of Hyprland.workspaces.values) {
      const layout = workspace.lastIpcObject?.tiledLayout;
      if (layout)
        layouts[workspace.id] = layout;
    }
    return layouts;
  }
  readonly property string workspaceLayoutsPath: {
    const stateHome = Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state");
    const preferences = Quickshell.env("DESKTOP_SHELL_PREFERENCES_DIR") || (stateHome + "/desktop-shell/preferences");
    return preferences + "/workspace-layouts";
  }
  property var savedLayouts: ({})
  property bool open: false
  property bool sessionActive: false
  property string selectedAddress: ""
  property string originalAddress: ""
  property string draggingAddress: ""
  property int dropWorkspace: 0
  property string dropWindow: ""
  property var windows: []
  readonly property var monitors: (Hyprland.monitors.values || []).map(monitorData)
  property var activeWindow: ({})
  property var focusOrder: []
  property bool stateRefreshQueued: false
  readonly property var selectedWindow: windowByAddress(selectedAddress)
  readonly property int selectedWorkspace: Number(selectedWindow?.workspace?.id || 0)
  readonly property int draggingWorkspace: Number(windowByAddress(draggingAddress)?.workspace?.id || 0)

  readonly property var workspaceWindowIndex: HyprlandWindow.indexWindowsByWorkspace(windows, validWindow)
  readonly property var windowsByAddress: {
    const indexed = Object.create(null);
    for (const win of windows) {
      const address = addressOf(win);
      if (address && indexed[address] === undefined)
        indexed[address] = win;
    }
    return indexed;
  }
  readonly property var captureSourcesByAddress: {
    const indexed = Object.create(null);
    if (surfaceTransition.presented) {
      for (const toplevel of ToplevelManager.toplevels.values) {
        const address = HyprlandWindow.normalizedAddress(toplevel?.HyprlandToplevel?.address);
        if (address && indexed[address] === undefined)
          indexed[address] = toplevel;
      }
    }
    return indexed;
  }

  // A monitor snapshot also writes the active workspace. Requesting one on
  // Alt-Tab can overwrite a newer focus event when Alt is released quickly.
  Variants {
    model: Quickshell.screens
    Connections {
      required property ShellScreen modelData
      target: modelData
      function onGeometryChanged() {
        Hyprland.refreshMonitors();
        if (root.open)
          Qt.callLater(root.refreshState);
      }
    }
  }

  function addressOf(win) {
    return String(win?.address || "");
  }

  function validWindow(win) {
    const ws = Number(win?.workspace?.id || 0);
    return addressOf(win).length > 0 && workspaces.indexOf(ws) >= 0 && !win?.hidden;
  }

  function orderedWindows() {
    const positions = {};
    for (let index = 0; index < focusOrder.length; index++)
      positions[focusOrder[index]] = index;

    return (windows || []).filter(validWindow).slice().sort(function(a, b) {
      const ai = positions[addressOf(a)];
      const bi = positions[addressOf(b)];
      if (ai !== undefined || bi !== undefined) {
        if (ai === undefined)
          return 1;
        if (bi === undefined)
          return -1;
        if (ai !== bi)
          return ai - bi;
      }
      const ah = Number.isFinite(Number(a.focusHistoryID)) ? Number(a.focusHistoryID) : 999999;
      const bh = Number.isFinite(Number(b.focusHistoryID)) ? Number(b.focusHistoryID) : 999999;
      if (ah !== bh)
        return ah - bh;
      return addressOf(a).localeCompare(addressOf(b));
    });
  }

  function windowByAddress(address) {
    return windowsByAddress[String(address || "")] ?? null;
  }

  function windowTitle(win) {
    if (!win)
      return "Windows";
    const live = captureSourcesByAddress[addressOf(win)];
    return (live?.title ?? win.title) || win.class || "Window";
  }

  function windowsForWorkspace(workspace) {
    return workspaceWindowIndex[Number(workspace)] || [];
  }

  function layoutForWorkspace(workspace) {
    return layoutsByWorkspace[workspace] || savedLayouts[workspace] || "dwindle";
  }

  function focusWindows(workspace) {
    // Monocle windows share a rectangle; give them stable visual positions.
    return windowsForWorkspace(workspace).slice().sort((a, b) => a.address.localeCompare(b.address));
  }

  function activeMonitorData() {
    const current = (monitors || []).find(function(monitor) { return monitor?.focused; });
    if (current)
      return current;
    if ((monitors || []).length > 0)
      return monitors[0];
    return { x: 0, y: 0, width: 1920, height: 1080 };
  }

  function monitorForWindow(win) {
    const monitor = win?.monitor;
    for (const item of monitors || []) {
      if (item?.id === monitor || item?.name === monitor)
        return item;
    }
    return activeMonitorData();
  }

  function applicationForWindow(win) {
    return ApplicationIndex.forWindow(win);
  }

  function iconSource(win) {
    if (!win)
      return "";
    const icon = String(applicationForWindow(win)?.icon || "");
    if (icon.startsWith("/"))
      return "file://" + icon;
    if (icon.indexOf(":") >= 0)
      return icon;
    return (icon && Quickshell.iconPath(icon, true)) || Quickshell.iconPath("application-x-executable", true);
  }

  function workspaceGridPoint(workspace, direction) {
    // Keep horizontal traversal on the configured row, including when a
    // portrait output wraps it. Up and Down can also reach the wrapped rows.
    if ((direction === "up" || direction === "down") && previewRows.length > workspaceRows.length) {
      for (let y = 0; y < previewRows.length; y++) {
        const row = previewRows[y];
        const column = row.findIndex(item => item.id === workspace);
        if (column >= 0)
          return { x: column - (row.length - 1) / 2, y: y };
      }
    }
    return workspaceItems.find(item => item.id === workspace) || { x: 0, y: 0 };
  }

  function windowGridPoint(win, direction) {
    const workspace = Number(win?.workspace?.id || 1);
    const grid = workspaceGridPoint(workspace, direction);
    const layout = layoutForWorkspace(workspace);
    if (layout === "monocle") {
      const members = focusWindows(workspace);
      const index = members.findIndex(member => member.address === win.address);
      return {
        x: grid.x * 1.25 + (index + 0.5) / Math.max(1, members.length),
        y: grid.y * 1.35 + 0.5
      };
    }

    const monitor = monitorForWindow(win);
    const size = SwitcherLayout.monitorSize(monitor);
    const rect = SwitcherLayout.windowRect(win);
    const centerX = rect.centerX - Number(monitor?.x || 0);
    const centerY = rect.centerY - Number(monitor?.y || 0);
    const bounds = layout === "scrolling"
      ? SwitcherLayout.tapeBounds(windowsForWorkspace(workspace), monitor, size.width)
      : { left: 0, width: size.width };
    return {
      x: grid.x * 1.25 + Math.max(0, Math.min(1, (centerX - bounds.left) / bounds.width)),
      y: grid.y * 1.35 + Math.max(0, Math.min(1, centerY / size.height))
    };
  }

  function overviewDirectionalScore(origin, candidate, direction) {
    const dx = candidate.x - origin.x;
    const dy = candidate.y - origin.y;
    let primary = 0;
    let secondary = 0;

    if (direction === "left") {
      if (dx >= -0.001)
        return -1;
      primary = -dx;
      secondary = Math.abs(dy);
    } else if (direction === "right") {
      if (dx <= 0.001)
        return -1;
      primary = dx;
      secondary = Math.abs(dy);
    } else if (direction === "up") {
      if (dy >= -0.001)
        return -1;
      primary = -dy;
      secondary = Math.abs(dx);
    } else {
      if (dy <= 0.001)
        return -1;
      primary = dy;
      secondary = Math.abs(dx);
    }

    return primary + secondary * 0.42;
  }

  function overlapLength(aMin, aMax, bMin, bMax) {
    return Math.max(0, Math.min(aMax, bMax) - Math.max(aMin, bMin));
  }

  function localDirectionalRank(originWin, candidateWin, direction) {
    if (Number(originWin?.workspace?.id || 0) !== Number(candidateWin?.workspace?.id || 0))
      return null;

    const origin = SwitcherLayout.windowRect(originWin);
    const candidate = SwitcherLayout.windowRect(candidateWin);
    let forward = false;
    let gap = 0;
    let overlap = 0;

    if (direction === "left") {
      forward = candidate.centerX < origin.centerX - 0.001;
      gap = Math.max(0, origin.left - candidate.right);
      overlap = overlapLength(origin.top, origin.bottom, candidate.top, candidate.bottom);
    } else if (direction === "right") {
      forward = candidate.centerX > origin.centerX + 0.001;
      gap = Math.max(0, candidate.left - origin.right);
      overlap = overlapLength(origin.top, origin.bottom, candidate.top, candidate.bottom);
    } else if (direction === "up") {
      forward = candidate.centerY < origin.centerY - 0.001;
      gap = Math.max(0, origin.top - candidate.bottom);
      overlap = overlapLength(origin.left, origin.right, candidate.left, candidate.right);
    } else {
      forward = candidate.centerY > origin.centerY + 0.001;
      gap = Math.max(0, candidate.top - origin.bottom);
      overlap = overlapLength(origin.left, origin.right, candidate.left, candidate.right);
    }

    if (!forward || overlap <= 1)
      return null;

    return {
      gap: gap,
      overlap: overlap,
      history: Number.isFinite(Number(candidateWin?.focusHistoryID))
        ? Number(candidateWin.focusHistoryID)
        : 999999
    };
  }

  function rankIsBetter(rank, bestRank) {
    if (!bestRank)
      return true;
    if (Math.abs(rank.gap - bestRank.gap) > 0.001)
      return rank.gap < bestRank.gap;
    if (Math.abs(rank.overlap - bestRank.overlap) > 0.001)
      return rank.overlap > bestRank.overlap;
    return rank.history < bestRank.history;
  }

  function localDirectionalCandidate(current, candidates, direction) {
    let best = null;
    let bestRank = null;
    for (const candidate of candidates) {
      if (addressOf(candidate) === selectedAddress)
        continue;
      const rank = localDirectionalRank(current, candidate, direction);
      if (rank && rankIsBetter(rank, bestRank)) {
        best = candidate;
        bestRank = rank;
      }
    }
    return best;
  }

  function moveSpatialSelection(direction) {
    const current = windowByAddress(selectedAddress);
    const candidates = orderedWindows();
    if (!current || candidates.length === 0)
      return;

    const currentWorkspace = Number(current.workspace?.id || 0);
    let local = null;
    if (layoutForWorkspace(currentWorkspace) === "monocle") {
      if (direction === "left" || direction === "right") {
        const members = focusWindows(currentWorkspace);
        const index = members.findIndex(win => win.address === selectedAddress);
        local = members[index + (direction === "left" ? -1 : 1)];
      }
    } else {
      local = localDirectionalCandidate(current, candidates, direction);
    }
    if (local) {
      selectedAddress = addressOf(local);
      return;
    }

    const origin = windowGridPoint(current, direction);
    let best = null;
    let bestScore = 999999;
    for (const candidate of candidates) {
      if (addressOf(candidate) === selectedAddress)
        continue;
      if (Number(candidate?.workspace?.id || 0) === currentWorkspace)
        continue;
      const score = overviewDirectionalScore(origin, windowGridPoint(candidate, direction), direction);
      if (score >= 0 && score < bestScore) {
        best = candidate;
        bestScore = score;
      }
    }

    if (best)
      selectedAddress = addressOf(best);
  }

  function selectDirection(direction) {
    if (!sessionActive)
      return;

    moveSpatialSelection(direction);
  }

  function windowDataForToplevel(toplevel) {
    return HyprlandWindow.dataForToplevel(toplevel);
  }

  function monitorData(monitor) {
    const ipc = monitor?.lastIpcObject || {};
    return Object.assign({}, ipc, {
      id: Number(monitor?.id ?? ipc.id ?? -1),
      name: String(monitor?.name || ipc.name || ""),
      x: Number(monitor?.x ?? ipc.x ?? 0),
      y: Number(monitor?.y ?? ipc.y ?? 0),
      width: Number(monitor?.width ?? ipc.width ?? 1920),
      height: Number(monitor?.height ?? ipc.height ?? 1080),
      scale: Number(monitor?.scale ?? ipc.scale ?? 1),
      focused: Boolean(monitor?.focused)
    });
  }

  function snapshotState() {
    windows = (Hyprland.toplevels.values || []).map(windowDataForToplevel);
    const current = Hyprland.activeToplevel
      || (Hyprland.toplevels.values || []).find(function(toplevel) { return toplevel?.activated; });
    activeWindow = current ? windowDataForToplevel(current) : {};
    normalizeFocusOrder();
  }

  function normalizeFocusOrder() {
    const candidates = (windows || []).filter(validWindow);
    const valid = {};
    for (const win of candidates)
      valid[addressOf(win)] = true;

    let order = focusOrder.filter(function(address) { return valid[address]; });
    const fallback = candidates.slice().sort(function(a, b) {
      const ah = Number.isFinite(Number(a.focusHistoryID)) ? Number(a.focusHistoryID) : 999999;
      const bh = Number.isFinite(Number(b.focusHistoryID)) ? Number(b.focusHistoryID) : 999999;
      return ah - bh;
    });
    for (const win of fallback) {
      const address = addressOf(win);
      if (order.indexOf(address) < 0)
        order.push(address);
    }

    const activeAddress = addressOf(activeWindow);
    if (valid[activeAddress])
      order = [activeAddress].concat(order.filter(function(address) { return address !== activeAddress; }));
    replaceFocusOrder(order);
  }

  function replaceFocusOrder(order) {
    // This is internal MRU state read imperatively by selection. Mutating it
    // in place avoids invalidating the hidden overview on every focus event.
    focusOrder.splice(0, focusOrder.length);
    for (const address of order)
      focusOrder.push(address);
  }

  function recordFocusedAddress(address) {
    const focused = HyprlandWindow.normalizedAddress(address);
    if (focused.length === 0)
      return;
    replaceFocusOrder([focused].concat(focusOrder.filter(function(item) { return item !== focused; })));
  }

  function repairSelection() {
    if (!sessionActive)
      return;
    const candidates = orderedWindows();
    if (candidates.length === 0) {
      cancel();
    } else if (!candidates.some(win => addressOf(win) === selectedAddress)) {
      selectedAddress = addressOf(candidates[0]);
    }
  }

  function acceptClientSnapshot(clients) {
    if (!open || stateRefreshQueued) {
      finishClientSnapshot();
      return;
    }
    windows = LauncherSearch.manageableClients(clients);
    const current = Hyprland.activeToplevel;
    activeWindow = windowByAddress(HyprlandWindow.normalizedAddress(current?.address))
      || (current ? windowDataForToplevel(current) : {});
    normalizeFocusOrder();
    repairSelection();
    finishClientSnapshot();
  }

  function rejectClientSnapshot(reason) {
    console.error("window-switcher: authoritative client snapshot failed: " + reason);
    finishClientSnapshot();
  }

  function finishClientSnapshot() {
    const queued = stateRefreshQueued;
    stateRefreshQueued = false;
    if (queued && open)
      Qt.callLater(root.refreshState);
  }

  function refreshState() {
    if (open && !clientSnapshot.request())
      stateRefreshQueued = true;
  }

  function moveSelection(action) {
    const candidates = orderedWindows();
    if (candidates.length === 0) {
      cancel();
      return false;
    }

    if (["left", "right", "up", "down"].indexOf(action) >= 0) {
      if (!windowByAddress(selectedAddress))
        selectedAddress = addressOf(candidates[0]);
      moveSpatialSelection(action);
      return true;
    }

    let index = candidates.findIndex(function(win) {
      return addressOf(win) === selectedAddress;
    });
    if (index < 0)
      index = candidates.findIndex(function(win) {
        return addressOf(win) === addressOf(activeWindow);
      });
    if (index < 0)
      index = 0;

    if (action === "prev")
      index = (index - 1 + candidates.length) % candidates.length;
    else
      index = (index + 1) % candidates.length;
    selectedAddress = addressOf(candidates[index]);
    return true;
  }

  function altTab(action, screen) {
    const requestedAction = action || "next";
    if (!sessionActive) {
      snapshotState();
      if (orderedWindows().length === 0 || !placement.capture(screen))
        return;
      if (taskHost)
        taskHost.requestTask(root, placement.screen);
      originalAddress = addressOf(activeWindow);
      selectedAddress = originalAddress;
      if (!moveSelection(requestedAction))
        return;
      sessionActive = true;
      presentationTimer.restart();
      return;
    }

    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    moveSelection(requestedAction);
  }

  function commitSelection() {
    const address = validWindow(windowByAddress(selectedAddress)) ? selectedAddress : "";
    presentationTimer.stop();
    sessionActive = false;
    open = false;
    draggingAddress = "";
    dropWorkspace = 0;
    dropWindow = "";
    if (address.length > 0)
      hyprland.focusWindow(address);
  }

  function commit() {
    if (!sessionActive)
      return;
    commitSelection();
  }

  function cancel() {
    presentationTimer.stop();
    sessionActive = false;
    open = false;
    selectedAddress = originalAddress;
    draggingAddress = "";
    dropWorkspace = 0;
    dropWindow = "";
  }

  function moveWindow(address, workspace) {
    if (!address || !workspace)
      return;
    selectedAddress = address;
    hyprland.moveWindowToWorkspace(address, workspace);
  }

  function swapWindow(address, targetAddress) {
    if (!address || !targetAddress || address === targetAddress)
      return;
    selectedAddress = address;
    hyprland.swapWindow(address, targetAddress);
    Qt.callLater(root.refreshState);
  }

  function closeWindow(address) {
    hyprland.closeWindow(address);
  }

  function finishDrag() {
    const address = draggingAddress;
    const dragged = windowByAddress(address);
    const sourceWorkspace = Number(dragged?.workspace?.id || 0);
    const targetAddress = dropWindow;
    const targetWindow = windowByAddress(targetAddress);
    const targetWorkspace = dropWorkspace > 0
      ? dropWorkspace
      : Number(targetWindow?.workspace?.id || 0);
    draggingAddress = "";

    if (targetWorkspace > 0 && targetWorkspace !== sourceWorkspace)
      moveWindow(address, targetWorkspace);
    else if (targetAddress.length > 0 && targetAddress !== address)
      swapWindow(address, targetAddress);

    dropWorkspace = 0;
    dropWindow = "";
  }

  Timer {
    id: presentationTimer
    // A tap switches immediately without ever constructing the overview.
    // Holding Alt presents the visual navigator after the tap/hold boundary.
    interval: 70
    onTriggered: {
      if (!root.sessionActive)
        return;
      root.open = true;
      Hyprland.refreshWorkspaces();
      root.refreshState();
    }
  }

  Connections {
    target: Hyprland

    function onActiveToplevelChanged() {
      root.recordFocusedAddress(Hyprland.activeToplevel?.address || "");
    }

    function onRawEvent(event) {
      const layoutChanged = event.name === "configreloaded"
        || (event.name === "custom" && event.data === "desktop-shell:workspace-layout");
      if (layoutChanged)
        Hyprland.refreshWorkspaces();
      if (event.name === "closewindow") {
        const address = HyprlandWindow.normalizedAddress(event.data);
        root.replaceFocusOrder(root.focusOrder.filter(item => item !== address));
        if (root.sessionActive) {
          root.windows = root.windows.filter(win => root.addressOf(win) !== address);
          root.repairSelection();
        }
      }
      if (!root.open)
        return;
      if (event.name === "windowtitlev2") {
        // The preview already tracks the live title for Wayland toplevels.
        const address = HyprlandWindow.normalizedAddress(event.data.split(",", 1)[0]);
        if (root.captureSourcesByAddress[address])
          return;
      } else if (!layoutChanged && !["openwindow", "closewindow", "movewindowv2", "changefloatingmode"].includes(event.name)) {
        return;
      }
      if (clientSnapshot.pending)
        root.stateRefreshQueued = true;
      else
        Qt.callLater(root.refreshState);
    }
  }

  Component.onCompleted: snapshotState()

  PanelWindow {
    screen: placement.screen
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.namespace: "quickshell:windowSwitcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open
      ? WlrKeyboardFocus.OnDemand
      : WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    Loader {
      anchors.fill: parent
      active: surfaceTransition.presented
      sourceComponent: Rectangle {
        color: Theme.surfaceScrim
        opacity: surfaceTransition.progress
        focus: true

        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
          const keyText = String(event.text || "").toLowerCase();
          const left = event.key === Qt.Key_Left || keyText === "h";
          const right = event.key === Qt.Key_Right || keyText === "l";
          const up = event.key === Qt.Key_Up || keyText === "k";
          const down = event.key === Qt.Key_Down || keyText === "j";

          if (left)
            root.selectDirection("left");
          else if (right)
            root.selectDirection("right");
          else if (up)
            root.selectDirection("up");
          else if (down)
            root.selectDirection("down");
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            root.commit();
          else if (event.key === Qt.Key_Tab)
            root.moveSelection((event.modifiers & Qt.ShiftModifier) ? "prev" : "next");
          else
            return;

          event.accepted = true;
        }

        Keys.onReleased: event => {
          if (event.key === Qt.Key_Alt) {
            root.commit();
            event.accepted = true;
          }
        }

        MouseArea {
          anchors.fill: parent
          onClicked: root.cancel()
        }

        ShellPanel {
          id: overviewPanel
          readonly property int headerHeight: 59
          readonly property int footerHeight: 46
          readonly property int emptyHeight: 82
          readonly property real columnWidth: (width - 2 * root.panelInset
            - (root.previewColumns - 1) * root.cardGap) / root.previewColumns
          readonly property var rowLayouts: {
            let top = 0;
            return root.previewRows.map(row => {
              const occupied = row.filter(slot => root.windowsForWorkspace(slot.id).length > 0).length;
              const empty = row.length - occupied;
              const emptyWidth = Math.min(112, columnWidth);
              const windowWidth = occupied > 0
                ? Math.min(386, (row.length * columnWidth - empty * emptyWidth) / occupied) : 0;
              const height = occupied > 0 ? 42 + Math.min(194, windowWidth * 0.64) : emptyHeight;
              const layout = { top, height, windowWidth, emptyWidth };
              top += height + root.cardGap;
              return layout;
            });
          }
          readonly property real gridHeight: {
            const last = rowLayouts[rowLayouts.length - 1];
            return last ? last.top + last.height : 0;
          }

          width: root.overviewWidth
          height: Math.min(Math.max(1, parent.height - 32), headerHeight + gridHeight + footerHeight)
          anchors.centerIn: parent

          MouseArea { anchors.fill: parent }

          RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.panelInset + 2
            anchors.rightMargin: root.panelInset + 2
            anchors.topMargin: 13
            height: 34
            spacing: 10

            SwitcherAppIcon {
              Layout.preferredWidth: 29
              Layout.preferredHeight: 29
              source: root.iconSource(root.selectedWindow)
              tint: Theme.textSecondary
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: 1

              Text {
                Layout.fillWidth: true
                text: root.windowTitle(root.selectedWindow)
                color: Theme.textPrimary
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.titleSize
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }

              Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.applicationForWindow(root.selectedWindow)?.name || root.selectedWindow?.class || ""
                color: Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.captionSize
                elide: Text.ElideRight
              }
            }
          }

          Flickable {
            id: overviewGrid
            anchors.fill: parent
            anchors.leftMargin: root.panelInset
            anchors.rightMargin: root.panelInset
            anchors.topMargin: overviewPanel.headerHeight
            anchors.bottomMargin: overviewPanel.footerHeight
            clip: true
            contentWidth: width
            contentHeight: overviewPanel.gridHeight
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height && !root.draggingAddress
            acceptedButtons: Qt.NoButton
            ScrollBar.vertical: ThemedScrollBar {}

            function revealWorkspace() {
              const row = root.previewRows.findIndex(items => items.some(slot => slot.id === root.selectedWorkspace));
              const layout = overviewPanel.rowLayouts[row];
              if (layout && height > 0)
                contentY = SwitcherLayout.revealOffset(layout.top, layout.height, contentY, height, contentHeight);
            }

            onHeightChanged: revealWorkspace()

            Connections {
              target: root
              function onSelectedWorkspaceChanged() { overviewGrid.revealWorkspace(); }
              function onPreviewRowsChanged() { Qt.callLater(overviewGrid.revealWorkspace); }
            }

            Column {
              width: overviewGrid.width
              spacing: root.cardGap

              Repeater {
                model: root.previewRows
                Row {
                  id: workspaceRow
                  required property int index
                  required property var modelData
                  readonly property var rowLayout: overviewPanel.rowLayouts[index]
                  anchors.horizontalCenter: parent.horizontalCenter
                  height: rowLayout?.height || 0
                  spacing: root.cardGap
                  z: modelData.some(slot => slot.id === root.draggingWorkspace) ? 1 : 0

                  Repeater {
                    model: workspaceRow.modelData
                    SwitcherWorkspacePreview {
                      id: previewCard
                      required property var modelData
                      controller: root
                      slot: modelData
                      anchors.verticalCenter: workspaceRow.verticalCenter
                      width: previewCard.windows.length > 0 ? workspaceRow.rowLayout?.windowWidth || 0
                        : workspaceRow.rowLayout?.emptyWidth || 0
                      height: previewCard.windows.length > 0 ? workspaceRow.height : overviewPanel.emptyHeight
                    }
                  }
                }
              }
            }
          }

          RowLayout {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: root.panelInset }
            anchors.bottomMargin: 12
            spacing: 18
            KeyHint { keys: "← ↑ ↓ →"; label: "Move"; visible: overviewPanel.width >= 360 }
            KeyHint { keys: "Tab"; label: "Next"; visible: overviewPanel.width >= 490 }
            Item { Layout.fillWidth: true }
            Text {
              text: "Release Alt to focus"
              font.family: Theme.uiFontFamily
              font.pixelSize: Theme.detailSize
              color: Theme.textSecondary
            }
          }
        }
      }
    }

    Shortcut {
      sequence: "Esc"
      onActivated: root.cancel()
    }
  }
}
