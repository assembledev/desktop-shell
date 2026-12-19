pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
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

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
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
  property var browserTabState: ({ connected: false, session: "", tabs: [] })
  property int selectedIndex: 0
  property var pendingFocusTarget: null
  property string pendingProfileApplyId: ""
  property bool stateRefreshQueued: false

  readonly property bool browserTabsEnabled: Quickshell.env("DESKTOP_SHELL_BROWSER_TABS") === "1"
  readonly property string browserName: Quickshell.env("DESKTOP_SHELL_BROWSER_NAME") || "Browser"
  readonly property string browserEntryId: Quickshell.env("DESKTOP_SHELL_BROWSER_ENTRY_ID") || "firefox"
  readonly property string browserIcon: Quickshell.env("DESKTOP_SHELL_BROWSER_ICON") || "firefox"
  readonly property string browserTabsPath: browserTabsEnabled
    ? Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell/browser-tabs.json"
    : ""

  function openLauncher(screen, requestedMode) {
    if (!open && pendingProfileApplyId.length > 0)
      return;
    if (!placement.capture(screen))
      return;
    inputIntent.claimKeyboard();
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    if (open) {
      if (requestedMode && mode !== requestedMode) {
        mode = requestedMode;
        applyFilter();
      }
      Qt.callLater(function() { search.forceActiveFocus(); });
      return;
    }
    pendingFocusTarget = null;
    surfaceTransition.exitSpeedMultiplier = 1;
    mode = requestedMode || "launch";
    selectedIndex = 0;
    search.text = "";
    windows = [];
    open = true;
    applyFilter();
    refreshState();
    Qt.callLater(function() { search.forceActiveFocus(); });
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
    const raw = LauncherSearch.normalize(search.text.trim());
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
    const query = LauncherSearch.normalize(search.text.trim());
    return query.startsWith("@") ? query.slice(1) : null;
  }

  function emptyResultTitle() {
    if (launchProfileQuery() !== null)
      return "No profile found";
    if (mode === "launch")
      return "No application found";
    if (focusTabsOnly()) {
      if (!browserTabState?.connected)
        return "Browser tabs unavailable";
      return focusSearchSpec().query.length > 0
        ? "No matching browser tab"
        : "No browser tab to focus";
    }
    return search.text.length > 0 ? "No matching open target" : "No open window";
  }

  function emptyResultDetail() {
    if (focusTabsOnly() && !browserTabsEnabled)
      return "Browser tab integration is disabled";
    if (focusTabsOnly() && !browserTabState?.connected)
      return browserName + " extension is not connected";
    if (launchProfileQuery() !== null)
      return "Try @ followed by a configured profile ID";
    if (search.text.length > 0)
      return "Try a shorter or different search";
    return mode === "focus"
      ? "Nothing is open to focus yet"
      : "No visible desktop entries are available";
  }

  function workspaceLabel(win) {
    const id = Number(win?.workspace?.id);
    return Number.isFinite(id) ? ShellConfig.workspaceLabel(id) : "?";
  }

  function profileStatus(profileId, refresh) {
    return profileController.commandStatus(profileId, refresh);
  }

  function profileReady(profileId) {
    return profileController.profileReady(profileId);
  }

  function applyProfile(profileId) {
    return profileController.applyProfile(profileId);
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
    const win = currentFocusWindow();
    return String(win?.address || "");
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
      const query = LauncherSearch.normalize(search.text.trim());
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

  function currentFocusWindow() {
    const item = currentItem();
    return item?.window || null;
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
        backend,
        "browser-tabs",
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
      applyProfile(profileId);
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
      if (!profileReady(profileId)) {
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

    if (mode === "focus" && item.kind === "tab") {
      if (!forceLaunch)
        focusTab(item);
      return;
    }

    if (!forceLaunch && mode === "focus" && item.window) {
      focusWindow(currentFocusWindow());
      return;
    }

    launchApp(item);
  }

  function toggleMode() {
    const preferredId = selectedEntryId();
    const preferredWindowAddress = selectedWindowAddress();
    const preferredTabKey = selectedTabKey();
    mode = mode === "launch" ? "focus" : "launch";
    applyFilter(preferredId, preferredWindowAddress, preferredTabKey);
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

  function moveSelection(delta) {
    if (filtered.length === 0)
      return;
    selectedIndex = (selectedIndex + delta + filtered.length) % filtered.length;
  }

  function loadBrowserTabs(raw) {
    try {
      const state = JSON.parse(raw);
      if (state?.version !== 1
          || state?.connected !== true
          || typeof state?.session !== "string"
          || !Array.isArray(state?.tabs))
        throw new Error("invalid browser tab state");
      browserTabState = state;
    } catch (error) {
      browserTabState = ({ connected: false, session: "", tabs: [] });
      console.error("launcher: failed to parse browser tab state: " + error);
    }
    refreshTabResults();
  }

  function clearBrowserTabs() {
    browserTabState = ({ connected: false, session: "", tabs: [] });
    refreshTabResults();
  }

  function refreshTabResults() {
    if (!open || mode !== "focus") return;
    const spec = focusSearchSpec();
    if (spec.tabsOnly || spec.query.length > 0)
      applyFilter(selectedEntryId(), selectedWindowAddress(), selectedTabKey());
  }

  FileView {
    id: browserTabsFile
    path: root.browserTabsPath
    preload: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.loadBrowserTabs(text())
    onLoadFailed: root.clearBrowserTabs()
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

    InputIntent { id: inputIntent }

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

    Rectangle {
      id: panel

      // Hyprland ignores focus requests while this layer owns the keyboard.
      // If it never received focus, onDismissed still handles the request.
      Window.onActiveChanged: {
        if (!Window.active && !root.open)
          root.commitPendingFocus();
      }

      // Center the full list once. Filtering only moves the bottom edge.
      readonly property int fixedHeight: 2 * content.anchors.margins + searchBox.implicitHeight
        + footer.implicitHeight + 2 * content.spacing
      readonly property int rowHeight: 52
      readonly property int rowStep: rowHeight + list.spacing
      readonly property int capacity: Math.max(1, Math.min(8,
        Math.floor((window.height - 40 - fixedHeight + list.spacing) / rowStep)))
      readonly property int fullHeight: fixedHeight + capacity * rowStep - list.spacing

      width: Math.min(740, window.width - 40)
      height: Math.min(window.height - 40, content.implicitHeight + 2 * content.anchors.margins)
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: Math.max(20, Math.min(window.height - fullHeight - 20,
        Math.round((window.height - fullHeight) / 2) + 24))
      radius: Theme.groupRadius
      color: Theme.surface
      border.color: Theme.borderSubtle
      border.width: 1
      clip: true
      // Show results on the first frame; only the scrim fades in.
      opacity: root.open ? 1 : surfaceTransition.progress

      MouseArea {
        anchors.fill: parent
        onClicked: function(mouse) { mouse.accepted = true; }
      }

      ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 14
        spacing: 9

        Rectangle {
          id: searchBox
          Layout.fillWidth: true
          implicitHeight: 48
          radius: 10
          color: Theme.surfaceMuted
          border.color: search.activeFocus ? Qt.alpha(Theme.accent, 0.6) : Theme.borderSubtle
          border.width: 1

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: 18
          }

          Row {
            id: modeSwitch
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            ModeText {
              label: "Launch"
              active: root.mode === "launch"
              onClicked: {
                root.setMode("launch");
                search.forceActiveFocus();
              }
            }

            ModeText {
              label: "Focus"
              active: root.mode === "focus"
              onClicked: {
                root.setMode("focus");
                search.forceActiveFocus();
              }
            }
          }

          TextField {
            id: search

            anchors.left: parent.left
            anchors.leftMargin: 48
            anchors.right: modeSwitch.left
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height - 12
            background: null
            color: Theme.textPrimary
            selectedTextColor: Theme.textOnAccent
            selectionColor: Theme.accent
            placeholderText: root.mode === "focus"
              ? "Search open windows and tabs"
              : "Search applications or @profile"
            placeholderTextColor: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 16

            onTextChanged: {
              root.selectedIndex = 0;
              root.applyFilter();
            }
            onAccepted: root.commit(false)

            Keys.onPressed: event => {
              inputIntent.claimKeyboard();
              if (event.key === Qt.Key_Escape) {
                root.closeLauncher();
                event.accepted = true;
              } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
                root.moveSelection(-1);
                event.accepted = true;
              } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier))) {
                root.moveSelection(1);
                event.accepted = true;
              } else if (event.key === Qt.Key_Tab) {
                root.toggleMode();
                event.accepted = true;
              } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ControlModifier)) {
                root.commit(true);
                event.accepted = true;
              }
            }
          }
        }

        ListView {
          id: list
          Layout.fillWidth: true
          visible: root.filtered.length > 0
          Layout.preferredHeight: visible ? Math.min(panel.capacity, root.filtered.length) * panel.rowStep - spacing : 0
          clip: true
          spacing: 2
          // Keep hover and clicks alive across same-size client snapshot refreshes.
          model: root.filtered.length
          currentIndex: root.selectedIndex
          interactive: contentHeight > height

          onCurrentIndexChanged: {
            if (currentIndex >= 0)
              Qt.callLater(function() { list.positionViewAtIndex(list.currentIndex, ListView.Contain); });
          }

          delegate: ResultRow {
            required property int index
            width: list.width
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

        Item {
          visible: root.filtered.length === 0
          Layout.fillWidth: true
          implicitHeight: 86

          Column {
            anchors.centerIn: parent
            spacing: 7

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: root.mode === "focus" ? "󰖯" : (root.launchProfileQuery() !== null ? "󰐕" : "")
              color: Theme.accent
              font.family: Theme.fontFamily
              font.pixelSize: 22
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: root.emptyResultTitle()
              color: Theme.textPrimary
              font.family: Theme.uiFontFamily
              font.pixelSize: 18
              font.bold: true
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: root.emptyResultDetail()
              color: Theme.textMuted
              font.family: Theme.uiFontFamily
              font.pixelSize: 12
            }
          }
        }

        Item {
          id: footer
          visible: root.filtered.length > 0
          Layout.fillWidth: true
          implicitHeight: 27

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: Theme.borderSubtle
          }

          RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: 12

            Text {
              Layout.fillWidth: true
              text: root.mode === "focus"
                ? "↑↓ select   ·   Tab switch mode   ·   ! tabs only"
                : "↑↓ select   ·   @ profile   ·   Tab switch mode"
              color: Theme.textMuted
              font.family: Theme.uiFontFamily
              font.pixelSize: 12
            }

            Text {
              text: {
                if (root.mode === "launch" && root.currentItem()?.kind === "profile")
                  return "Enter apply profile";
                if (root.mode === "launch")
                  return "Enter launch";
                if (root.currentItem()?.kind === "tab")
                  return "Enter focus tab";
                return "Enter focus   ·   Ctrl+Enter launch new";
              }
              color: Theme.accent
              font.family: Theme.uiFontFamily
              font.pixelSize: 12
              font.bold: true
            }
          }
        }
      }
    }
  }

  component ModeText: Item {
    id: switchText
    property string label: ""
    property bool active: false
    signal clicked()

    width: labelItem.implicitWidth
    height: 28

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: switchText.clicked()
    }

    Text {
      id: labelItem
      anchors.centerIn: parent
      text: switchText.label
      color: switchText.active ? Theme.accent : Theme.textMuted
      font.family: Theme.uiFontFamily
      font.pixelSize: 12
      font.bold: true
    }

    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      width: switchText.active ? parent.width : 0
      height: 2
      radius: 1
      color: Theme.accent

      Behavior on width {
        MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
      }
    }
  }

  component ResultRow: Rectangle {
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

    radius: Theme.controlRadius
    color: selected ? Qt.alpha(Theme.accent, 0.15)
      : inputIntent.pointerActive && rowHover.containsMouse ? Theme.surfaceHover : "transparent"

    MouseArea {
      id: rowHover
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.clicked()
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 14
      anchors.rightMargin: 14
      spacing: 12

      Item {
        Layout.preferredWidth: 32
        Layout.preferredHeight: 32
        Layout.alignment: Qt.AlignVCenter

        IconImage {
          visible: row.entryIconSource.length > 0
          anchors.centerIn: parent
          width: 26
          height: width
          asynchronous: true
          source: row.entryIconSource
        }

        Text {
          visible: row.entryIconSource.length === 0
          anchors.centerIn: parent
          text: "◇"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 22
          font.bold: true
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
          font.pixelSize: 15
          font.bold: true
        }

        Text {
          visible: row.secondaryText.length > 0
          Layout.fillWidth: true
          text: row.secondaryText
          textFormat: Text.PlainText
          color: Theme.textMuted
          elide: Text.ElideRight
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
        }
      }

      Text {
        visible: row.targetActive
        text: "Current"
        color: Theme.info
        font.family: Theme.uiFontFamily
        font.pixelSize: 12
      }

      Text {
        text: {
          if (row.focusMode)
            return row.tabMode ? "Tab" : root.workspaceLabel(row.targetWindow);
          if (row.profileMode)
            return "Profile";
          if (row.wins.length === 0)
            return "";
          return row.wins.length === 1 ? "1 window" : row.wins.length + " windows";
        }
        visible: text.length > 0
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: 12
      }
    }
  }
}
