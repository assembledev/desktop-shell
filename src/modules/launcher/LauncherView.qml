pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import "../common"
import "../common/HyprlandWindow.js" as HyprlandWindow
import "LauncherSearch.js" as LauncherSearch
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() {
    pendingFocusTarget = null;
    pendingProfileApplyId = "";
    closeLauncher();
    surfaceTransition.snapDismissed();
    if (taskHost)
      taskHost.releaseTask(root);
  }
  onOpenChanged: {
    if (!open && !pendingFocusTarget && pendingProfileApplyId.length === 0 && taskHost)
      taskHost.releaseTask(root);
  }

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.closeLauncher()
  }
  HyprlandAdapter { id: hyprland }
  LauncherHistory {
    id: usage
    onRefreshed: initial => {
      if (initial)
        root.applyFilter();
      else
        root.applyFilter(root.selectedEntryId(), root.selectedWindowAddress(), root.selectedTabKey());
    }
  }
  readonly property alias profiles: profileController
  ProfileController {
    id: profileController
    applications: root.apps
    profiles: ShellConfig.launchProfiles
    presentationWindows: root.windows
    onApplyFinished: root.scheduleStateSnapshot()
  }
  HyprlandSnapshot {
    query: "clients"
    id: clientSnapshot
    onSucceeded: function(clients) { root.acceptClientSnapshot(clients); }
    onFailed: function(reason) { root.rejectClientSnapshot(reason); }
  }
  MotionTransition {
    id: surfaceTransition
    requested: root.open
    onDismissed: {
      root.commitPendingFocus();
      root.commitPendingProfileApply();
      if (!root.open && root.taskHost)
        root.taskHost.releaseTask(root);
    }
  }

  property bool open: false
  property string mode: "launch"
  property var windows: []
  property var activeWindow: ({})
  readonly property var apps: DesktopEntries.applications.values.filter(function(app) {
    return app && !app.noDisplay && String(app.name || "").length > 0;
  }).sort(function(a, b) {
    return a.name.localeCompare(b.name);
  })
  readonly property var preparedApps: LauncherSearch.prepareApplications(apps)
  readonly property var windowIndex: LauncherSearch.indexWindows(preparedApps, windows)
  property var filtered: []
  property int selectedIndex: 0
  property var pendingFocusTarget: null
  property string pendingProfileApplyId: ""
  property bool stateRefreshQueued: false

  readonly property alias browserTabsEnabled: browserTabs.enabled
  readonly property bool hasProfiles: Object.keys(ShellConfig.launchProfiles).length > 0
  readonly property alias browserTabState: browserTabs.snapshot
  readonly property string browserName: Quickshell.env("DESKTOP_SHELL_BROWSER_NAME") || "Browser"
  readonly property string browserEntryId: Quickshell.env("DESKTOP_SHELL_BROWSER_ENTRY_ID") || "firefox"
  readonly property string browserIcon: Quickshell.env("DESKTOP_SHELL_BROWSER_ICON") || "firefox"

  function openLauncher(screen, requestedMode) {
    if (!open && pendingProfileApplyId.length > 0)
      return;
    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    if (open) {
      if (requestedMode && mode !== requestedMode) {
        mode = requestedMode;
        applyFilter();
      }
      Qt.callLater(function() { panel.focusSearch(); });
      return;
    }
    pendingFocusTarget = null;
    surfaceTransition.exitSpeedMultiplier = 1;
    mode = requestedMode || "launch";
    selectedIndex = 0;
    panel.search.text = "";
    windows = [];
    open = true;
    applyFilter();
    refreshState();
    Qt.callLater(function() { panel.focusSearch(); });
  }

  function openFocusLauncher(screen) {
    openLauncher(screen, "focus");
  }

  function closeLauncher() {
    open = false;
  }

  function toggleLauncher(screen) {
    if (open && placement.matches(screen))
      closeLauncher();
    else
      openLauncher(screen);
  }

  function desktopId(app) {
    return LauncherSearch.normalize(String(app?.id || "").split("/").pop());
  }

  function refreshState() {
    snapshotActiveWindow();
    if (!clientSnapshot.request())
      stateRefreshQueued = true;
  }

  function scheduleStateSnapshot() {
    if (open)
      clientStateTimer.restart();
  }

  function snapshotActiveWindow() {
    const current = Hyprland.activeToplevel
      || (Hyprland.toplevels.values || []).find(function(toplevel) { return toplevel?.activated; });
    activeWindow = current ? HyprlandWindow.dataForToplevel(current) : {};
  }

  function finishClientSnapshot() {
    const queued = stateRefreshQueued;
    stateRefreshQueued = false;
    if (queued && open)
      Qt.callLater(function() { refreshState(); });
  }

  function acceptClientSnapshot(clients) {
    const preferredId = selectedEntryId();
    const preferredWindowAddress = selectedWindowAddress();
    const preferredTabKey = selectedTabKey();
    windows = LauncherSearch.manageableClients(clients);
    snapshotActiveWindow();
    applyFilter(preferredId, preferredWindowAddress, preferredTabKey);
    finishClientSnapshot();
  }

  function rejectClientSnapshot(reason) {
    console.error("launcher: authoritative client snapshot failed: " + reason);
    finishClientSnapshot();
  }

  function focusSearchSpec() {
    const raw = LauncherSearch.normalize(panel.search.text.trim());
    const tabsOnly = raw.startsWith("!");
    return {
      query: tabsOnly ? LauncherSearch.normalize(raw.slice(1).trim()) : raw,
      tabsOnly: tabsOnly
    };
  }

  function focusTabsOnly() {
    return mode === "focus" && focusSearchSpec().tabsOnly;
  }

  function launchProfileQuery() {
    if (mode !== "launch")
      return null;
    const query = LauncherSearch.normalize(panel.search.text.trim());
    return query.startsWith("@") ? query.slice(1) : null;
  }

  function emptyResultTitle() {
    if (launchProfileQuery() !== null)
      return hasProfiles ? "No profile found" : "No profiles configured";
    if (mode === "launch")
      return "No application found";
    if (focusTabsOnly()) {
      if (!browserTabsEnabled)
        return "Browser tab integration is disabled";
      if (!browserTabState?.connected)
        return browserName + " extension is not connected";
      return focusSearchSpec().query.length > 0
        ? "No matching browser tab"
        : "No browser tab to focus";
    }
    if (!panel.search.text.trim())
      return "No open windows";
    return browserTabsEnabled && browserTabState?.connected ? "No matching windows or tabs" : "No matching windows";
  }

  function workspaceLabel(win) {
    const id = Number(win?.workspace?.id);
    return Number.isFinite(id) ? ShellConfig.workspaceLabel(id) : "?";
  }

  readonly property var browserEntry: {
    for (const app of apps) {
      if (desktopId(app) === LauncherSearch.normalize(browserEntryId))
        return app;
    }

    return {
      id: browserEntryId,
      name: browserName,
      icon: browserIcon
    };
  }

  function iconSource(icon) {
    const value = String(icon || "").trim();
    if (value.startsWith("/"))
      return "file://" + value;
    if (value.indexOf(":") >= 0)
      return value;
    if (value.length > 0 && Quickshell.hasThemeIcon(value))
      return Quickshell.iconPath(value);

    const fallback = "applications-other";
    return Quickshell.hasThemeIcon(fallback)
      ? Quickshell.iconPath(fallback)
      : "";
  }

  function selectedEntryId() {
    const item = currentItem();
    return item ? desktopId(item.entry) : "";
  }

  function selectedWindowAddress() {
    return String(currentItem()?.window?.address || "");
  }

  function selectedTabKey() {
    const item = currentItem();
    if (item?.kind !== "tab")
      return "";
    return String(item.browserSession) + ":" + String(item.tab?.tabId);
  }

  function selectPreferredResult(id, preferredWindowAddress, preferredTabKey) {
    if (!id && !preferredWindowAddress && !preferredTabKey)
      return false;

    let appFallback = -1;
    for (let i = 0; i < filtered.length; i++) {
      const item = filtered[i];
      if (preferredTabKey
          && item.kind === "tab"
          && String(item.browserSession) + ":" + String(item.tab?.tabId) === preferredTabKey) {
        selectedIndex = i;
        return true;
      }
      if (preferredWindowAddress
          && String(item.window?.address || "") === preferredWindowAddress) {
        selectedIndex = i;
        return true;
      }
      if (appFallback < 0 && id && desktopId(item.entry) === id)
        appFallback = i;
    }

    if (appFallback >= 0) {
      selectedIndex = appFallback;
      return true;
    }

    return false;
  }

  function applyFilter(preferredId, preferredWindowAddress, preferredTabKey) {
    if (!open)
      return;
    const profileQuery = launchProfileQuery();
    let entries;
    if (mode === "focus") {
      const spec = focusSearchSpec();
      entries = LauncherSearch.focusEntries(windowIndex, spec.query, spec.tabsOnly, activeWindow,
        browserTabsEnabled ? browserTabState : null, browserEntry);
    } else if (profileQuery !== null) {
      entries = profileController.resultEntries(profileQuery);
    } else {
      const query = LauncherSearch.normalize(panel.search.text.trim());
      entries = LauncherSearch.launchEntries(preparedApps, windowIndex, query, activeWindow,
        usage.entries, Date.now() / 1000);
    }
    filtered = LauncherSearch.rank(entries, mode);
    if (selectPreferredResult(preferredId || "", preferredWindowAddress || "", preferredTabKey || ""))
      return;

    selectedIndex = filtered.length > 0 ? 0 : -1;
  }

  function currentItem() {
    if (selectedIndex < 0 || selectedIndex >= filtered.length)
      return null;
    return filtered[selectedIndex];
  }

  function focusWindow(win) {
    const address = String(win?.address || "");
    if (address.length === 0)
      return false;
    pendingFocusTarget = { kind: "window", address: address };
    surfaceTransition.exitSpeedMultiplier = 3;
    closeLauncher();
    return true;
  }

  function focusTab(item) {
    const session = String(item?.browserSession || "");
    const tabId = Number(item?.tab?.tabId);
    const windowId = Number(item?.tab?.windowId);
    if (!session || !Number.isInteger(tabId) || !Number.isInteger(windowId))
      return false;

    pendingFocusTarget = {
      kind: "tab",
      session: session,
      tabId: tabId,
      windowId: windowId
    };
    surfaceTransition.exitSpeedMultiplier = 3;
    closeLauncher();
    return true;
  }

  function commitPendingFocus() {
    const target = pendingFocusTarget;
    pendingFocusTarget = null;
    if (target?.kind === "window") {
      hyprland.focusWindow(String(target.address || ""));
    } else if (target?.kind === "tab") {
      Quickshell.execDetached([
        Quickshell.env("DESKTOP_SHELL_BROWSER_BRIDGE"),
        "activate",
        String(target.session || ""),
        String(target.tabId),
        String(target.windowId)
      ]);
    }
  }

  function commitPendingProfileApply() {
    const profileId = pendingProfileApplyId;
    pendingProfileApplyId = "";
    if (profileId.length > 0)
      profileController.applyProfile(profileId);
  }

  function launchApp(item) {
    const app = item?.entry;
    if (!app)
      return;
    const entryId = LauncherSearch.desktopEntryFileId(app);
    if (entryId.length === 0)
      return;
    if (!hyprland.launchDesktopEntry(entryId))
      return;
    usage.recordLaunch(entryId);
    closeLauncher();
  }

  function commit(forceLaunch) {
    const item = currentItem();
    if (!item)
      return;

    if (mode === "launch" && item.kind === "profile") {
      const profileId = String(item.profileId || "");
      if (!profileController.profileReady(profileId)) {
        closeLauncher();
        return;
      }

      // Hyprland can walk the focus history of several workspaces when an
      // active window is moved while an exclusive layer owns the keyboard.
      // Release and dismiss the layer before mutating the compositor graph.
      pendingProfileApplyId = profileId;
      surfaceTransition.exitSpeedMultiplier = 3;
      closeLauncher();
      return;
    }

    if (mode === "launch" || (forceLaunch && item.canLaunch))
      launchApp(item);
    else if (!forceLaunch && item.kind === "tab")
      focusTab(item);
    else if (!forceLaunch && item.window)
      focusWindow(item.window);
  }

  function setMode(nextMode) {
    if (mode === nextMode)
      return;
    const preferredId = selectedEntryId();
    const preferredWindowAddress = selectedWindowAddress();
    const preferredTabKey = selectedTabKey();
    mode = nextMode;
    applyFilter(preferredId, preferredWindowAddress, preferredTabKey);
  }

  BrowserTabs {
    id: browserTabs
    onSnapshotChanged: {
      if (!root.open || root.mode !== "focus") return;
      const spec = root.focusSearchSpec();
      if (spec.tabsOnly || spec.query.length > 0)
        root.applyFilter(root.selectedEntryId(), root.selectedWindowAddress(), root.selectedTabKey());
    }
  }

  Timer {
    id: clientStateTimer
    interval: 0
    repeat: false
    onTriggered: root.refreshState()
  }

  Instantiator {
    model: Hyprland.toplevels

    onObjectAdded: root.scheduleStateSnapshot()
    onObjectRemoved: root.scheduleStateSnapshot()

    Connections {
      required property var modelData
      target: modelData

      function onLastIpcObjectChanged() { root.scheduleStateSnapshot(); }
      function onWorkspaceChanged() { root.scheduleStateSnapshot(); }
      function onTitleChanged() { root.scheduleStateSnapshot(); }
    }
  }

  Connections {
    target: Hyprland

    function onActiveToplevelChanged() { root.scheduleStateSnapshot(); }
  }

  onPreparedAppsChanged: Qt.callLater(function() {
    root.applyFilter(root.selectedEntryId(), root.selectedWindowAddress(), root.selectedTabKey());
  })

  PanelWindow {
    id: window
    screen: placement.screen
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0

    WlrLayershell.namespace: "quickshell:launcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open
      ? WlrKeyboardFocus.Exclusive
      : WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    Rectangle {
      anchors.fill: parent
      color: Theme.surfaceScrim
      opacity: surfaceTransition.progress
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.open
      onClicked: root.closeLauncher()
    }

    PickerPanel {
      id: panel

      // Hyprland ignores focus requests while this layer owns the keyboard.
      // If it never received focus, onDismissed still handles the request.
      Window.onActiveChanged: {
        if (!Window.active && !root.open)
          root.commitPendingFocus();
      }

      opacity: surfaceTransition.panelOpacity
      modes: ["Launch", "Focus"]
      currentMode: root.mode === "launch" ? 0 : 1
      resultCount: root.filtered.length
      emptyTitle: root.emptyResultTitle()
      readonly property bool tabsOnly: root.focusTabsOnly()
      readonly property bool profilesOnly: root.launchProfileQuery() !== null
      status: {
        const noun = tabsOnly ? "tab" : profilesOnly ? "profile" : "result";
        return resultCount ? resultCount + " " + noun + (resultCount === 1 ? "" : "s") : "";
      }
      actionLabel: {
        switch (root.currentItem()?.kind) {
        case "tab": return "Focus tab";
        case "window": return "Focus";
        case "profile": return "Apply profile";
        default: return "Launch";
        }
      }
      onActionRequested: resultCount ? root.commit(false) : root.closeLauncher()
      search.placeholderText: !currentMode ? "Search applications…"
        : root.browserTabsEnabled ? "Search open windows and tabs…" : "Search open windows…"
      search.onTextChanged: {
        root.selectedIndex = 0;
        root.applyFilter();
      }
      onModeRequested: index => root.setMode(index ? "focus" : "launch")
      onMoveRequested: delta => {
        if (resultCount)
          root.selectedIndex = Math.max(0, Math.min(resultCount - 1, root.selectedIndex + delta));
      }
      onSearchKey: event => {
        if (event.key === Qt.Key_Escape)
          root.closeLauncher();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (!event.isAutoRepeat) root.commit(!!(event.modifiers & Qt.ControlModifier));
        } else {
          return;
        }
        event.accepted = true;
      }

      ListView {
        id: list
        anchors.fill: parent
        visible: count > 0
        clip: true
        // Keep hover and clicks alive across same-size client snapshot refreshes.
        model: root.filtered.length
        currentIndex: root.selectedIndex
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        ScrollBar.vertical: ThemedScrollBar {}

        delegate: ResultRow {
          required property int index
          width: list.width - (list.contentHeight > list.height ? 10 : 0)
          height: panel.rowHeight
          item: root.filtered[index]
          selected: index === root.selectedIndex
          mode: root.mode
          onClicked: {
            root.selectedIndex = index;
            root.commit(false);
          }
        }
      }

      hints: [
        KeyHint { keys: "↑ ↓"; label: "Move"; visible: list.count > 1 && panel.width >= 520 },
        KeyHint { keys: "Tab"; label: "Mode" },
        KeyHint {
          keys: panel.currentMode ? "!" : "@"
          label: panel.currentMode ? "Tabs only" : "Profiles"
          visible: panel.width >= 400 && !panel.tabsOnly && !panel.profilesOnly
            && (panel.currentMode ? root.browserTabsEnabled : root.hasProfiles)
        },
        KeyHint { keys: "Ctrl + Enter"; label: "Launch new"; visible: panel.width >= 620 && !!root.currentItem()?.canLaunch },
        Item { Layout.fillWidth: true }
      ]
    }
  }

  component ResultRow: Item {
    id: row
    property var item
    property bool selected: false
    property string mode: "launch"
    signal clicked()

    readonly property var entry: item?.entry
    readonly property var wins: item?.windows || []
    readonly property var targetWindow: item?.window || null
    readonly property var targetTab: item?.tab || null
    readonly property bool focusMode: mode === "focus"
    readonly property bool profileMode: !focusMode && item?.kind === "profile"
    readonly property bool tabMode: focusMode && item?.kind === "tab"
    readonly property string entryIconSource: root.iconSource(entry?.icon)
    readonly property bool targetActive: tabMode
      ? Boolean(targetTab?.current)
      : focusMode && LauncherSearch.isActiveWindow(targetWindow, root.activeWindow)
    readonly property string primaryText: focusMode
      ? (tabMode
          ? String(targetTab?.title || "Untitled tab")
          : String(targetWindow?.title || targetWindow?.initialTitle || "Untitled window"))
      : String(entry?.name || "")
    readonly property string secondaryText: {
      if (profileMode) {
        const description = String(item?.description || "");
        const summary = String(item?.summary || "");
        return description.length > 0 ? description + " · " + summary : summary;
      }
      if (!focusMode) {
        const description = String(entry?.genericName || entry?.comment || "").trim();
        return LauncherSearch.normalize(description) === LauncherSearch.normalize(primaryText) ? "" : description;
      }
      if (tabMode) {
        const group = String(targetTab?.group || "");
        const host = String(targetTab?.host || "");
        if (group && host)
          return group + " · " + host;
        return group || host || root.browserName;
      }
      const appName = String(entry?.name || entry?.id || "Unknown application");
      return LauncherSearch.normalize(primaryText) === LauncherSearch.normalize(appName) ? "" : appName;
    }

    PickerHighlight {
      selected: row.selected
      hovered: panel.pointerActive && rowHover.containsMouse
    }

    MouseArea {
      id: rowHover
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.clicked()
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 8
      anchors.rightMargin: 14
      spacing: 12

      Item {
        Layout.preferredWidth: 52
        Layout.preferredHeight: 32
        Layout.alignment: Qt.AlignVCenter

        IconImage {
          visible: row.entryIconSource.length > 0
          anchors.centerIn: parent
          width: 28
          height: width
          asynchronous: true
          source: row.entryIconSource
        }

        ShellSymbol {
          visible: row.entryIconSource.length === 0
          anchors.centerIn: parent
          symbol: row.profileMode ? "stack" : row.tabMode ? "link" : "display"
          tint: Theme.textMuted
          size: 20
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: 2

        Text {
          Layout.fillWidth: true
          text: row.primaryText
          textFormat: Text.PlainText
          color: Theme.textPrimary
          elide: Text.ElideRight
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.resultSize
          font.weight: Font.Medium
        }

        Text {
          visible: row.secondaryText.length > 0
          Layout.fillWidth: true
          text: row.secondaryText
          textFormat: Text.PlainText
          color: Theme.textMuted
          elide: Text.ElideRight
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
        }
      }

      Text {
        visible: row.targetActive
        text: "Current"
        color: Theme.info
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.captionSize
      }

      Text {
        text: {
          if (row.profileMode || panel.tabsOnly)
            return "";
          if (row.focusMode)
            return row.tabMode ? "Tab" : root.workspaceLabel(row.targetWindow);
          if (row.wins.length === 0)
            return "";
          return row.wins.length === 1 ? "1 window" : row.wins.length + " windows";
        }
        visible: text.length > 0
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.captionSize
      }
    }
  }
}
