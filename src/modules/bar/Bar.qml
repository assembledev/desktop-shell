import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Widgets
import "../common"
import "../common/AudioStatus.js" as AudioStatus
import "../launcher/LauncherSearch.js" as LauncherSearch
import "BarLayout.js" as BarLayout

Scope {
  id: root
  property var taskHost: null
  Component.onDestruction: { if (taskHost) taskHost.releaseTask(root); }
  readonly property var activeTask: taskHost ? taskHost.activeTaskFor(screen) : null
  function cancelTask() { power("close"); }
  required property var screen
  required property var sharedState
  readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
  readonly property var outputWorkspaces: screen ? shellConfig.workspaceItems(screen.name) : []
  readonly property bool outputFocused: shellConfig.focusedOutputName === String(screen?.name || "")
  readonly property var clock: sharedState.clockState
  readonly property var batteryState: sharedState.batteryState
  readonly property var keyboardState: sharedState.keyboardState
  signal calendarToggleRequested(var trigger)
  signal controlCenterToggleRequested
  signal tailscaleToggleRequested(var trigger)
  property bool tailscaleDetailsOpen: false
  signal profilesToggleRequested(string controlId, var trigger)
  property string profileDetailsId: ""
  signal networkToggleRequested(var trigger)
  property bool networkDetailsOpen: false

  Theme {
    id: theme
  }

  ShellConfig {
    id: shellConfig
  }

  BarSpacing {
    id: barSpacing
    compact: root.compact
    portrait: root.portraitMode
  }

  HyprlandAdapter {
    id: hyprland
  }

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  readonly property var popupInputWindows: trayShelfTransition.presented ? [barWindow, trayShelfWindow] : [barWindow]
  readonly property var surface: barWindow
  property bool compact: Quickshell.env("DESKTOP_SHELL_BAR_COMPACT") === "1"
  property bool showVram: Quickshell.env("DESKTOP_SHELL_BAR_SHOW_VRAM") !== "0"
  property bool workspaceIcons: Quickshell.env("DESKTOP_SHELL_BAR_WORKSPACE_ICONS") !== "0"
  readonly property bool barOpen: sharedState.barOpen
  readonly property bool portraitMode: Number(barWindow.screen?.width || 0) > 0 && Number(barWindow.screen?.width || 0) < Number(barWindow.screen?.height || 0)
  readonly property bool portraitNarrow: portraitMode && Number(barWindow.screen?.width || 0) < 700
  readonly property int desktopBarHeight: 37
  readonly property int portraitPrimaryHeight: 48
  readonly property int portraitSecondaryHeight: 40
  readonly property int barHeight: portraitMode ? portraitPrimaryHeight + portraitSecondaryHeight : desktopBarHeight

  readonly property string clockText: Qt.formatDateTime(clock.date, "ddd, MMM dd HH:mm")
  readonly property string clockTimeText: Qt.formatDateTime(clock.date, "HH:mm")
  readonly property string clockDateText: Qt.formatDateTime(clock.date, "ddd, MMM d")
  readonly property bool metricsVisible: root.barOpen && !root.portraitMode && barWindow.backingWindowVisible
  readonly property bool ramHovered: metricsVisible && Boolean(layoutLoader.item?.ramTrigger?.visible && layoutLoader.item?.ramTrigger?.hovered)
  readonly property bool batteryHovered: battery.available && Boolean(layoutLoader.item?.batteryHovered)
  readonly property bool ramDetailsVisible: detailPopupKind === "ram" && detailPopupTransition.presented
  readonly property bool vramVisible: root.metricsVisible && root.showVram
  readonly property var metrics: sharedState.metrics
  readonly property var battery: batteryState.data

  readonly property var notificationStatus: sharedState.notificationStatus
  readonly property bool notificationUnread: sharedState.notificationUnread
  readonly property bool dnd: sharedState.dnd
  property bool powerMenuOpen: false
  property bool canHibernate: false
  property string detailPopupKind: ""
  property string detailPopupPendingKind: ""
  property bool detailPopupOpen: false
  property bool detailPopupHovered: false
  property bool batteryAnalysisPinned: false
  readonly property bool recording: sharedState.recording
  readonly property double recordingStartedAt: sharedState.recordingStartedAt
  readonly property string recordingElapsed: sharedState.recordingElapsed
  property bool trayTriggerHovered: false
  property bool trayShelfHovered: false
  property bool trayShelfPinned: false
  property bool trayShelfOpen: false
  property int trayOpenMenus: 0
  readonly property string activeTitle: currentWorkspaceTitle()
  readonly property var desktopApplications: workspaceIcons ? (DesktopEntries.applications.values || []) : []
  property int workspaceIconRevision: 0
  property var sink: Pipewire.defaultAudioSink
  // Inspect every source, including non-default and virtual microphones. Sink
  // monitor capture is output recording and must not light the microphone badge.
  readonly property var microphoneLinks: sharedState.microphoneLinks
  readonly property var activeMicrophoneLinks: microphoneLinks.filter(link => link.state === PwLinkState.Active)
  readonly property string microphoneTooltip: {
    const names = [];
    for (const link of activeMicrophoneLinks) {
      const node = link.target;
      const name = String(node?.properties?.["application.name"] || node?.description || node?.name || "Unknown app");
      if (names.indexOf(name) < 0)
        names.push(name);
    }
    return "Microphone in use\n" + names.join("\n");
  }
  readonly property int textOpticalYOffset: 1
  readonly property int trayIconSize: portraitMode ? 36 : 20
  readonly property int trayIconImageSize: 20
  readonly property int trayExpandedSpacing: portraitMode ? barSpacing.portraitTrayItemGap : barSpacing.trayItemGap
  readonly property int trayCompactSpacing: portraitMode ? barSpacing.portraitTrayTightGap : barSpacing.trayTightGap
  readonly property int trayOverflowButtonWidth: portraitMode ? 40 : 34
  readonly property int desktopCenterClearance: barSpacing.centerClearance
  readonly property int desktopEdgeInset: barSpacing.edgeInset
  readonly property int desktopWorkspaceCompactWidth: 68
  readonly property int desktopWorkspaceExpandedWidth: 280
  readonly property int desktopWorkspaceGap: barSpacing.workspaceGap
  readonly property int portraitTitleReserve: portraitNarrow ? 120 : 170
  readonly property var trayItems: prioritizedTrayItems()
  readonly property int trayItemCount: trayItems.length
  readonly property int desktopWorkspaceCount: outputWorkspaces.length
  readonly property real desktopPreferredWorkspaceWidth: workspaceIcons ? BarLayout.workspaceRowWidth(desktopWorkspaceCount, desktopWorkspaceCompactWidth, desktopWorkspaceExpandedWidth, desktopWorkspaceGap, true) : 0
  readonly property real desktopMinimumTrayWidth: BarLayout.minimumTrayWidth(trayItemCount, trayIconSize, trayOverflowButtonWidth)
  // Read preferred child sizes, never allocated widths: the compact decision
  // must not depend on the geometry it changes.
  readonly property real desktopFullStatusWidth: Number(layoutLoader.item?.fullStatusWidth || 0)
  readonly property bool desktopCompactNetwork: !portraitMode && BarLayout.shouldCompactNetwork(desktopSideAvailableWidth, desktopFullStatusWidth, desktopMinimumTrayWidth, barSpacing.groupGap)
  readonly property real desktopMinimumRightWidth: desktopFullStatusWidth + (desktopMinimumTrayWidth > 0 ? desktopMinimumTrayWidth + barSpacing.groupGap : 0)
  readonly property real desktopFullClockWidth: Number(layoutLoader.item?.clockMeasureWidth || 0)
  readonly property bool desktopCompactClock: !portraitMode && !recording && BarLayout.shouldUseCompactClock(Number(barWindow.width || 0), desktopFullClockWidth, desktopPreferredWorkspaceWidth, desktopMinimumRightWidth, desktopEdgeInset, desktopCenterClearance)
  readonly property string desktopClockText: desktopCompactClock ? clockTimeText : clockText
  readonly property real desktopSideAvailableWidth: BarLayout.availableSideWidth(Number(barWindow.width || 0), Number(layoutLoader.item?.clockTrigger?.width || 0), desktopEdgeInset, desktopCenterClearance)
  readonly property bool desktopExpandActiveWorkspace: workspaceIcons && BarLayout.shouldExpandActiveWorkspace(desktopSideAvailableWidth, desktopWorkspaceCount, desktopWorkspaceCompactWidth, desktopWorkspaceExpandedWidth, desktopWorkspaceGap)
  readonly property real desktopTrayWidthBudget: Number(barWindow.width || 0) / 2 - Number(layoutLoader.item?.clockTrigger?.width || 0) / 2 - desktopCenterClearance - desktopEdgeInset - Number(layoutLoader.item?.fixedStatusWidth || 0) - barSpacing.groupGap
  readonly property real portraitTrayWidthBudget: Number(barWindow.width || 0) - portraitTitleReserve - Number(layoutLoader.item?.fixedStatusWidth || 0) - barSpacing.groupGap - barSpacing.portraitEdgeInset * 2 - barSpacing.itemGap
  readonly property real trayWidthBudget: Math.max(0, portraitMode ? portraitTrayWidthBudget : (desktopCompactNetwork ? Math.min(desktopTrayWidthBudget, desktopMinimumTrayWidth) : desktopTrayWidthBudget))
  readonly property int trayInlineCount: inlineTrayCountForBudget()
  readonly property var trayInlineItems: trayItems.slice(0, trayInlineCount)
  readonly property var trayOverflowItems: trayItems.slice(trayInlineCount)
  readonly property int trayOverflowCount: trayOverflowItems.length
  readonly property int trayShelfColumns: Math.max(1, Math.min(portraitMode ? 5 : 8, Math.max(1, trayOverflowCount), Math.floor((Number(screen?.width || 0) - 44 + trayShelfSpacing) / (trayIconSize + trayShelfSpacing))))
  readonly property int trayShelfRows: Math.max(1, Math.ceil(trayOverflowCount / trayShelfColumns))
  readonly property int trayShelfSpacing: portraitMode ? 8 : 12
  readonly property int trayShelfWidth: trayShelfColumns * trayIconSize + Math.max(0, trayShelfColumns - 1) * trayShelfSpacing + 20
  readonly property int trayShelfHeight: trayShelfRows * trayIconSize + Math.max(0, trayShelfRows - 1) * trayShelfSpacing + 20

  MotionTransition {
    id: barTransition
    requested: root.barOpen
  }

  MotionTransition {
    id: trayShelfTransition
    requested: root.barOpen && root.trayShelfOpen && root.trayOverflowCount > 0 && (!root.activeTask || root.activeTask === trayMenuPopup)
  }

  MotionTransition {
    id: powerMenuTransition
    requested: root.powerMenuOpen
  }

  readonly property var applicationIdentities: LauncherSearch.applicationIdentityIndex(desktopApplications)

  function workspaceLabel(id) {
    return shellConfig.workspaceLabel(id);
  }

  function workspaceToplevels(id) {
    return sharedState.windowsByWorkspace?.[id] || [];
  }

  function workspaceOccupied(id) {
    return workspaceToplevels(id).length > 0;
  }

  function workspaceActive(id) {
    return Number(root.monitor?.activeWorkspace?.id || 0) === id;
  }

  function workspacePrimaryToplevel(id) {
    const windows = workspaceToplevels(id);
    return windows.find(function (toplevel) {
      return toplevel.activated;
    }) || windows[0] || null;
  }

  function toplevelFocusHistoryId(toplevel) {
    const value = Number(toplevel?.lastIpcObject?.focusHistoryID);
    return Number.isFinite(value) ? value : 999999;
  }

  function toplevelWindowData(toplevel) {
    const ipc = toplevel?.lastIpcObject || {};
    return {
      hidden: Boolean(ipc.hidden),
      class: String(toplevel?.wayland?.appId || ipc.class || ""),
      initialClass: String(ipc.initialClass || ""),
      title: String(toplevel?.title || ipc.title || ""),
      initialTitle: String(ipc.initialTitle || "")
    };
  }

  function applicationForToplevel(toplevel) {
    const win = toplevelWindowData(toplevel);
    const best = LauncherSearch.applicationForWindow(applicationIdentities, win);

    if (best)
      return {
        key: String(best.id || best.name || win.class),
        icon: String(best.icon || "")
      };

    return {
      key: "window:" + String(win.class || win.title),
      icon: ""
    };
  }

  function workspaceApplications(id) {
    const windows = workspaceToplevels(id).slice().sort(function (a, b) {
      if (Boolean(a?.activated) !== Boolean(b?.activated))
        return a?.activated ? -1 : 1;
      return toplevelFocusHistoryId(a) - toplevelFocusHistoryId(b);
    });
    const seen = {};
    const applications = [];

    for (const toplevel of windows) {
      const app = applicationForToplevel(toplevel);
      if (seen[app.key])
        continue;
      seen[app.key] = true;
      applications.push(app);
      if (applications.length >= 3)
        break;
    }

    return applications.reverse();
  }

  function currentWorkspaceTitle() {
    return normalizeWindowTitle(workspacePrimaryToplevel(root.monitor?.activeWorkspace?.id || 0)?.title || "");
  }

  function focusWorkspace(id) {
    hyprland.focusWorkspace(id, screen?.name);
  }

  function prioritizedTrayItems() {
    const attention = [];
    const regular = [];
    const items = SystemTray.items.values;

    for (const item of items) {
      if (item.status === Status.NeedsAttention)
        attention.push(item);
      else
        regular.push(item);
    }

    return attention.concat(regular);
  }


  function inlineTrayCountForBudget() {
    return BarLayout.inlineTrayCount(trayItemCount, trayWidthBudget, trayIconSize, trayExpandedSpacing, trayCompactSpacing, trayOverflowButtonWidth);
  }

  function updateTrayShelfOpen() {
    if (trayOverflowCount <= 0) {
      trayShelfCloseTimer.stop();
      trayTriggerHovered = false;
      trayShelfHovered = false;
      trayShelfPinned = false;
      trayShelfOpen = false;
    } else if (trayTriggerHovered || trayShelfHovered || trayShelfPinned || trayOpenMenus > 0) {
      trayShelfCloseTimer.stop();
      trayShelfOpen = true;
    } else {
      trayShelfCloseTimer.restart();
    }
  }

  function closeUnpinnedTrayShelf() {
    if (trayShelfPinned)
      return;

    trayShelfCloseTimer.stop();
    trayTriggerHovered = false;
    trayShelfHovered = false;
    trayShelfOpen = false;
  }

  function normalizeWindowTitle(title) {
    return String(title || "");
  }

  function batteryColor() {
    return batteryState.severity === "critical" ? theme.danger : batteryState.severity === "low" ? theme.warning : theme.success;
  }

  function batteryTextColor() {
    return batteryState.severity === "normal" ? theme.textPrimary : batteryColor();
  }

  function batteryAnalysis() {
    return battery.analysis || {};
  }

  function batteryMetric(name) {
    const analysis = batteryAnalysis();
    const value = analysis[name];
    return value === undefined || value === null || String(value).length === 0 ? "--" : String(value);
  }

  function updateDetailPopup() {
    if (!barOpen || activeTask) return;
    if (ramHovered || batteryHovered || (battery.available && batteryAnalysisPinned)) {
      detailPopupCloseTimer.stop();
      const kind = ramHovered ? "ram" : "battery";
      if (detailPopupTransition.presented && detailPopupKind !== kind) {
        detailPopupPendingKind = kind;
        detailPopupOpen = false;
      } else {
        detailPopupKind = kind;
        detailPopupPendingKind = "";
        detailPopupOpen = true;
      }
    } else if (detailPopupHovered) {
      detailPopupCloseTimer.stop();
    } else if (detailPopupOpen || detailPopupPendingKind) {
      detailPopupCloseTimer.restart();
    }
  }

  function closeDetailPopup() {
    detailPopupCloseTimer.stop();
    detailPopupPendingKind = "";
    detailPopupOpen = false;
    detailPopupHovered = false;
  }

  onRamHoveredChanged: updateDetailPopup()
  onBatteryHoveredChanged: updateDetailPopup()
  onActiveTaskChanged: if (activeTask) closeDetailPopup()

  onBarOpenChanged: {
    if (!barOpen) {
      power("close");
      trayMenuPopup.closeImmediately();
      trayShelfPinned = false;
      trayShelfOpen = false;
      batteryAnalysisPinned = false;
      closeDetailPopup();
    }
  }

  onPortraitModeChanged: {
    trayMenuPopup.closeImmediately();
    root.trayTriggerHovered = false;
    root.trayShelfHovered = false;
    root.trayShelfPinned = false;
    root.trayShelfOpen = false;
    root.batteryAnalysisPinned = false;
    root.closeDetailPopup();
  }

  onPowerMenuOpenChanged: {
    if (powerMenuOpen) {
      canHibernate = false;
      if (batteryState.available)
        powerCapabilities.running = true;
    }
    if (!powerMenuOpen && taskHost)
      taskHost.releaseTask(root);
  }


  Process {
    id: powerCapabilities
    command: [root.backend, "bar", "session", "capabilities"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.canHibernate = JSON.parse(text).hibernate === true; }
        catch (error) { root.canHibernate = false; }
      }
    }
  }

  function movePowerFocus(direction) {
    const actions = powerMenuColumn.children.filter(item => item.visible && item.enabled && item.activeFocusOnTab);
    if (actions.length === 0) return;
    const current = actions.findIndex(item => item.activeFocus);
    const next = current < 0 ? (direction > 0 ? 0 : actions.length - 1) : (current + direction + actions.length) % actions.length;
    actions[next].forceActiveFocus(Qt.TabFocusReason);
  }

  function power(action, keyboard = false) {
    const opening = action === "open" || (action === "toggle" && !powerMenuOpen);
    if (opening && taskHost)
      taskHost.requestTask(root, screen);
    powerMenuWindow.keyboardRequested = opening && keyboard;
    powerMenuOpen = opening;
    if (opening && keyboard)
      Qt.callLater(() => { if (root.powerMenuOpen && powerMenuWindow.keyboardRequested) lockAction.forceActiveFocus(Qt.TabFocusReason); });
  }

  Connections {
    target: root.batteryState
    function onAvailableChanged() {
      if (!root.batteryState.available) {
        root.batteryAnalysisPinned = false;
        if (root.detailPopupKind === "battery") root.closeDetailPopup();
      }
    }
  }

  Timer {
    id: detailPopupCloseTimer
    interval: 140
    onTriggered: root.closeDetailPopup()
  }

  Timer {
    id: trayShelfCloseTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (!root.trayTriggerHovered && !root.trayShelfHovered && !root.trayShelfPinned && root.trayOpenMenus <= 0)
        root.trayShelfOpen = false;
    }
  }

  onTrayOverflowCountChanged: updateTrayShelfOpen()

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (root.workspaceIcons && event.name === "openwindow")
        Qt.callLater(function () {
          root.workspaceIconRevision++;
        });

    }
  }

  TrayMenu {
    id: trayMenuPopup
    taskHost: root.taskHost
    shellScreen: root.screen
    barSurface: barWindow
    barVisible: root.barOpen

    onOpened: function (fromShelf) {
      root.trayOpenMenus = fromShelf ? 1 : 0;
      root.updateTrayShelfOpen();
    }

    onClosed: function (fromShelf) {
      if (fromShelf) {
        root.trayOpenMenus = 0;
        // A menu layer can cover the shelf before its hover handler receives
        // a leave event. Do not let that stale hover keep an unpinned shelf
        // open after the menu has gone away.
        if (!root.trayShelfPinned) {
          root.closeUnpinnedTrayShelf();
          return;
        }
      }
      root.updateTrayShelfOpen();
    }
  }

  Menu {
    id: workspaceMenu
    parent: barSurface
    popupType: Popup.Window
    property int workspaceId: 0
    readonly property var slot: root.outputWorkspaces.find(item => item.id === workspaceId && item.output)
    readonly property var destinations: slot ? Hyprland.monitors.values.filter(monitor =>
      monitor.name !== slot.output && monitor.activeWorkspace && (monitor.lastIpcObject.mirrorOf ?? "none") === "none") : []
    readonly property bool available: root.barOpen && destinations.length > 0
    onAvailableChanged: if (!available) close()
    onClosed: workspaceId = 0
    font.family: theme.uiFontFamily
    palette.window: theme.bgRaised
    palette.windowText: theme.textPrimary
    palette.text: theme.textPrimary
    palette.highlight: theme.bgHover
    palette.highlightedText: theme.textPrimary

    function openFor(button) {
      workspaceId = button.workspaceId;
      if (available) {
        const anchor = button.mapToItem(barSurface, 0, button.height);
        popup(anchor.x, anchor.y);
      } else {
        workspaceId = 0;
      }
    }

    Instantiator {
      model: workspaceMenu.destinations
      delegate: MenuItem {
        required property var modelData
        readonly property string displayModel: String(modelData.lastIpcObject.model || "").trim()
        text: "Move " + (workspaceMenu.slot?.label || "") + " to "
          + (displayModel ? displayModel + " (" + modelData.name + ")" : modelData.name)
        onTriggered: hyprland.moveWorkspaceToMonitor(workspaceMenu.workspaceId, modelData.name)
      }
      onObjectAdded: (index, item) => workspaceMenu.insertItem(index, item)
      onObjectRemoved: (index, item) => workspaceMenu.removeItem(item)
    }
  }

  PanelWindow {
    id: barWindow
    readonly property var popupPeers: root.taskHost?.popupInputWindows || root.popupInputWindows
    function popupTrigger(kind) {
      let item;
      if (kind === "calendar") item = layoutLoader.item?.clockTrigger;
      else if (kind === "network") item = layoutLoader.item?.connectionTrigger;
      else item = layoutLoader.item?.networkControls.popupTrigger(kind);
      return root.barOpen && item?.visible ? item : null;
    }
    screen: root.screen
    visible: true
    color: "transparent"
    exclusiveZone: root.barOpen ? root.barHeight : 0
    implicitHeight: root.barHeight
    WlrLayershell.namespace: "quickshell:bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      left: true
      right: true
    }

    mask: Region {
      item: barSurface
    }

    Rectangle {
      id: barSurface
      anchors.left: parent.left
      anchors.right: parent.right
      height: root.barHeight
      y: -root.barHeight * (1 - barTransition.progress)
      opacity: barTransition.progress
      color: theme.surface
      border.color: "transparent"
      border.width: 0
      clip: true

      Item {
        anchors.fill: parent

        Rectangle {
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 1
          color: theme.borderSubtle
        }

        Loader {
          id: layoutLoader
          anchors.fill: parent
          sourceComponent: root.portraitMode ? portraitLayout : desktopLayout
        }

        Component {
          id: desktopLayout

          Item {
            property alias clockTrigger: clockTarget
            property alias connectionTrigger: desktopConnection
            property alias networkControls: desktopNetworkControls
            property alias trayTrigger: desktopOverflow
            property alias batteryTrigger: batterySegmentLoader
            property alias ramTrigger: desktopRam
            property alias powerTrigger: powerIcon

            readonly property real fullStatusWidth: fullStatusGroupWidth() + barSpacing.groupGap + desktopActionGroup.implicitWidth
            readonly property real clockMeasureWidth: fullClockMeasure.implicitWidth
            readonly property real fixedStatusWidth: rightStatusRow.implicitWidth
            readonly property bool batteryHovered: Boolean(batterySegmentLoader.item?.hovered)

            function fullStatusGroupWidth() {
              let total = 0;
              let count = 0;
              for (const child of desktopStatusGroup.children) {
                if (!child.visible)
                  continue;
                const preferred = child === desktopNetworkControls ? desktopNetworkControls.fullWidth : (child.Layout.preferredWidth >= 0 ? child.Layout.preferredWidth : child.implicitWidth);
                total += Math.ceil(preferred);
                count++;
              }
              return total + Math.max(0, count - 1) * desktopStatusGroup.spacing;
            }

            RowLayout {
              anchors.left: parent.left
              anchors.leftMargin: barSpacing.edgeInset
              anchors.right: clockTarget.left
              anchors.rightMargin: barSpacing.centerClearance
              anchors.verticalCenter: parent.verticalCenter
              spacing: barSpacing.groupGap

              RowLayout {
                spacing: root.workspaceIcons ? barSpacing.workspaceGap : barSpacing.workspaceTextGap

                Repeater {
                  model: root.workspaceIcons ? root.outputWorkspaces : []
                  delegate: WorkspaceIconButton {
                    required property var modelData
                    workspaceId: modelData.id
                    label: modelData.label
                    active: root.workspaceActive(workspaceId)
                    occupied: root.workspaceOccupied(workspaceId)
                    applications: {
                      root.workspaceIconRevision;
                      return root.workspaceApplications(workspaceId);
                    }
                    activeTitle: active ? root.activeTitle : ""
                    activeColor: root.outputFocused ? theme.info : theme.textMuted
                    textColor: theme.textPrimary
                    mutedColor: theme.textMuted
                    hoverColor: theme.surfaceAccent
                    compactWidth: root.desktopWorkspaceCompactWidth
                    expandedWidth: root.desktopWorkspaceExpandedWidth
                    expandActive: root.desktopExpandActiveWorkspace
                    targetHeight: root.desktopBarHeight
                    onClicked: root.focusWorkspace(workspaceId)
                    onMoveMenuRequested: button => workspaceMenu.openFor(button)
                  }
                }

                Repeater {
                  model: root.workspaceIcons ? [] : root.outputWorkspaces
                  delegate: WorkspaceButton {
                    required property var modelData
                    workspaceId: modelData.id
                    label: modelData.label
                    active: root.workspaceActive(workspaceId)
                    occupied: root.workspaceOccupied(workspaceId)
                    onClicked: root.focusWorkspace(workspaceId)
                  }
                }
              }

              Text {
                visible: !root.workspaceIcons
                Layout.fillWidth: true
                text: root.activeTitle
                color: text.length > 0 ? theme.textPrimary : "transparent"
                font.family: theme.uiFontFamily
                font.pixelSize: 16
                font.bold: true
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
                topPadding: root.textOpticalYOffset
              }
            }

            Item {
              id: clockTarget
              anchors.centerIn: parent
              width: root.recording ? recordingClock.implicitWidth : clockLabel.implicitWidth
              height: root.barHeight

              Text {
                id: clockLabel
                visible: !root.recording
                anchors.centerIn: parent
                anchors.verticalCenterOffset: root.textOpticalYOffset
                text: root.desktopClockText
                color: theme.textPrimary
                font.family: theme.uiFontFamily
                font.pixelSize: 16
                font.bold: true
              }

              Text {
                id: fullClockMeasure
                visible: false
                text: root.clockText
                font.family: theme.uiFontFamily
                font.pixelSize: 16
                font.bold: true
              }

              RecordingIndicator {
                id: recordingClock
                visible: root.recording
                anchors.centerIn: parent
                width: implicitWidth
                height: implicitHeight
                elapsed: root.recordingElapsed
                clockTime: root.clockTimeText
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.calendarToggleRequested(clockTarget)
              }
            }

            RowLayout {
              anchors.right: parent.right
              anchors.rightMargin: barSpacing.edgeInset
              anchors.verticalCenter: parent.verticalCenter
              spacing: barSpacing.groupGap

              Item {
                visible: root.trayItemCount > 0
                Layout.preferredWidth: visible ? trayInlineRow.implicitWidth : 0
                Layout.preferredHeight: root.barHeight

                RowLayout {
                  id: trayInlineRow
                  anchors.centerIn: parent
                  spacing: root.trayOverflowCount > 0 ? root.trayCompactSpacing : root.trayExpandedSpacing

                  Repeater {
                    model: root.trayInlineItems
                    delegate: TrayIcon {
                      required property SystemTrayItem modelData
                      item: modelData
                    }
                  }

                  TrayOverflowButton {
                    id: desktopOverflow
                    visible: root.trayOverflowCount > 0
                    items: root.trayOverflowItems
                    onHoveredChanged: {
                      root.trayTriggerHovered = hovered;
                      root.updateTrayShelfOpen();
                    }
                    onClicked: {
                      root.trayShelfPinned = !root.trayShelfPinned;
                      root.updateTrayShelfOpen();
                    }
                  }
                }
              }

              RowLayout {
                id: rightStatusRow
                spacing: barSpacing.groupGap

                RowLayout {
                  id: desktopStatusGroup
                  spacing: barSpacing.itemGap

                  MicrophoneIndicator {}

                  BarSegment {
                    visible: Boolean(root.sink?.ready && root.sink?.audio)
                    symbol: AudioStatus.icon(root.sink?.audio)
                    label: root.sink?.audio?.muted ? "OFF" : Math.round((root.sink?.audio?.volume || 0) * 100) + "%"
                    iconColor: AudioStatus.accent(root.sink?.audio, theme)
                    clickable: true
                    onClicked: {
                      if (root.sink?.audio)
                        root.sink.audio.muted = !root.sink.audio.muted;
                    }
                  }

                  NetworkControls {
                    id: desktopNetworkControls
                    compactLabels: root.desktopCompactNetwork
                    controller: root.sharedState.network
                    tailscaleModel: root.sharedState.tailscale
                    tailscaleDetailsOpen: root.tailscaleDetailsOpen
                    onTailscaleDetailsRequested: trigger => root.tailscaleToggleRequested(trigger)
                    profileDetailsId: root.profileDetailsId
                    onProfilesRequested: (controlId, trigger) => root.profilesToggleRequested(controlId, trigger)
                    itemPadding: barSpacing.itemPadding
                    itemGap: barSpacing.itemGap
                    contentGap: barSpacing.contentGap
                  }

                  BarSegment {
                    id: desktopRam
                    icon: "󰟜"
                    label: String(root.metrics.ramText || "--").split("/")[0]
                    iconColor: theme.resource
                  }

                  BarSegment {
                    visible: root.showVram && root.metrics.hasVram
                    icon: "󰢮"
                    label: String(root.metrics.vramText || "--").split("/")[0]
                    iconColor: theme.info
                  }

                  Loader {
                    id: batterySegmentLoader
                    active: root.battery.available
                    visible: active
                    Layout.preferredWidth: active && item ? item.preferredWidth : 0
                    Layout.preferredHeight: root.barHeight

                    sourceComponent: BarSegment {
                      icon: batteryState.icon
                      label: batteryState.label
                      iconColor: root.batteryColor()
                      textColor: root.batteryTextColor()
                    }
                  }
                }

                RowLayout {
                  id: desktopActionGroup
                  spacing: barSpacing.itemGap

                  BarSegment {
                    label: keyboardState.label
                  }

                  ConnectionSegment { id: desktopConnection }

                  NotificationSegment {
                    icon: root.notificationStatus.text || ""
                    unread: root.notificationUnread
                    dnd: root.dnd
                    onClicked: root.controlCenterToggleRequested()
                  }

                  ShellSymbol {
                    id: powerIcon
                    Layout.preferredWidth: barSpacing.actionSize
                    Layout.preferredHeight: root.barHeight
                    symbol: "power"
                    size: 20
                    tint: powerMouse.containsMouse || root.powerMenuOpen ? theme.dangerStrong : theme.danger
                    scale: powerMouse.pressed ? 0.86 : (powerMouse.containsMouse ? 1.08 : 1)

                    Behavior on tint {
                      MotionColorAnimation {
                        role: MotionNumberAnimation.Feedback
                      }
                    }
                    Behavior on scale {
                      MotionNumberAnimation {
                        role: MotionNumberAnimation.Feedback
                      }
                    }

                    MouseArea {
                      id: powerMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.power("toggle")
                    }
                  }
                }
              }
            }
          }
        }

        Component {
          id: portraitLayout

          Item {
            property alias clockTrigger: portraitClockTarget
            property alias connectionTrigger: portraitConnection
            property alias networkControls: portraitNetworkControls
            property alias trayTrigger: portraitOverflow
            property alias batteryTrigger: portraitBattery
            property alias powerTrigger: portraitPowerIcon
            readonly property real fixedStatusWidth: portraitFixedStatusRow.implicitWidth
            readonly property bool batteryHovered: portraitBattery.hovered

            Rectangle {
              anchors.left: parent.left
              anchors.leftMargin: barSpacing.portraitEdgeInset
              anchors.right: parent.right
              anchors.rightMargin: barSpacing.portraitEdgeInset
              y: root.portraitPrimaryHeight
              height: 1
              color: theme.borderSubtle
            }

            RowLayout {
              id: portraitWorkspaceRow
              anchors.left: parent.left
              anchors.leftMargin: barSpacing.portraitEdgeInset
              anchors.top: parent.top
              height: root.portraitPrimaryHeight
              spacing: root.workspaceIcons ? barSpacing.workspaceGap : barSpacing.workspaceTextGap

              Repeater {
                model: root.workspaceIcons ? root.outputWorkspaces : []
                delegate: WorkspaceIconButton {
                  required property var modelData
                  workspaceId: modelData.id
                  label: modelData.label
                  active: root.workspaceActive(workspaceId)
                  occupied: root.workspaceOccupied(workspaceId)
                  applications: {
                    root.workspaceIconRevision;
                    return root.workspaceApplications(workspaceId);
                  }
                  activeTitle: ""
                  activeColor: root.outputFocused ? theme.info : theme.textMuted
                  textColor: theme.textPrimary
                  mutedColor: theme.textMuted
                  hoverColor: theme.surfaceAccent
                  compactWidth: root.desktopWorkspaceCompactWidth
                  expandActive: false
                  targetHeight: root.portraitPrimaryHeight
                  onClicked: root.focusWorkspace(workspaceId)
                  onMoveMenuRequested: button => workspaceMenu.openFor(button)
                }
              }

              Repeater {
                model: root.workspaceIcons ? [] : root.outputWorkspaces
                delegate: WorkspaceButton {
                  required property var modelData
                  workspaceId: modelData.id
                  label: modelData.label
                  active: root.workspaceActive(workspaceId)
                  occupied: root.workspaceOccupied(workspaceId)
                  targetHeight: root.portraitPrimaryHeight
                  onClicked: root.focusWorkspace(workspaceId)
                }
              }
            }

            Item {
              id: portraitClockTarget
              width: root.portraitNarrow ? 92 : 138
              height: root.portraitPrimaryHeight
              anchors.top: parent.top
              anchors.horizontalCenter: parent.horizontalCenter

              Column {
                anchors.centerIn: parent
                spacing: -1

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  text: root.clockTimeText
                  color: theme.textPrimary
                  font.family: theme.uiFontFamily
                  font.pixelSize: 18
                  font.bold: true
                }

                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  visible: !root.portraitNarrow
                  text: root.clockDateText
                  color: theme.textMuted
                  font.family: theme.uiFontFamily
                  font.pixelSize: 9
                  font.bold: true
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.calendarToggleRequested(portraitClockTarget)
              }
            }

            RowLayout {
              anchors.right: parent.right
              anchors.rightMargin: barSpacing.portraitEdgeInset
              anchors.top: parent.top
              height: root.portraitPrimaryHeight
              spacing: barSpacing.itemGap

              BarSegment {
                visible: !root.portraitNarrow
                label: keyboardState.label
                targetHeight: root.portraitPrimaryHeight
              }

              ConnectionSegment { id: portraitConnection; targetHeight: root.portraitPrimaryHeight }

              NotificationSegment {
                icon: root.notificationStatus.text || ""
                unread: root.notificationUnread
                dnd: root.dnd
                targetHeight: root.portraitPrimaryHeight
                onClicked: root.controlCenterToggleRequested()
              }

              ShellSymbol {
                id: portraitPowerIcon
                Layout.preferredWidth: barSpacing.actionSize
                Layout.preferredHeight: root.portraitPrimaryHeight
                symbol: "power"
                size: 20
                tint: portraitPowerMouse.containsMouse || root.powerMenuOpen ? theme.dangerStrong : theme.danger
                scale: portraitPowerMouse.pressed ? 0.86 : (portraitPowerMouse.containsMouse ? 1.08 : 1)

                Behavior on tint {
                  MotionColorAnimation {
                    role: MotionNumberAnimation.Feedback
                  }
                }
                Behavior on scale {
                  MotionNumberAnimation {
                    role: MotionNumberAnimation.Feedback
                  }
                }

                MouseArea {
                  id: portraitPowerMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.power("toggle")
                }
              }
            }

            RowLayout {
              anchors.left: parent.left
              anchors.leftMargin: barSpacing.portraitEdgeInset
              anchors.right: parent.right
              anchors.rightMargin: barSpacing.portraitEdgeInset
              anchors.top: parent.top
              anchors.topMargin: root.portraitPrimaryHeight + 1
              anchors.bottom: parent.bottom
              spacing: barSpacing.groupGap

              Text {
                Layout.fillWidth: true
                Layout.minimumWidth: root.portraitTitleReserve
                text: root.activeTitle
                color: text.length > 0 ? theme.textPrimary : theme.textMuted
                font.family: theme.uiFontFamily
                font.pixelSize: 14
                font.bold: true
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
              }

              RecordingIndicator {
                visible: root.recording
                elapsed: root.recordingElapsed
              }

              Item {
                visible: root.trayItemCount > 0
                Layout.preferredWidth: visible ? portraitTrayInlineRow.implicitWidth : 0
                Layout.preferredHeight: root.portraitSecondaryHeight

                RowLayout {
                  id: portraitTrayInlineRow
                  anchors.centerIn: parent
                  spacing: root.trayOverflowCount > 0 ? root.trayCompactSpacing : root.trayExpandedSpacing

                  Repeater {
                    model: root.trayInlineItems
                    delegate: TrayIcon {
                      required property SystemTrayItem modelData
                      item: modelData
                    }
                  }

                  TrayOverflowButton {
                    id: portraitOverflow
                    visible: root.trayOverflowCount > 0
                    items: root.trayOverflowItems
                    onHoveredChanged: {
                      root.trayTriggerHovered = hovered;
                      root.updateTrayShelfOpen();
                    }
                    onClicked: {
                      root.trayShelfPinned = !root.trayShelfPinned;
                      root.updateTrayShelfOpen();
                    }
                  }
                }
              }

              RowLayout {
                id: portraitFixedStatusRow
                spacing: barSpacing.itemGap

                MicrophoneIndicator {}

                BarSegment {
                  visible: Boolean(root.sink?.ready && root.sink?.audio)
                  symbol: AudioStatus.icon(root.sink?.audio)
                  label: root.sink?.audio?.muted ? "OFF" : Math.round((root.sink?.audio?.volume || 0) * 100) + "%"
                  iconColor: AudioStatus.accent(root.sink?.audio, theme)
                  clickable: true
                  targetHeight: root.portraitSecondaryHeight
                  onClicked: {
                    if (root.sink?.audio)
                      root.sink.audio.muted = !root.sink.audio.muted;
                  }
                }

                NetworkControls {
                  id: portraitNetworkControls
                  controller: root.sharedState.network
                  tailscaleModel: root.sharedState.tailscale
                  tailscaleDetailsOpen: root.tailscaleDetailsOpen
                  onTailscaleDetailsRequested: trigger => root.tailscaleToggleRequested(trigger)
                  profileDetailsId: root.profileDetailsId
                  onProfilesRequested: (controlId, trigger) => root.profilesToggleRequested(controlId, trigger)
                  targetHeight: root.portraitSecondaryHeight
                  itemPadding: barSpacing.itemPadding
                  itemGap: barSpacing.itemGap
                  contentGap: barSpacing.contentGap
                }

                BarSegment {
                  id: portraitBattery
                  visible: root.battery.available
                  icon: batteryState.icon
                  label: batteryState.label
                  iconColor: root.batteryColor()
                  textColor: root.batteryTextColor()
                  clickable: true
                  targetHeight: root.portraitSecondaryHeight
                  onClicked: {
                    root.batteryAnalysisPinned = !root.batteryAnalysisPinned;
                    root.updateDetailPopup();
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  BarPopupPlacement {
    id: shelfPlacement
    trigger: layoutLoader.item?.trayTrigger || null
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barHeight
    preferredWidth: root.trayShelfWidth
    gap: theme.barPopoverGap
    active: root.trayShelfOpen
    onAnchorLost: { root.trayShelfPinned = false; root.trayShelfOpen = false; }
  }

  PanelWindow {
    id: trayShelfWindow
    screen: root.screen
    visible: trayShelfTransition.presented
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:trayShelf"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    margins {
      top: root.barHeight
    }

    mask: Region {
      item: root.trayShelfPinned || root.trayOpenMenus > 0 ? trayShelfBox : trayShelfDismissLayer
    }

    Item {
      id: trayShelfDismissLayer
      anchors.fill: parent

      MouseArea {
        anchors.fill: parent
        enabled: !root.trayShelfPinned
        onClicked: root.closeUnpinnedTrayShelf()
      }
    }

    Rectangle {
      id: trayShelfBox
      width: shelfPlacement.width
      height: Math.min(root.trayShelfHeight, shelfPlacement.maximumHeight)
      clip: true
      x: shelfPlacement.x
      y: shelfPlacement.y
      radius: 12
      color: theme.surface
      border.color: theme.borderSubtle
      border.width: 1
      opacity: trayShelfTransition.progress
      scale: 0.9 + trayShelfTransition.progress * 0.1
      transformOrigin: Item.Top
      transform: Translate {
        y: (1 - trayShelfTransition.progress) * -10
      }

      HoverHandler {
        onHoveredChanged: {
          root.trayShelfHovered = hovered;
          root.updateTrayShelfOpen();
        }
      }

      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: root.trayShelfHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        GridLayout {
          x: 10
          y: 10
          columns: root.trayShelfColumns
          columnSpacing: root.trayShelfSpacing
          rowSpacing: root.trayShelfSpacing

          Repeater {
            model: root.trayOverflowItems
            delegate: TrayIcon {
              required property SystemTrayItem modelData
              item: modelData
              trackShelfMenu: true
            }
          }
        }
      }
    }
  }

  BarPopupPlacement {
    id: detailPopupPlacement
    trigger: (root.detailPopupKind === "ram" ? layoutLoader.item?.ramTrigger : layoutLoader.item?.batteryTrigger) || null
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barHeight
    preferredWidth: root.detailPopupKind === "ram" ? 280 : 232
    gap: theme.barPopoverGap
    active: root.detailPopupOpen
    onAnchorLost: root.closeDetailPopup()
  }

  MotionTransition {
    id: detailPopupTransition
    requested: root.detailPopupOpen && root.barOpen && !root.activeTask
    exitSpeedMultiplier: root.detailPopupPendingKind ? 2.5 : 1

    onDismissed: {
      if (!root.detailPopupPendingKind) return;
      root.detailPopupKind = root.detailPopupPendingKind;
      root.detailPopupOpen = true;
      root.detailPopupPendingKind = "";
    }
  }

  BarOverlayWindow {
    barSurface: barWindow
    requested: detailPopupTransition.requested
    presented: detailPopupTransition.presented || root.detailPopupPendingKind.length > 0
    surfaceNamespace: "quickshell:batteryAnalysis"
    popupContent: detailPopupBox
    hoverOnly: true

    Rectangle {
      id: detailPopupBox
      readonly property bool showingRam: root.detailPopupKind === "ram"
      x: detailPopupPlacement.x
      y: detailPopupPlacement.y
      width: detailPopupPlacement.width
      height: Math.min(showingRam ? ramCard.implicitHeight : batteryAnalysisColumn.implicitHeight + 20, detailPopupPlacement.maximumHeight)
      clip: true
      radius: 12
      color: theme.surface
      border.color: theme.borderSubtle
      border.width: 1
      opacity: detailPopupTransition.progress
      scale: 0.9 + detailPopupTransition.progress * 0.1
      transformOrigin: Item.Top
      transform: Translate {
        y: (1 - detailPopupTransition.progress) * -10
      }

      HoverHandler {
        onHoveredChanged: {
          root.detailPopupHovered = hovered;
          root.updateDetailPopup();
        }
      }

      RamDetails {
        id: ramCard
        // Keep both layouts ready so crossing the bar changes contents and bounds together.
        opacity: detailPopupBox.showingRam ? 1 : 0
        enabled: detailPopupBox.showingRam
        anchors.fill: parent
        colors: theme
        details: root.metrics.ramDetails ?? null
        processes: detailPopupTransition.requested && detailPopupTransition.progress < 1 ? null : (root.sharedState.topProcesses ?? null)
        onCopyPid: pid => Quickshell.execDetached(["wl-copy", "--", pid])
      }

      Flickable {
        opacity: detailPopupBox.showingRam ? 0 : 1
        enabled: !detailPopupBox.showingRam
        anchors.fill: parent
        contentWidth: width
        contentHeight: batteryAnalysisColumn.implicitHeight + 20
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        ColumnLayout {
          id: batteryAnalysisColumn
          x: 11
          y: 10
          width: parent.width - 22
          spacing: 7

          BatteryMetricRow {
            icon: "󰔟"
            label: "Remaining"
            value: root.batteryMetric("estimateText")
            accent: theme.info
          }

          BatteryMetricRow {
            icon: "󱐋"
            label: "Now"
            value: root.batteryMetric("currentDraw")
            accent: theme.resource
          }

          BatteryMetricRow {
            icon: "󰔚"
            label: "Last hour"
            value: root.batteryMetric("hourAverage")
            accent: theme.utility
          }

          BatteryMetricRow {
            icon: "󰥔"
            label: "Since boot"
            value: root.batteryMetric("bootAverage")
            accent: theme.special
          }
        }
      }
    }
  }

  BarPopupPlacement {
    id: powerPlacement
    trigger: layoutLoader.item?.powerTrigger || null
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barHeight
    preferredWidth: 226
    gap: theme.barPopoverGap
    active: root.powerMenuOpen
    onAnchorLost: { root.power("close"); }
  }

  BarOverlayWindow {
    id: powerMenuWindow
    barSurface: barWindow
    requested: root.powerMenuOpen
    presented: powerMenuTransition.presented
    surfaceNamespace: "quickshell:powerMenu"
    popupContent: powerMenuBox
    onDismissRequested: root.power("close")

    FocusScope {
      id: powerLayer
      focus: root.powerMenuOpen
      Keys.onDownPressed: root.movePowerFocus(1)
      Keys.onUpPressed: root.movePowerFocus(-1)
      anchors.fill: parent

      MouseArea {
        anchors.fill: parent
        enabled: root.powerMenuOpen
        onClicked: root.powerMenuOpen = false
      }

      Rectangle {
        id: powerMenuBox
        clip: true
        width: powerPlacement.width
        height: Math.min(powerMenuColumn.implicitHeight + 26, powerPlacement.maximumHeight)
        x: powerPlacement.x
        y: powerPlacement.y
        radius: 12
        color: theme.surface
        border.color: theme.borderSubtle
        border.width: 1
        opacity: powerMenuTransition.progress
        scale: 0.9 + powerMenuTransition.progress * 0.1
        transformOrigin: Item.Top
        transform: Translate {
          y: (1 - powerMenuTransition.progress) * -10
        }

        MouseArea {
          anchors.fill: parent
          onClicked: function (mouse) {
            mouse.accepted = true;
          }
        }

        Flickable {
          id: powerFlickable
          anchors.fill: parent
          contentWidth: width
          contentHeight: powerMenuColumn.implicitHeight + 26
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
          ColumnLayout {
            id: powerMenuColumn
            x: 10
            y: 13
            width: parent.width - 20
            spacing: 5

            PowerMenuAction {
              id: lockAction
              iconText: ""
              label: "Lock"
              accent: theme.special
              onClicked: {
                root.powerMenuOpen = false;
                Quickshell.execDetached([root.backend, "lock"]);
              }
            }

            PowerMenuAction {
              iconText: "󰤄"
              label: "Sleep"
              accent: theme.info
              onClicked: {
                root.powerMenuOpen = false;
                Quickshell.execDetached([root.backend, "bar", "session", "sleep"]);
              }
            }

            PowerMenuAction {
              visible: root.batteryState.available && root.canHibernate
              iconText: "󰒲"
              label: "Hibernate"
              accent: theme.info
              onClicked: {
                root.powerMenuOpen = false;
                Quickshell.execDetached([root.backend, "bar", "session", "hibernate"]);
              }
            }

            PowerMenuAction {
              iconText: ""
              label: "Restart"
              accent: theme.warning
              onClicked: {
                root.powerMenuOpen = false;
                Quickshell.execDetached([root.backend, "bar", "session", "restart"]);
              }
            }

            PowerMenuAction {
              iconText: ""
              label: "Shutdown"
              accent: theme.danger
              danger: true
              onClicked: {
                root.powerMenuOpen = false;
                Quickshell.execDetached([root.backend, "bar", "session", "shutdown"]);
              }
            }
          }
        }
      }
    }

    Shortcut {
      sequence: "Esc"
      onActivated: root.powerMenuOpen = false
    }
  }

  component WorkspaceButton: Rectangle {
    id: wsButton
    property int workspaceId
    property string label
    property bool active
    property bool occupied
    property int targetHeight: root.barHeight
    readonly property real inactiveOpacity: occupied ? 0.86 : 0.42
    signal clicked

    Layout.preferredWidth: Math.max(30, wsText.implicitWidth + 12)
    Layout.preferredHeight: targetHeight
    color: "transparent"
    radius: 0
    scale: wsPointer.pressed ? 0.94 : (wsPointer.containsMouse ? 1.04 : 1)

    Behavior on scale {
      MotionNumberAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }

    Text {
      id: wsText
      anchors.centerIn: parent
      anchors.verticalCenterOffset: root.textOpticalYOffset
      text: wsButton.label
      color: wsButton.active ? theme.info : theme.textPrimary
      opacity: wsButton.active ? 1 : wsButton.inactiveOpacity
      font.family: theme.uiFontFamily
      font.pixelSize: 16
      font.bold: true

      Behavior on color {
        MotionColorAnimation {
          role: MotionNumberAnimation.FocusTravel
        }
      }
      Behavior on opacity {
        MotionNumberAnimation {
          role: MotionNumberAnimation.Feedback
        }
      }
    }

    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 2
      width: wsButton.active ? parent.width - 8 : (wsButton.occupied ? 14 : 0)
      height: wsButton.active ? 3 : 2
      radius: 2
      color: wsText.color
      opacity: wsButton.active ? 1 : wsButton.inactiveOpacity

      Behavior on width {
        MotionNumberAnimation {
          role: MotionNumberAnimation.FocusTravel
          speedMultiplier: 5
        }
      }
    }

    MouseArea {
      id: wsPointer
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: mouse => mouse.button === Qt.RightButton ? workspaceMenu.openFor(wsButton) : wsButton.clicked()
    }
  }

  component ConnectionSegment: BarSegment {
    id: connectionSegment
    symbol: root.sharedState.connection.icon
    symbolSize: 20
    iconColor: root.networkDetailsOpen ? theme.info : root.sharedState.connection.connected ? theme.textPrimary : theme.textMuted
    clickable: true
    onClicked: root.networkToggleRequested(connectionSegment)
    ShellToolTip {
      anchorItem: connectionSegment
      text: root.sharedState.connection.tooltip
      shown: connectionSegment.hovered && !root.networkDetailsOpen
    }
  }

  component BarSegment: Item {
    id: segment
    property string icon
    property string symbol: ""
    property int symbolSize: 16
    property string label
    property color iconColor: theme.textPrimary
    property color textColor: theme.textPrimary
    property bool clickable: false
    readonly property bool hovered: segmentMouse.containsMouse
    property int preferredWidth: content.implicitWidth + barSpacing.itemPadding * 2
    property int targetHeight: root.barHeight
    signal clicked

    Layout.preferredWidth: preferredWidth
    Layout.preferredHeight: targetHeight

    Row {
      id: content
      anchors.centerIn: parent
      spacing: barSpacing.contentGap
      scale: segmentMouse.pressed ? 0.92 : (segment.hovered ? 1.035 : 1)

      Behavior on scale {
        MotionNumberAnimation {
          role: MotionNumberAnimation.Feedback
        }
      }

      Text {
        visible: segment.symbol.length === 0
        text: segment.icon
        color: segment.iconColor
        font.family: theme.fontFamily
        font.pixelSize: 16
        font.bold: true
        verticalAlignment: Text.AlignVCenter
        anchors.verticalCenter: parent.verticalCenter
      }

      ShellSymbol {
        visible: segment.symbol.length > 0
        symbol: segment.symbol
        tint: segment.iconColor
        size: segment.symbolSize
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: segment.label
        color: segment.textColor
        font.family: theme.uiFontFamily
        font.pixelSize: 16
        font.bold: true
        verticalAlignment: Text.AlignVCenter
        y: root.textOpticalYOffset
      }
    }

    MouseArea {
      id: segmentMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: segment.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
      acceptedButtons: Qt.LeftButton
      onClicked: {
        if (segment.clickable)
          segment.clicked();
      }
    }
  }

  component MicrophoneIndicator: Rectangle {
    visible: root.activeMicrophoneLinks.length > 0
    implicitWidth: microphoneContent.implicitWidth + barSpacing.itemPadding * 2
    implicitHeight: 24
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    Layout.alignment: Qt.AlignVCenter
    radius: 8
    color: Qt.alpha(theme.dangerStrong, 0.12)
    border.color: Qt.alpha(theme.dangerStrong, 0.5)
    border.width: 1

    Row {
      id: microphoneContent
      anchors.centerIn: parent
      spacing: barSpacing.contentGap

      Text {
        text: "󰍬"
        color: theme.dangerStrong
        font.family: theme.fontFamily
        font.pixelSize: 16
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: "MIC"
        color: theme.dangerStrong
        font.family: theme.uiFontFamily
        font.pixelSize: 11
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    HoverHandler {
      id: microphoneHover
    }
    ThemedToolTip {
      colors: theme
      visible: parent.visible && microphoneHover.hovered
      delay: 350
      text: root.microphoneTooltip
    }
  }

  component RecordingIndicator: Rectangle {
    id: indicator
    property string elapsed: "00:00"
    property string clockTime: ""

    implicitWidth: content.implicitWidth + 20
    implicitHeight: 24
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    radius: 8
    color: Qt.alpha(theme.dangerStrong, 0.12)
    border.color: Qt.alpha(theme.dangerStrong, 0.5)
    border.width: 1

    Row {
      id: content
      anchors.centerIn: parent
      spacing: 7

      Rectangle {
        width: 8
        height: 8
        anchors.verticalCenter: parent.verticalCenter
        radius: 4
        color: theme.dangerStrong

        SequentialAnimation on opacity {
          running: indicator.visible
          loops: Animation.Infinite
          NumberAnimation {
            from: 1
            to: 0.32
            duration: 720
            easing.type: Easing.InOutSine
          }
          NumberAnimation {
            from: 0.32
            to: 1
            duration: 720
            easing.type: Easing.InOutSine
          }
        }
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.textOpticalYOffset
        text: "REC"
        color: theme.dangerStrong
        font.family: theme.uiFontFamily
        font.pixelSize: 12
        font.bold: true
      }

      Rectangle {
        width: 1
        height: 12
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.alpha(theme.dangerStrong, 0.34)
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.textOpticalYOffset
        text: indicator.elapsed
        color: theme.textPrimary
        font.family: theme.uiFontFamily
        font.pixelSize: 12
        font.bold: true
      }

      Rectangle {
        visible: indicator.clockTime.length > 0
        width: visible ? 1 : 0
        height: 12
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.alpha(theme.dangerStrong, 0.34)
      }

      Text {
        visible: indicator.clockTime.length > 0
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.textOpticalYOffset
        text: indicator.clockTime
        color: theme.textPrimary
        font.family: theme.uiFontFamily
        font.pixelSize: 12
        font.bold: true
      }
    }
  }

  component BatteryMetricRow: RowLayout {
    id: metric
    property string icon
    property string label
    property string value
    property color accent: theme.accent

    Layout.fillWidth: true
    Layout.preferredHeight: 23
    spacing: 8

    Rectangle {
      Layout.preferredWidth: 22
      Layout.preferredHeight: 22
      radius: 7
      color: Qt.alpha(metric.accent, 0.14)

      Text {
        anchors.centerIn: parent
        text: metric.icon
        color: metric.accent
        font.family: theme.fontFamily
        font.pixelSize: 12
        font.bold: true
      }
    }

    Text {
      text: metric.label
      color: theme.textPrimary
      font.family: theme.uiFontFamily
      font.pixelSize: 11
      font.bold: true
      elide: Text.ElideRight
      Layout.fillWidth: true
      verticalAlignment: Text.AlignVCenter
    }

    Item {
      Layout.preferredWidth: 62
      Layout.preferredHeight: 22

      Text {
        anchors.fill: parent
        text: metric.value
        color: theme.textPrimary
        font.family: theme.uiFontFamily
        font.pixelSize: 12
        font.bold: true
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }
    }
  }

  component NotificationSegment: Item {
    id: notif
    property string icon
    property bool unread
    property bool dnd
    property int targetHeight: root.barHeight
    signal clicked

    Layout.preferredWidth: barSpacing.actionSize
    Layout.preferredHeight: targetHeight

    Text {
      id: notificationIcon
      anchors.centerIn: parent
      text: notif.icon
      color: theme.textPrimary
      font.family: theme.fontFamily
      font.pixelSize: 19
      font.bold: true
      scale: notificationMouse.pressed ? 0.88 : (notificationMouse.containsMouse ? 1.06 : 1)

      Behavior on scale {
        MotionNumberAnimation {
          role: MotionNumberAnimation.Feedback
        }
      }
    }

    Rectangle {
      visible: notif.unread
      width: 7
      height: 7
      radius: 4
      color: theme.dangerStrong
      anchors.right: parent.right
      anchors.rightMargin: 4
      anchors.top: parent.top
      anchors.topMargin: 8
    }

    MouseArea {
      id: notificationMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: notif.clicked()
    }
  }

  component TrayIcon: MouseArea {
    id: trayIcon
    required property SystemTrayItem item
    property bool trackShelfMenu: false

    Layout.preferredWidth: root.trayIconSize
    Layout.preferredHeight: root.trayIconSize
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    scale: pressed ? 0.86 : (containsMouse ? 1.08 : 1)

    Behavior on scale {
      MotionNumberAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }

    function openMenu() {
      trayMenuPopup.openFor(trayIcon.item, trayIcon, trayIcon.trackShelfMenu ? trayShelfBox : null);
    }

    onClicked: function (mouse) {
      if (mouse.button === Qt.LeftButton && item.hasMenu) {
        openMenu();
      } else if (mouse.button === Qt.RightButton && item.hasMenu) {
        openMenu();
      } else if (mouse.button === Qt.LeftButton) {
        item.activate();
        if (trayIcon.trackShelfMenu && root.portraitMode) {
          root.trayShelfPinned = false;
          root.trayShelfOpen = false;
        }
      } else {
        item.secondaryActivate();
        if (trayIcon.trackShelfMenu && root.portraitMode) {
          root.trayShelfPinned = false;
          root.trayShelfOpen = false;
        }
      }
    }

    IconImage {
      width: root.trayIconImageSize
      height: root.trayIconImageSize
      anchors.centerIn: parent
      source: trayIcon.item.icon
    }
  }

  component TrayOverflowButton: Rectangle {
    id: overflow
    property var items: []
    readonly property bool hovered: overflowMouse.containsMouse
    signal clicked

    Layout.preferredWidth: root.trayOverflowButtonWidth
    Layout.preferredHeight: root.portraitMode ? 36 : 24
    radius: root.portraitMode ? 11 : 8
    color: overflow.hovered || root.trayShelfOpen ? theme.surfaceAccent : "transparent"
    border.color: root.trayShelfPinned ? Qt.alpha(theme.accent, 0.72) : "transparent"
    border.width: 1

    scale: overflowMouse.pressed ? 0.9 : (overflow.hovered ? 1.04 : 1)

    Behavior on color {
      MotionColorAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }
    Behavior on border.color {
      MotionColorAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }
    Behavior on scale {
      MotionNumberAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }

    Item {
      anchors.fill: parent

      Repeater {
        model: Math.min(2, overflow.items.length)

        IconImage {
          required property int index
          width: 15
          height: 15
          x: 3 + index * 6
          anchors.verticalCenter: parent.verticalCenter
          source: overflow.items[index]?.icon || ""
          opacity: index === 0 ? 0.68 : 1
        }
      }

      Rectangle {
        width: 17
        height: 17
        radius: 9
        anchors.right: parent.right
        anchors.rightMargin: 1
        anchors.verticalCenter: parent.verticalCenter
        color: theme.surface
        border.color: theme.borderSubtle
        border.width: 1

        Text {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: root.textOpticalYOffset
          text: overflow.items.length > 9 ? "9+" : String(overflow.items.length)
          color: theme.textPrimary
          font.family: theme.uiFontFamily
          font.pixelSize: overflow.items.length > 9 ? 8 : 9
          font.bold: true
        }
      }
    }

    MouseArea {
      id: overflowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: overflow.clicked()
    }
  }


  component PowerMenuAction: PowerAction {
    colors: theme
    onActiveFocusChanged: if (activeFocus) {
      const top = y + powerMenuColumn.y;
      powerFlickable.contentY = Math.max(0, Math.min(top, Math.max(powerFlickable.contentY, top + height - powerFlickable.height)));
    }
  }

}
