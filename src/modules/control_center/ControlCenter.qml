pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../common"
import "../common/AudioStatus.js" as AudioStatus
import "NotificationHistory.js" as History
import "Backend.js" as Backend
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { open = false; }

  required property var barSurface
  readonly property var screen: placement.screen

  signal notificationPopupsCloseRequested(string outputName)
  signal notificationPopupActivateRequested(string outputName)
  signal focusBarVisibilityRequested(bool visible)

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.open = false
    onScreenChanged: {
      if (root.open && screen !== null)
        brightnessModel.refreshBrightnessCapabilities();
    }
  }
  MotionTransition {
    id: mainSurfaceTransition
    requested: root.open
  }

  AudioModel {
    id: audioModel
    active: root.open && root.page === "audio"
    onLevelChanged: level => root.showOsd("volume", level)
  }
  WifiModel {
    id: wifiModel
    scannerActive: root.open && root.page === "wifi"
  }

  BluetoothModel {
    id: bluetoothModel
    backend: root.backend
    active: root.open && root.page === "bluetooth"
  }
  DisplayModel {
    id: displayModel
    backend: root.backend
    active: root.open && root.page === "display"
    onOutputsChanged: brightnessModel.refreshBrightnessCapabilities()
  }
  BrightnessModel {
    id: brightnessModel
    backend: root.backend
    onLevelChanged: level => root.showOsd("brightness", level)
  }
  NotificationModel {
    id: notificationModel
    backend: root.backend
    preferencesDir: root.preferencesDir
    active: root.open
    outputName: String(placement.target()?.name || "")
  }
  readonly property alias inbox: notificationModel

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property string preferencesDir: Quickshell.env("DESKTOP_SHELL_PREFERENCES_DIR")
  property var systemInfo: null
  property bool open: false
  property string page: "main"
  property string displayedPage: "main"
  property int pageDirection: 1
  readonly property int osdTimeout: 1100
  readonly property int osdRowHeight: 38
  readonly property int osdRowSpacing: 10
  readonly property int osdVerticalPadding: 24
  property var osdEntries: []
  readonly property var osdKinds: ({
      brightness: {
        icon: "󰃠",
        accent: Theme.utility
      },
      volume: {
        icon: AudioStatus.icon(audioModel.sink?.audio),
        accent: AudioStatus.accent(audioModel.sink?.audio, Theme)
      },
      fallback: {
        icon: "󰘳",
        accent: Theme.special
      }
    })
  property bool focusMode: false
  property bool focusBarOpen: false
  property bool barHovered: false
  readonly property bool canHideFocusBar: focusMode && focusBarOpen && !open && !barHovered
    && !focusEdges.instances.some(edge => edge.hovered)

  SequentialAnimation {
    id: pageTransition

    ParallelAnimation {
      MotionNumberAnimation {
        target: pageLoader
        property: "opacity"
        to: 0
        role: MotionNumberAnimation.SurfaceExit
      }
      MotionNumberAnimation {
        target: pageTranslation
        property: "x"
        to: -root.pageDirection * 18
        role: MotionNumberAnimation.SurfaceExit
      }
    }
    ScriptAction {
      script: {
        root.displayedPage = root.page;
        pageTranslation.x = root.pageDirection * 18;
      }
    }
    ParallelAnimation {
      MotionNumberAnimation {
        target: pageLoader
        property: "opacity"
        to: 1
        role: MotionNumberAnimation.Content
      }
      MotionNumberAnimation {
        target: pageTranslation
        property: "x"
        to: 0
        role: MotionNumberAnimation.Content
      }
    }
  }

  function clamp(value, minValue, maxValue) {
    return Math.max(minValue, Math.min(maxValue, value));
  }

  function osdIndex(kind) {
    for (let i = 0; i < osdEntries.length; i++) {
      if (osdEntries[i].kind === kind)
        return i;
    }
    return -1;
  }

  function osdKind(kind) {
    return osdKinds[kind] || osdKinds.fallback;
  }

  function osdIcon(kind) {
    return osdKind(kind).icon;
  }

  function osdAccent(kind) {
    return osdKind(kind).accent;
  }

  function armOsdSweep() {
    if (osdEntries.length === 0)
      return;

    const now = Date.now();
    let nextExpiry = osdEntries[0].expiresAt;
    for (let i = 1; i < osdEntries.length; i++)
      nextExpiry = Math.min(nextExpiry, osdEntries[i].expiresAt);

    osdSweepTimer.interval = Math.max(16, nextExpiry - now);
    osdSweepTimer.restart();
  }

  function sweepOsd() {
    const now = Date.now();
    osdEntries = osdEntries.filter(entry => entry.expiresAt > now);
    armOsdSweep();
  }

  function pruneOutputs() {
    const names = ShellConfig.screens.map(screen => String(screen.name));
    osdEntries = osdEntries.filter(entry => names.indexOf(entry.outputName) >= 0);
    notificationModel.pruneOutputs(names);
  }

  Connections {
    target: ShellConfig
    function onScreensChanged() { root.pruneOutputs(); }
  }

  function showOsd(kind, value, label) {
    const level = clamp(Number(value) || 0, 0, 1);
    const text = label === undefined ? Math.round(level * 100) + "%" : String(label);
    const entry = {
      kind: kind,
      osdLevel: level,
      displayText: text,
      expiresAt: Date.now() + osdTimeout,
      outputName: String(placement.target()?.name || "")
    };
    const index = osdIndex(kind);
    const entries = osdEntries.slice();
    if (index >= 0)
      entries[index] = entry;
    else
      entries.push(entry);
    osdEntries = entries;
    armOsdSweep();
  }

  function setFocusMode(enabled) {
    focusMode = enabled;
    focusFile.setText(enabled ? "1" : "0");
  }

  onFocusModeChanged: {
    focusBarOpen = false;
    focusBarVisibilityRequested(!focusMode);
  }

  function revealFocusBar() {
    if (!focusMode)
      return;
    focusBarOpen = true;
    focusBarVisibilityRequested(true);
  }

  // A page transition commits displayedPage after the exit animation. Choose
  // keyboard focus from that committed header, rather than the previous page.
  function focusKeyboardHeader() {
    Qt.callLater(function () {
      if (root.open && mainWindow.keyboardRequested && !mainInputIntent.pointerActive && root.displayedPage === root.page)
        mainHeader.focusDefault();
    });
  }

  onDisplayedPageChanged: focusKeyboardHeader()

  function openPanel(keyboard = true, screen) {
    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    mainWindow.keyboardRequested = keyboard;
    open = true;
    if (keyboard) {
      mainInputIntent.claimKeyboard();
      focusKeyboardHeader();
    } else {
      mainInputIntent.claimPointer();
    }
  }

  function toggleOpen(keyboard = true, screen) {
    if (open && placement.matches(screen))
      open = false;
    else {
      page = "main";
      openPanel(keyboard, screen);
    }
  }

  function openWifiPage(keyboard = true, screen) {
    const refresh = open && page === "wifi";
    page = "wifi";
    openPanel(keyboard, screen);
    if (refresh)
      wifiModel.scan();
  }

  function refreshSystemInfo() {
    if (systemStatusProc.running) {
      systemStatusProc.refreshPending = true;
      return;
    }
    systemStatusProc.refreshPending = false;
    systemStatusProc.exec(Backend.command(backend, ["system", "status-json"]));
  }

  onPageChanged: {
    if (!open || !mainSurfaceTransition.presented) {
      pageTransition.stop();
      displayedPage = page;
      pageLoader.opacity = 1;
      pageTranslation.x = 0;
    } else {
      pageDirection = page === "main" ? -1 : 1;
      pageTransition.restart();
    }
  }

  onOpenChanged: {
    if (open) {
      mainInputIntent.claimKeyboard();
      brightnessModel.refreshBrightnessCapabilities();
      revealFocusBar();
    } else if (taskHost) {
      taskHost.releaseTask(root);
    }
  }

  Timer {
    id: osdSweepTimer
    onTriggered: root.sweepOsd()
  }

  FileView {
    id: focusFile
    path: preferencesDir + "/focus"
    preload: true
    watchChanges: true
    onFileChanged: reload()
    printErrors: false
    onLoaded: root.focusMode = text().trim() === "1"
    onLoadFailed: root.focusMode = false
  }

  Process {
    id: systemStatusProc
    property bool refreshPending: false
    stdout: StdioCollector { id: systemStatusOutput }
    onExited: exitCode => {
      if (refreshPending)
        Qt.callLater(root.refreshSystemInfo);
      else
        root.systemInfo = exitCode === 0 ? Backend.parseJson(systemStatusOutput.text, null) : null;
    }
  }

  Process {
    command: [root.backend, "system", "watch"]
    running: root.backend.length > 0
    stdout: SplitParser { onRead: Qt.callLater(root.refreshSystemInfo) }
    stderr: SplitParser {
      onRead: line => {
        // Take the first snapshot after registration so an update cannot fall
        // between reading the state and subscribing to changes.
        if (line === "Watches established.")
          Qt.callLater(root.refreshSystemInfo);
        else if (line !== "Setting up watches.")
          console.warn("system status watch: " + line);
      }
    }
    onExited: Qt.callLater(root.refreshSystemInfo)
  }

  Timer {
    id: focusHideTimer
    interval: 1800
    running: root.canHideFocusBar
    onTriggered: {
      root.focusBarOpen = false;
      root.focusBarVisibilityRequested(false);
    }
  }

  IpcHandler {
    target: "controlCenter"
    function toggle() {
      root.toggleOpen();
    }
    function open() {
      root.page = "main";
      if (root.open)
        brightnessModel.refreshBrightnessCapabilities();
      root.openPanel();
    }
    function wifiPage() {
      root.openWifiPage();
    }
    function bluetoothPage() {
      root.page = "bluetooth";
      root.openPanel();
    }
    function audioPage() {
      root.page = "audio";
      root.openPanel();
    }
    function displayPage() {
      root.page = "display";
      root.openPanel();
      displayModel.refreshDisplays();
    }
    function close() {
      root.open = false;
    }
    function dnd() {
      notificationModel.toggleDnd();
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      const activatePrefix = "desktop-shell:activate-notification-popup:";
      if (event.name === "custom" && String(event.data || "").startsWith(activatePrefix)) {
        root.notificationPopupActivateRequested(String(event.data).slice(activatePrefix.length));
        return;
      }
      const prefix = "desktop-shell:dismiss-notification-popups:";
      if (event.name === "custom" && String(event.data || "").startsWith(prefix))
        root.notificationPopupsCloseRequested(String(event.data).slice(prefix.length));
      else if (event.name === "custom" && event.data === "desktop-shell:control-center:toggle")
        root.toggleOpen();
    }
  }

  BarOverlayWindow {
    id: mainWindow
    barSurface: root.barSurface
    targetScreen: placement.screen
    requested: root.open
    presented: mainSurfaceTransition.presented
    surfaceNamespace: "quickshell:controlCenter"
    popupContent: panel
    onDismissRequested: root.open = false

    InputIntent {
      id: mainInputIntent
    }

    Rectangle {
      anchors.fill: parent
      color: Theme.surfaceScrim
      opacity: mainSurfaceTransition.progress

      MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.open = false
      }

      Rectangle {
        id: panel
        width: Math.min(436, parent.width)
        height: parent.height
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: Theme.surface
        border.color: "transparent"
        border.width: 0
        radius: 0
        clip: true

        opacity: 0.42 + mainSurfaceTransition.progress * 0.58

        Rectangle {
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: 1
          color: Theme.borderMuted
        }

        MouseArea {
          anchors.fill: parent
          onClicked: function (mouse) {
            mouse.accepted = true;
          }
        }

        ColumnLayout {
          anchors.fill: parent
          anchors.leftMargin: 20
          anchors.rightMargin: 20
          anchors.topMargin: 20
          anchors.bottomMargin: 16
          spacing: 12
          opacity: Math.max(0, Math.min(1, (mainSurfaceTransition.progress - 0.12) / 0.88))
          transform: Translate {
            // Translate moves pixels without changing layout geometry.
            // qmllint disable Quick.layout-positioning
            x: (1 - mainSurfaceTransition.progress) * 10
            // qmllint enable Quick.layout-positioning
          }

          ControlHeader {
            id: mainHeader
            Layout.fillWidth: true
            pageTitle: root.displayedPage === "audio" ? "Sound" : root.displayedPage === "wifi" ? "Wi-Fi" : (root.displayedPage === "bluetooth" ? "Bluetooth" : (root.displayedPage === "display" ? "Displays" : "Control Center"))
            backVisible: root.displayedPage !== "main"
            onBack: root.page = "main"
          }

          Loader {
            id: pageLoader
            // ColumnLayout owns geometry; page motion only transforms pixels.
            transform: Translate {
              id: pageTranslation
            }
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: root.displayedPage === "audio" ? audioPage : root.displayedPage === "wifi" ? wifiPage : (root.displayedPage === "bluetooth" ? bluetoothPage : (root.displayedPage === "display" ? displayPage : mainPage))
          }
        }
      }
    }

    Shortcut {
      sequence: "Esc"
      onActivated: root.open = false;
    }
  }

  Variants {
    model: ShellConfig.screens
    PanelWindow {
      id: osdWindow
      required property var modelData
      OsdModel {
        id: osdRows
        entries: root.osdEntries
        outputName: String(osdWindow.modelData.name)
      }
      MotionTransition {
        id: osdSurfaceTransition
        requested: osdRows.count > 0
      }
      screen: modelData
      visible: osdSurfaceTransition.presented
      color: "transparent"
      exclusiveZone: 0
      WlrLayershell.namespace: "quickshell:controlCenterOsd"
      WlrLayershell.layer: WlrLayer.Overlay
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      mask: Region {
        item: osdBox
      }

      Rectangle {
        id: osdBox
        width: 276
        height: root.osdVerticalPadding + osdRows.count * root.osdRowHeight + Math.max(0, osdRows.count - 1) * root.osdRowSpacing
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: parent.height * 0.26
        radius: 14
        color: Theme.surface
        border.color: Theme.borderSubtle
        border.width: 1
        opacity: osdSurfaceTransition.progress
        scale: 0.96 + osdSurfaceTransition.progress * 0.04
        transform: Translate {
          y: (1 - osdSurfaceTransition.progress) * 18
        }
        Behavior on height {
          MotionNumberAnimation {
            role: MotionNumberAnimation.Content
          }
        }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 12
          spacing: root.osdRowSpacing

          Repeater {
            model: osdRows
            delegate: OsdRow {
              required property var modelData
              Layout.fillWidth: true
              Layout.preferredHeight: root.osdRowHeight
              icon: root.osdIcon(modelData.kind)
              level: modelData.osdLevel
              label: modelData.displayText
              accent: root.osdAccent(modelData.kind)
            }
          }
        }
      }
    }
  }

  Variants {
    model: ShellConfig.screens
    PanelWindow {
      id: popupWindow
      required property var modelData
      NotificationPopupModel {
        id: popupRows
        model: notificationModel.popups
        outputName: String(popupWindow.modelData.name)
      }
      MotionTransition {
        id: popupSurfaceTransition
        requested: popupRepeater.count > 0
      }
      screen: modelData
      visible: popupSurfaceTransition.presented && !(root.open && root.screen === modelData)
      color: "transparent"
      exclusiveZone: 0
      WlrLayershell.namespace: "quickshell:notificationPopups"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: popupColumn.hovered ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

      Connections {
        target: root
        function onNotificationPopupActivateRequested(outputName) {
          if (popupWindow.visible && String(popupWindow.modelData.name) === outputName)
            popupColumn.activateOldest();
        }
      }

      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }

      // Keep the layer buffer stable when cards leave; resizing a blurred
      // surface can briefly resample every surviving card.
      mask: Region {
        item: popupColumn
      }

      NotificationPopupStack {
        id: popupColumn
        toasts: popupRepeater
        width: Math.min(notificationModel.notificationPopupWidth(String(popupWindow.modelData.name)), Math.max(1, Number(popupWindow.modelData?.width || 0) - 28))
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 14
        opacity: popupSurfaceTransition.progress
        transform: Translate {
          // Translate moves pixels without changing layout geometry.
          // qmllint disable Quick.layout-positioning
          x: (1 - popupSurfaceTransition.progress) * 32
          // qmllint enable Quick.layout-positioning
        }

        Repeater {
          id: popupRepeater
          model: popupRows
          delegate: NotificationPopupStack.Card {
            id: popupCard
            stack: popupColumn
            groupKey: notificationModel.notificationGroupKey(popupToast.notification)
            closing: popupToast.closing
            height: popupToast.height + popupLayers.implicitHeight
            onActivateDefault: popupToast.activateDefault()

            NotificationStackLayers {
              id: popupLayers
              anchors.top: popupToast.bottom
              width: parent.width
              count: popupCard.front && !popupCard.expanded ? popupCard.count : 1
              cornerRadius: popupToast.radius
              colors: Theme
              opacity: popupToast.opacity
            }

            NotificationToast {
              id: popupToast
              width: parent.width
              height: implicitHeight
              item: notificationModel.popupData(popupCard.popupId)
              groupSize: popupCard.front ? popupCard.count : 1
              paused: popupCard.expanded
              onDismiss: notificationModel.dismissNotification(popupCard.popupId)
              onHide: notificationModel.hidePopup(popupCard.popupId)
            }
          }
        }
      }
    }
  }

  Variants {
    id: focusEdges
    model: ShellConfig.barScreens
    PanelWindow {
      required property var modelData
      readonly property bool hovered: focusHover.containsMouse
      screen: modelData
      visible: root.focusMode
      color: "transparent"
      WlrLayershell.namespace: "quickshell:focusBar"
      WlrLayershell.layer: WlrLayer.Top
      exclusiveZone: 0
      implicitHeight: 8
      anchors {
        top: true
        left: true
        right: true
      }
      mask: Region {
        item: focusHitbox
      }

      Item {
        id: focusHitbox
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 8
      }

      MouseArea {
        id: focusHover
        anchors.fill: focusHitbox
        hoverEnabled: true
        onEntered: root.revealFocusBar()
      }

      Rectangle {
        id: focusEdge
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.focusBarOpen ? 2 : 4
        color: Theme.special
        opacity: root.focusBarOpen ? 0.35 : 0.8

        Behavior on height {
          MotionNumberAnimation {
            role: MotionNumberAnimation.FocusTravel
          }
        }
        Behavior on opacity {
          MotionNumberAnimation {
            role: MotionNumberAnimation.Feedback
          }
        }
      }
    }
  }

  Component {
    id: mainPage
    ColumnLayout {
      id: mainContent
      spacing: 10
      QuickControls {
        Layout.fillWidth: true
        controller: root
        audio: audioModel
        wifi: wifiModel
        inbox: notificationModel
        backlight: brightnessModel
        display: displayModel
        bluetooth: bluetoothModel
        colors: Theme
        compact: mainContent.height < 600
      }
      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.preferredHeight: 32
        Layout.minimumHeight: 32
        Layout.maximumHeight: 32
        spacing: 8
        Text {
          text: "Notifications"
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 15
          font.bold: true
        }
        Item {
          Layout.fillWidth: true
        }
        Text {
          visible: notificationModel.notifications.length > 0
          text: notificationModel.notifications.length
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
        }
        ShellButton {
          colors: Theme
          visible: notificationModel.notifications.length > 0
          label: "Clear all"
          flatAction: true
          onClicked: notificationModel.clearNotifications()
        }
      }
      RowLayout {
        visible: notificationModel.clearedNotifications.length > 0
        Layout.fillWidth: true
        Text {
          Layout.fillWidth: true
          text: notificationModel.clearedNotifications.length + " cleared"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
        }
        ShellButton {
          colors: Theme
          label: "Undo"
          flatAction: true
          onClicked: notificationModel.undoClearNotifications()
        }
      }
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 60
        ListView {
          id: historyList
          objectName: "notificationHistory"
          readonly property var historyRows: History.entries(notificationModel.notificationGroups(true).concat(notificationModel.notificationGroups(false)), notificationModel.expandedNotificationGroups)
          readonly property var rowsById: {
            const rows = Object.create(null);
            for (const row of historyRows)
              rows[row.item.id] = row;
            return rows;
          }
          anchors.fill: parent
          anchors.rightMargin: 6
          clip: true
          cacheBuffer: 0
          boundsBehavior: Flickable.StopAtBounds
          // History has no selected row. A new first row should not take
          // keyboard focus from a reply composer.
          currentIndex: -1
          model: ScriptModel {
            values: historyList.historyRows.map(row => row.item.id)
          }
          delegate: Item {
            id: historyRow
            required property var modelData
            readonly property var row: historyList.rowsById[modelData]
            width: historyList.width
            height: historyCard.implicitHeight + historyLayers.implicitHeight + (row?.last ? 10 : -1)

            NotificationStackLayers {
              id: historyLayers
              anchors.top: historyCard.bottom
              width: parent.width
              count: historyRow.row?.first && historyRow.row?.last ? historyRow.row.group.items.length : 1
              colors: Theme
            }

            NotificationItem {
              id: historyCard
              width: parent.width
              height: implicitHeight
              item: historyRow.row?.item ?? null
              group: historyRow.row?.group ?? {}
              firstInGroup: historyRow.row?.first ?? false
              lastInGroup: historyRow.row?.last ?? false
              onDismiss: notificationModel.dismissNotification(item.id)
            }
          }
          ScrollBar.vertical: ThemedScrollBar {
            visible: historyList.count > 0 && historyList.contentHeight > historyList.height
          }
        }
        Text {
          anchors.centerIn: parent
          visible: notificationModel.notifications.length === 0
          text: "No notifications"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
        }
      }
      SystemFooter {
        visible: Boolean(root.systemInfo?.available)
        Layout.fillWidth: true
        Layout.preferredHeight: implicitHeight
        colors: Theme
        info: root.systemInfo
      }
    }
  }

  Component {
    id: audioPage
    AudioPage { audio: audioModel }
  }

  Component {
    id: displayPage
    DisplayPage { displays: displayModel; inputIntent: mainInputIntent }
  }

  Component {
    id: bluetoothPage
    BluetoothPage { bluetooth: bluetoothModel }
  }

  Component {
    id: wifiPage
    WifiPage { wifi: wifiModel }
  }

  component ControlHeader: Item {
    id: header
    property string pageTitle
    property bool backVisible: false
    signal back
    function focusDefault() {
      (backVisible ? backButton : closeButton).forceActiveFocus(Qt.TabFocusReason);
    }
    implicitHeight: 36
    RowLayout {
      anchors.fill: parent
      spacing: 10
      IconButton {
        id: backButton
        visible: header.backVisible
        glyph: "back"
        tooltip: "Back to Control Center"
        flatAction: true
        onClicked: header.back()
      }
      Text {
        Layout.fillWidth: true
        text: header.pageTitle
        color: Theme.textPrimary
        font.family: Theme.uiFontFamily
        font.pixelSize: 20
        font.bold: true
        elide: Text.ElideRight
      }
      IconButton {
        id: closeButton
        glyph: "close"
        tooltip: "Close Control Center"
        onClicked: root.open = false
      }
    }
  }

  component StatusLabel: Text {
    property string glyph: ""
    property string label
    property bool active: false
    property color accent: Theme.accent
    text: label
    color: Theme.textSecondary
    font.family: Theme.uiFontFamily
    font.pixelSize: 10
  }

  component Bar: Rectangle {
    property real value: 0
    property color accent: Theme.accent
    implicitHeight: 8
    radius: 4
    color: Theme.surfaceMuted
    Rectangle {
      width: parent.width * root.clamp(parent.value, 0, 1)
      height: parent.height
      radius: parent.radius
      color: parent.accent

      Behavior on width {
        MotionNumberAnimation {
          role: MotionNumberAnimation.FocusTravel
        }
      }
      Behavior on color {
        MotionColorAnimation {
          role: MotionNumberAnimation.Content
        }
      }
    }
  }

  component OsdRow: RowLayout {
    id: osdRow
    property string icon: ""
    property real level: 0
    property string label: ""
    property color accent: Theme.accent
    spacing: 12

    ShellSymbol {
      symbol: osdRow.icon
      tint: osdRow.accent
      size: 17
      Layout.preferredWidth: 28
    }
    Bar {
      Layout.fillWidth: true
      value: osdRow.level
      accent: osdRow.accent
    }
    Text {
      text: osdRow.label
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: 12
      horizontalAlignment: Text.AlignRight
      Layout.preferredWidth: 38
    }
  }

  component NotificationVisual: Rectangle {
    id: notificationVisual
    property var notification
    property real visualSize: 28
    property string fallbackIcon: notificationModel.notificationIsCritical(notification) ? "" : ""
    property color accent: notificationModel.notificationIsCritical(notification) ? Theme.danger : Theme.info

    implicitWidth: visualSize
    implicitHeight: visualSize
    radius: Math.min(10, visualSize / 3)
    color: Qt.alpha(accent, 0.14)
    clip: true

    Image {
      id: notificationImage
      anchors.fill: parent
      anchors.margins: 3
      source: notificationModel.notificationVisualSource(notificationVisual.notification)
      sourceSize.width: Math.max(1, notificationVisual.visualSize - 6)
      sourceSize.height: Math.max(1, notificationVisual.visualSize - 6)
      fillMode: Image.PreserveAspectFit
      smooth: true
      asynchronous: true
      visible: status === Image.Ready
    }

    ShellSymbol {
      anchors.centerIn: parent
      visible: !notificationImage.visible
      symbol: notificationVisual.fallbackIcon
      tint: notificationVisual.accent
      size: Math.max(12, notificationVisual.visualSize * 0.7)
    }
  }

  component NotificationProgress: ColumnLayout {
    id: notificationProgress
    property var progressData: ({
        visible: false,
        value: 0,
        text: ""
      })

    Layout.fillWidth: true
    visible: Boolean(progressData?.visible)
    spacing: 4

    RowLayout {
      Layout.fillWidth: true
      Text {
        Layout.fillWidth: true
        text: "Progress"
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: 9
      }
      Text {
        text: notificationProgress.progressData?.text || ""
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 9
      }
    }

    Bar {
      Layout.fillWidth: true
      value: Number(notificationProgress.progressData?.value || 0)
      accent: Theme.info
    }
  }

  component NotificationInlineReply: RowLayout {
    id: inlineReply
    property var notification
    readonly property bool available: Boolean(notification?.hasInlineReply) && Boolean(notification?.sendInlineReply)

    function submit() {
      const message = replyField.text.trim();
      if (!available || message.length === 0)
        return;

      notificationModel.setNotificationReplyDraft(notification.id, "");
      notification.sendInlineReply(message);
      if (!notificationModel.notificationIsResident(notification))
        notification.dismiss();
    }

    Layout.fillWidth: true
    visible: available
    spacing: 7

    TextField {
      id: replyField
      Layout.fillWidth: true
      implicitHeight: 34
      text: notificationModel.notificationReplyDrafts[inlineReply.notification?.id] ?? ""
      placeholderText: String(inlineReply.notification?.inlineReplyPlaceholder || "Reply")
      color: Theme.textSecondary
      selectionColor: Theme.accent
      selectedTextColor: Theme.textOnAccent
      placeholderTextColor: Theme.textMuted
      font.family: Theme.uiFontFamily
      font.pixelSize: 11
      selectByMouse: true
      onTextEdited: notificationModel.setNotificationReplyDraft(inlineReply.notification?.id, text)
      onAccepted: inlineReply.submit()

      background: Rectangle {
        radius: 8
        color: Theme.surfaceMuted
        border.color: replyField.activeFocus ? Theme.accent : Theme.borderMuted
        border.width: 1
      }
    }

    ShellButton {
      colors: Theme
      label: "Send"
      maximumWidth: 82
      enabled: replyField.text.trim().length > 0
      onClicked: inlineReply.submit()
    }
  }

  component NotificationGroupBadge: Rectangle {
    id: badge
    property int count: 0
    property string chevron: ""
    property bool highlighted: false
    property bool focused: false
    readonly property color accent: highlighted ? Theme.special : Theme.info

    implicitWidth: badgeContents.implicitWidth + 14
    implicitHeight: 24
    radius: Theme.controlRadius
    color: Qt.alpha(accent, highlighted ? 0.18 : 0.10)
    border.color: focused ? Theme.accent : Qt.alpha(accent, 0.26)
    border.width: focused ? 2 : 1

    Row {
      id: badgeContents
      anchors.centerIn: parent
      spacing: 5

      ShellSymbol {
        anchors.verticalCenter: parent.verticalCenter
        symbol: "stack"
        size: 13
        tint: badge.accent
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: badge.count
        font.family: Theme.uiFontFamily
        font.pixelSize: 11
        font.bold: true
        color: Theme.textPrimary
      }
      ShellSymbol {
        anchors.verticalCenter: parent.verticalCenter
        visible: badge.chevron.length > 0
        symbol: badge.chevron
        size: 12
        tint: badge.accent
      }
    }
  }

  component NotificationActions: Flow {
    id: actionsFlow
    required property var actions
    required property var notification

    Layout.fillWidth: true
    visible: actions.length > 0
    spacing: notificationModel.notificationActionSpacing

    Repeater {
      model: actionsFlow.actions
      delegate: ShellButton {
        colors: Theme
        id: notificationAction
        required property var modelData
        flatAction: true
        implicitWidth: Math.min(actionsFlow.width, Math.max(notificationModel.notificationActionMinWidth, naturalWidth))
        implicitHeight: 40
        label: notificationModel.actionLabel(modelData)
        imageSource: notificationModel.notificationActionIconSource(actionsFlow.notification, modelData)
        tooltip: width < naturalWidth ? label : ""
        onClicked: notificationModel.invokeNotificationAction(modelData)

        background: Rectangle {
          color: notificationAction.visualFocus ? Theme.selectedBg
            : notificationAction.down ? Theme.bgHover
            : notificationAction.hovered ? Theme.surfaceHover : "transparent"

          Behavior on color {
            MotionColorAnimation { role: MotionNumberAnimation.Feedback }
          }
        }
      }
    }
  }

  component NotificationItem: Rectangle {
    id: notifRow
    property var item
    property var group: ({})
    property bool firstInGroup: true
    property bool lastInGroup: true
    readonly property bool expanded: notificationModel.notificationGroupExpanded(group?.key || "")
    readonly property string title: String(notification?.summary || "Notification")
    readonly property var notification: notificationModel.itemNotification(item)
    readonly property var actions: notificationModel.visibleNotificationActions(notification)
    readonly property string bodyText: notificationModel.sanitizeNotificationBody(notification?.body || "")
    readonly property bool hasBody: bodyText.length > 0 && bodyText !== "."
    readonly property var progressData: notificationModel.notificationProgress(notification)
    readonly property bool hasDefaultAction: notificationModel.defaultNotificationAction(notification) !== null
    activeFocusOnTab: hasDefaultAction
    Accessible.role: hasDefaultAction ? Accessible.Button : Accessible.StaticText
    Accessible.name: notificationModel.notificationAppName(notification) + ": " + (notification?.summary || "Notification")
    Accessible.onPressAction: notificationModel.invokeDefaultNotificationAction(notification)
    Keys.onSpacePressed: event => {
      event.accepted = hasDefaultAction;
      if (hasDefaultAction)
        notificationModel.invokeDefaultNotificationAction(notification);
    }
    Keys.onReturnPressed: event => {
      event.accepted = hasDefaultAction;
      if (hasDefaultAction)
        notificationModel.invokeDefaultNotificationAction(notification);
    }
    signal dismiss
    implicitHeight: notifColumn.implicitHeight + (firstInGroup ? 22 : 16)
    radius: Theme.groupRadius
    topLeftRadius: firstInGroup ? radius : 0
    topRightRadius: topLeftRadius
    bottomLeftRadius: lastInGroup ? radius : 0
    bottomRightRadius: bottomLeftRadius
    color: firstInGroup ? Theme.surfaceRaised : Theme.surfaceSoft
    border.color: activeFocus ? Theme.accent : Theme.borderMuted
    border.width: activeFocus ? 2 : 1

    MouseArea {
      anchors.fill: parent
      enabled: notifRow.hasDefaultAction
      hoverEnabled: enabled
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: notificationModel.invokeDefaultNotificationAction(notifRow.notification)
    }

    ColumnLayout {
      id: notifColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 12
      anchors.topMargin: notifRow.firstInGroup ? 10 : 7
      spacing: notifRow.firstInGroup ? 6 : 3
      RowLayout {
        Layout.fillWidth: true
        spacing: 8
        NotificationVisual {
          visible: notifRow.firstInGroup
          notification: notifRow.notification
          visualSize: 24
        }
        Text {
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          text: notifRow.firstInGroup ? notificationModel.notificationAppName(notifRow.notification) : notifRow.title
          textFormat: Text.PlainText
          color: notifRow.firstInGroup ? Theme.textMuted : Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: notifRow.firstInGroup ? 11 : 13
          font.bold: true
          wrapMode: notifRow.firstInGroup ? Text.NoWrap : Text.WrapAtWordBoundaryOrAnywhere
          elide: Text.ElideRight
        }
        Text {
          text: notificationModel.relativeNotificationTime(notifRow.item?.time || 0)
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
        }
        ShellButtonBase {
          id: groupButton
          visible: notifRow.firstInGroup && (notifRow.group?.items?.length || 0) > 1
          padding: 0
          focusPolicy: Qt.StrongFocus
          hoverEnabled: true
          Accessible.name: (notifRow.expanded ? "Collapse " : "Expand ") + (notifRow.group?.items?.length || 0) + " notifications from " + notificationModel.notificationAppName(notifRow.notification)
          background: null
          contentItem: NotificationGroupBadge {
            count: notifRow.group?.items?.length || 0
            chevron: notifRow.expanded ? "up" : "down"
            highlighted: notifRow.expanded || groupButton.hovered || groupButton.visualFocus
            focused: groupButton.visualFocus
          }
          HoverHandler { cursorShape: Qt.PointingHandCursor }
          onClicked: notificationModel.toggleNotificationGroup(notifRow.group.key)
        }
        IconButton {
          glyph: "close"
          tooltip: "Dismiss notification"
          flatAction: true
          implicitWidth: notifRow.firstInGroup ? 30 : 26
          implicitHeight: implicitWidth
          onClicked: notifRow.dismiss()
        }
      }
      Text {
        Layout.fillWidth: true
        visible: notifRow.firstInGroup
        text: notifRow.title
        textFormat: Text.PlainText
        color: Theme.textPrimary
        font.family: Theme.uiFontFamily
        font.pixelSize: 13
        font.bold: true
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
      }
      Text {
        Layout.fillWidth: true
        visible: notifRow.hasBody
        text: notifRow.bodyText
        textFormat: Text.StyledText
        linkColor: Theme.accent
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 12
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        onLinkActivated: function (link) {
          notificationModel.openNotificationLink(link);
        }
      }
      NotificationProgress {
        progressData: notifRow.progressData
      }
      NotificationInlineReply {
        notification: notifRow.notification
      }
      NotificationActions {
        actions: notifRow.actions
        notification: notifRow.notification
      }
    }
  }

  component NotificationToast: Rectangle {
    id: toast
    property var item
    property int groupSize: 1
    property bool paused: false
    readonly property var notification: notificationModel.itemNotification(item)
    readonly property var actions: notificationModel.visibleNotificationActions(notification)
    readonly property string bodyText: notificationModel.sanitizeNotificationBody(notification?.body || "")
    readonly property bool hasBody: bodyText.length > 0 && bodyText !== "."
    readonly property var progressData: notificationModel.notificationProgress(notification)
    readonly property bool persistent: notificationModel.notificationPopupPersistent(notification)
    readonly property bool hasDefaultAction: notificationModel.defaultNotificationAction(notification) !== null
    property bool closing: false
    property bool dismissOnClose: false
    signal dismiss
    signal hide
    implicitHeight: Math.max(86, toastColumn.implicitHeight + toastColumn.anchors.margins + toastColumn.anchors.bottomMargin)
    radius: 12
    color: Theme.surface
    border.color: Theme.borderSubtle
    border.width: 1
    opacity: 0
    x: 24
    scale: 0.96
    transformOrigin: Item.TopRight

    function activateDefault() {
      const action = notificationModel.defaultNotificationAction(notification);
      if (closing || !action)
        return;
      // Mark it first: action invocation may synchronously remove the toast.
      close(true);
      notificationModel.invokeNotificationAction(action);
    }

    function close(removeNotification) {
      if (closing)
        return;
      closing = true;
      dismissOnClose = removeNotification;
      lifetime.stop();
      hideAnim.start();
    }

    function syncLifetimePause() {
      if (closing)
        return;
      if (paused) {
        lifetime.pause();
      } else if (lifetime.hovered) {
        lifetime.resume();
        if (item?.id !== undefined)
          notificationModel.patchPopup(item.id, {pausedMs: lifetime.pausedMs});
      }
    }

    onPausedChanged: syncLifetimePause()

    Component.onCompleted: {
      lifetime.start(Number(item?.popupTime || Date.now()), Number(item?.pausedMs || 0));
      syncLifetimePause();
      showAnim.start();
    }

    Connections {
      target: toast.notification
      function onExpireTimeoutChanged() {
        lifetime.restart(true);
      }
      function onAppNameChanged() {
        lifetime.restart(true);
      }
      function onAppIconChanged() {
        lifetime.restart(true);
      }
      function onSummaryChanged() {
        lifetime.restart(true);
      }
      function onBodyChanged() {
        lifetime.restart(true);
      }
      function onActionsChanged() {
        lifetime.restart(true);
      }
      function onImageChanged() {
        lifetime.restart(true);
      }
      function onHasInlineReplyChanged() {
        lifetime.restart(true);
      }
      function onHintsChanged() {
        lifetime.restart(true);
      }
    }

    Connections {
      target: root
      function onNotificationPopupsCloseRequested(outputName) {
        if (String(toast.item?.outputName || "") === outputName)
          toast.close(false);
      }
    }

    ParallelAnimation {
      id: showAnim
      MotionNumberAnimation {
        target: toast
        property: "opacity"
        from: 0
        to: 1
        role: MotionNumberAnimation.Content
      }
      MotionNumberAnimation {
        target: toast
        property: "x"
        from: 32
        to: 0
        role: MotionNumberAnimation.Content
      }
      MotionNumberAnimation {
        target: toast
        property: "scale"
        from: 0.96
        to: 1
        role: MotionNumberAnimation.Content
      }
    }

    ParallelAnimation {
      id: hideAnim
      MotionNumberAnimation {
        target: toast
        property: "opacity"
        to: 0
        role: MotionNumberAnimation.SurfaceExit
      }
      MotionNumberAnimation {
        target: toast
        property: "x"
        to: 40
        role: MotionNumberAnimation.SurfaceExit
      }
      MotionNumberAnimation {
        target: toast
        property: "scale"
        to: 0.97
        role: MotionNumberAnimation.SurfaceExit
      }
      onFinished: {
        if (toast.dismissOnClose)
          toast.dismiss();
        else
          toast.hide();
      }
    }

    MouseArea {
      anchors.fill: parent
      enabled: toast.hasDefaultAction
      hoverEnabled: enabled
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: toast.activateDefault()
    }

    ColumnLayout {
      id: toastColumn
      anchors.fill: parent
      anchors.margins: 13
      anchors.bottomMargin: 16
      spacing: 8

      RowLayout {
        Layout.fillWidth: true
        spacing: 9
        NotificationVisual {
          notification: toast.notification
          visualSize: 34
          Layout.preferredWidth: 34
          Layout.preferredHeight: 34
        }
        ColumnLayout {
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: notificationModel.notificationAppName(toast.notification)
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: toast.notification?.summary || ""
            textFormat: Text.PlainText
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 14
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            maximumLineCount: 2
            elide: Text.ElideRight
          }
        }
        NotificationGroupBadge {
          visible: toast.groupSize > 1
          count: toast.groupSize
          highlighted: toast.paused
          Layout.preferredWidth: implicitWidth
          Layout.preferredHeight: implicitHeight
        }
        IconButton {
          glyph: "close"
          tooltip: "Dismiss notification"
          onClicked: toast.close(true)
        }
      }

      Text {
        Layout.fillWidth: true
        visible: toast.hasBody
        text: toast.bodyText
        textFormat: Text.StyledText
        linkColor: Theme.accent
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 13
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        maximumLineCount: 3
        elide: Text.ElideRight
        onLinkActivated: function (link) {
          notificationModel.openNotificationLink(link);
        }
      }

      NotificationProgress {
        progressData: toast.progressData
      }

      NotificationInlineReply {
        notification: toast.notification
      }

      NotificationActions {
        actions: toast.actions
        notification: toast.notification
      }
    }

    ToastLifetimeBar {
      id: lifetime
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.leftMargin: 12
      anchors.rightMargin: 12
      anchors.bottomMargin: 7
      duration: notificationModel.notificationPopupDuration(toast.notification)
      persistent: toast.persistent
      trackColor: Theme.surfaceMuted
      accentColor: Theme.info
      hoverAccentColor: Theme.special
      onExpired: {
        if (toast.item?.id !== undefined)
          toast.close(false);
      }
    }

  }

}
