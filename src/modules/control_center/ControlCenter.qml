pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import "../common"
import "../common/AudioStatus.js" as AudioStatus
import "NotificationHistory.js" as History
import "AudioCommands.js" as AudioCommands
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

  WifiModel {
    id: wifi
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
  readonly property bool wifiEnabled: wifi.enabled
  readonly property bool wifiConnected: wifi.connected
  readonly property string wifiSsid: wifi.ssid
  readonly property var wifiNetworks: wifi.networks
  property string wifiError: ""
  property string pendingSsid: ""
  property string pendingPassword: ""
  property string connectionTargetSsid: ""
  readonly property bool wifiBusy: wifi.busy
  readonly property bool wifiToggleAvailable: wifi.backendAvailable && wifi.hardwareEnabled && wifi.device !== null && !wifiBusy
  property bool volumeReady: false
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
        icon: AudioStatus.icon(root.sink?.audio),
        accent: AudioStatus.accent(root.sink?.audio, Theme)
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
  property bool outputExpanded: false
  property bool inputExpanded: false

  property var sink: Pipewire.defaultAudioSink
  property var source: Pipewire.defaultAudioSource
  readonly property bool audioDetailsActive: open && page === "audio"
  readonly property var audioNodes: audioDetailsActive ? Pipewire.nodes.values : []
  readonly property var outputDevices: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.ready && !node.isStream && node.isSink);
  })
  readonly property var inputDevices: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.ready && !node.isStream && !node.isSink);
  })
  readonly property var appStreams: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.isStream);
  })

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

  function deviceName(node) {
    return node?.nickname || node?.description || node?.name || "Device";
  }

  function streamProperty(node, name) {
    return String(node?.properties?.[name] || "").trim();
  }

  function sameStreamLabel(left, right) {
    return left.localeCompare(right, undefined, {
      sensitivity: "accent"
    }) === 0;
  }

  function streamApplicationName(node) {
    return streamProperty(node, "application.name") || node?.description || node?.name || "App";
  }

  function streamName(node) {
    const application = streamApplicationName(node);
    const media = streamProperty(node, "media.name");
    return media && !sameStreamLabel(media, application) ? media : application;
  }

  function streamDirection(node) {
    const mediaClass = streamProperty(node, "media.class");
    if (mediaClass === "Stream/Input/Audio")
      return "Recording";
    if (mediaClass === "Stream/Output/Audio")
      return "Playback";
    return "Audio";
  }

  function streamSubtitle(node) {
    const application = streamApplicationName(node);
    const title = streamName(node);
    const role = streamProperty(node, "media.role");
    const details = [];
    if (!sameStreamLabel(application, title))
      details.push(application);
    details.push(streamDirection(node));
    if (role && !details.some(function (detail) {
      return sameStreamLabel(detail, role);
    }))
      details.push(role);
    return details.join(" · ");
  }

  function streamIcon(node) {
    return streamProperty(node, "media.class") === "Stream/Input/Audio" ? "" : "󰎆";
  }

  function streamAccent(node) {
    return streamProperty(node, "media.class") === "Stream/Input/Audio" ? Theme.special : Theme.info;
  }

  function wifiSummaryText() {
    if (!wifi.backendAvailable || !wifi.hardwareEnabled || !wifi.device)
      return "Unavailable";
    if (!wifiEnabled)
      return "Off";
    if (wifi.connecting)
      return wifi.changingNetwork?.name ? "Joining " + wifi.changingNetwork.name : "Connecting";
    if (wifi.disconnecting)
      return "Disconnecting";
    if (wifiConnected)
      return wifiSsid.length > 0 ? wifiSsid : "Connected";
    return "On · no network";
  }

  function wifiAdapterAvailable() {
    return wifiEnabled && wifi.adapterAvailable;
  }

  function wifiHeaderTitle() {
    if (wifiConnected && wifiSsid.length > 0)
      return wifiSsid;
    return "Wi-Fi";
  }

  function wifiHeaderSubtitle() {
    if (!wifi.backendAvailable)
      return "NetworkManager is unavailable";
    if (!wifi.hardwareEnabled || !wifi.device)
      return "No wireless adapter is available";
    if (!wifiEnabled)
      return "Wireless is disabled";
    if (wifi.connecting)
      return wifi.changingNetwork?.name ? "Connecting to " + wifi.changingNetwork.name + "…" : "Connecting…";
    if (wifi.disconnecting)
      return "Disconnecting…";
    if (wifiConnected)
      return "Connected · " + wifi.signal + "% signal";
    return "On · choose a network below";
  }

  function wifiSignal(network) {
    return Math.round(Number(network?.signalStrength || 0) * 100);
  }

  function wifiNetworkNeedsPsk(network) {
    return network?.security === WifiSecurityType.WpaPsk || network?.security === WifiSecurityType.Wpa2Psk || network?.security === WifiSecurityType.Sae;
  }

  function wifiNetworkSecurity(network) {
    if (network?.security === WifiSecurityType.Open)
      return "Open network";
    if (network?.security === WifiSecurityType.Owe)
      return "Enhanced open";
    if (network?.security === WifiSecurityType.Unknown)
      return "Security unknown";
    return "Secured";
  }

  function wifiNetworkDescription(network) {
    const signal = wifiSignal(network);
    if (network?.connected)
      return "Connected · " + signal + "% signal";

    const access = wifiNetworkSecurity(network);
    if (network?.known)
      return "Saved · " + access + " · " + signal + "%";
    return access + " · " + signal + "%";
  }

  function wifiNetworkAction(network) {
    if (network?.state === ConnectionState.Connecting)
      return "Connecting…";
    if (network?.state === ConnectionState.Disconnecting)
      return "Disconnecting…";
    if (network?.connected)
      return "Disconnect";
    return network?.known ? "Connect" : "Join";
  }

  function handleWifiConnectionFailure(network, reason) {
    if (reason === ConnectionFailReason.NoSecrets && wifiNetworkNeedsPsk(network)) {
      const failedSsid = String(network?.name || "");
      if (failedSsid !== connectionTargetSsid)
        return;
      requestWifiPassword(network);
      wifiError = "A password is required for " + pendingSsid;
      return;
    }

    if (reason === ConnectionFailReason.WifiAuthTimeout || reason === ConnectionFailReason.WifiClientFailed) {
      wifiError = "Authentication failed for " + String(network?.name || "this network");
    } else if (reason === ConnectionFailReason.WifiNetworkLost) {
      wifiError = "The network disappeared while connecting";
    } else {
      wifiError = "Could not connect to " + String(network?.name || "this network");
    }
  }

  function setNodeVolume(node, value) {
    AudioCommands.setVolume(node, clamp(value, 0, 1.5), true);
  }

  function toggleNodeMute(node) {
    if (node?.ready && node?.audio)
      node.audio.muted = !node.audio.muted;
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
      scanWifi();
  }

  function refreshSystemInfo() {
    if (systemStatusProc.running) {
      systemStatusProc.refreshPending = true;
      return;
    }
    systemStatusProc.refreshPending = false;
    systemStatusProc.exec(Backend.command(backend, ["system", "status-json"]));
  }

  function connectWifi(network, password) {
    if (!network || network.stateChanging || !wifiEnabled)
      return;
    wifiError = "";
    connectionTargetSsid = String(network.name || "");
    wifi.connectNetwork(network, password || "");
  }

  function requestWifiPassword(network) {
    const ssid = String(network?.name || "");
    if (pendingSsid !== ssid)
      pendingPassword = "";
    pendingSsid = ssid;
    connectionTargetSsid = ssid;
  }

  function disconnectWifi(network) {
    if (!network || network.stateChanging || !network.connected)
      return;
    wifiError = "";
    pendingSsid = "";
    pendingPassword = "";
    connectionTargetSsid = "";
    wifi.disconnectNetwork(network);
  }

  function toggleWifi() {
    if (!wifi.backendAvailable || !wifi.hardwareEnabled)
      return;
    wifiError = "";
    pendingSsid = "";
    pendingPassword = "";
    connectionTargetSsid = "";
    wifi.setEnabled(!wifiEnabled);
  }

  function scanWifi() {
    if (!wifiAdapterAvailable())
      return;
    wifiError = "";
    wifi.requestScan();
  }

  onPageChanged: {
    if (page !== "wifi") {
      pendingSsid = "";
      pendingPassword = "";
      connectionTargetSsid = "";
    }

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
    } else {
      if (taskHost)
        taskHost.releaseTask(root);
      pendingSsid = "";
      pendingPassword = "";
      connectionTargetSsid = "";
    }
    if (open)
      revealFocusBar();
  }

  Timer {
    id: osdSweepTimer
    onTriggered: root.sweepOsd()
  }

  Timer {
    interval: 600
    running: true
    onTriggered: volumeReady = true
  }

  // CLI inspection temporarily tracks all nodes without keeping the hidden mixer active.
  Timer { id: audioInspection; interval: 5000 }
  PwObjectTracker {
    objects: audioDetailsActive || audioInspection.running ? Pipewire.nodes.values : [sink, source]
  }

  IpcHandler {
    target: "audio"
    function status(): string {
      audioInspection.restart();
      return JSON.stringify(AudioCommands.snapshot(Pipewire));
    }
    function command(action: string, target: string, value: string): string {
      audioInspection.restart();
      return JSON.stringify(AudioCommands.command(Pipewire, action, target, value));
    }
  }

  IpcHandler {
    target: "wifi"
    function status(): string { return JSON.stringify(wifi.snapshot()); }
    function command(action: string, network: string): string {
      return JSON.stringify(wifi.command(action, network));
    }
  }

  Connections {
    target: sink?.audio ?? null
    function onVolumeChanged() {
      if (volumeReady)
        showOsd("volume", sink.audio.volume || 0);
    }
    function onMutedChanged() {
      if (volumeReady)
        showOsd("volume", sink?.audio?.muted ? 0 : (sink?.audio?.volume || 0));
    }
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
        ActionButton {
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
        ActionButton {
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
    Flickable {
      id: audioScroll
      clip: true
      contentWidth: width
      contentHeight: audioContent.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ThemedScrollBar {}
      ColumnLayout {
        id: audioContent
        width: audioScroll.width
        spacing: 16
        ShellGroup {
          Layout.fillWidth: true
          colors: Theme
          implicitHeight: audioMixer.implicitHeight + 24
          ColumnLayout {
            id: audioMixer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8
            AudioDeviceSection {
              title: "Output"
              icon: AudioStatus.icon(root.sink?.audio)
              current: root.sink
              devices: root.outputDevices
              expanded: root.outputExpanded
              showDivider: false
              accent: Theme.info
              onToggleExpanded: root.outputExpanded = !root.outputExpanded
              onVolumeChanged: value => root.setNodeVolume(root.sink, value)
              onToggleMute: root.toggleNodeMute(root.sink)
              onChoose: node => {
                Pipewire.preferredDefaultAudioSink = node;
                root.outputExpanded = false;
              }
            }
            AudioDeviceSection {
              title: "Input"
              icon: AudioStatus.icon(root.source?.audio, true)
              current: root.source
              devices: root.inputDevices
              expanded: root.inputExpanded
              accent: Theme.special
              onToggleExpanded: root.inputExpanded = !root.inputExpanded
              onVolumeChanged: value => root.setNodeVolume(root.source, value)
              onToggleMute: root.toggleNodeMute(root.source)
              onChoose: node => {
                Pipewire.preferredDefaultAudioSource = node;
                root.inputExpanded = false;
              }
            }
          }
        }
        Section {
          title: "Applications"
          visible: root.appStreams.length > 0
        }
        Repeater {
          model: root.appStreams
          delegate: StreamVolumeRow {
            required property var modelData
            required property int index
            node: modelData
            showDivider: index > 0
          }
        }
        Text {
          visible: root.appStreams.length === 0
          Layout.fillWidth: true
          text: "No applications are playing or recording audio"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
          wrapMode: Text.Wrap
        }
      }
    }
  }

  Component {
    id: displayPage
    Flickable {
      id: displayScroll
      clip: true
      contentWidth: width
      contentHeight: displayContent.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ThemedScrollBar {
        parent: displayScroll.parent
        visible: displayScroll.visible
        anchors.top: displayScroll.top
        anchors.left: displayScroll.right
        anchors.leftMargin: 7
        anchors.bottom: displayScroll.bottom
      }

      ColumnLayout {
        id: displayContent
        width: displayScroll.width
        spacing: 12

        Rectangle {
          Layout.fillWidth: true
          implicitHeight: 68
          visible: displayModel.displayPendingToken.length > 0
          radius: 9
          color: Qt.alpha(Theme.warning, 0.12)
          border.color: Qt.alpha(Theme.warning, 0.56)
          border.width: 1

          RowLayout {
            id: displayConfirmContent
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            ShellSymbol {
              symbol: "󰍹"
              tint: Theme.warning
              size: 18
              Layout.preferredWidth: 24
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: 2
              Text {
                Layout.fillWidth: true
                text: "Testing this layout"
                color: Theme.textPrimary
                font.family: Theme.uiFontFamily
                font.pixelSize: 12
                font.bold: true
              }
              Text {
                Layout.fillWidth: true
                text: "Reverting in " + displayModel.displayConfirmSeconds + " seconds"
                color: Theme.textSecondary
                font.family: Theme.uiFontFamily
                font.pixelSize: 11
              }
            }

            ActionButton {
              label: "Revert"
              enabled: displayModel.displayOperation.length === 0
              onClicked: displayModel.revertDisplayLayout()
            }
            ActionButton {
              label: "Keep"
              active: true
              enabled: displayModel.displayOperation.length === 0
              onClicked: displayModel.keepDisplayLayout()
            }
          }
        }

        Text {
          Layout.fillWidth: true
          visible: displayModel.displayError.length > 0
          text: displayModel.displayError
          color: Theme.danger
          font.family: Theme.uiFontFamily
          font.pixelSize: 11
          wrapMode: Text.Wrap
        }

        Item {
          Layout.fillWidth: true
          implicitHeight: displayEditor.implicitHeight

          ColumnLayout {
            id: displayEditor
            width: parent.width
            spacing: 12
            opacity: displayModel.displayEditorLocked ? 0.34 : 1
            enabled: !displayModel.displayEditorLocked

            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              Text {
                Layout.fillWidth: true
                text: "Arrangement"
                color: Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: 12
                font.bold: true
              }

              IconButton {
                glyph: ""
                onClicked: displayModel.refreshDisplays()
              }
            }

            Text {
              Layout.fillWidth: true
              visible: !displayModel.displaysReady
              text: "Detecting displays…"
              color: Theme.textSecondary
              font.family: Theme.uiFontFamily
              font.pixelSize: 11
            }

            Text {
              Layout.fillWidth: true
              visible: displayModel.displaysReady && displayModel.displays.length === 0
              text: "No connected displays"
              color: Theme.textSecondary
              font.family: Theme.uiFontFamily
              font.pixelSize: 11
            }

            DisplayArrangement {
              colors: Theme
              draft: displayModel.displayDraft
              Layout.fillWidth: true
              visible: displayModel.displays.length > 0
              outputs: displayModel.displays
              selectedName: displayModel.displaySelected
              onSelected: function (name) {
                displayModel.displaySelected = name;
              }
              onMoved: function (name, x, y) {
                displayModel.moveDisplayDraft(name, x, y);
              }
            }

            Section {
              title: "Layout"
              visible: displayModel.displays.length > 1

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 36
                radius: 8
                clip: true
                color: Theme.surfaceMuted
                border.color: Theme.borderSubtle
                border.width: 1

                RowLayout {
                  anchors.fill: parent
                  spacing: 0

                  Repeater {
                    model: [
                      {
                        id: "extend",
                        label: "Extend",
                        available: true
                      },
                      {
                        id: "duplicate",
                        label: "Duplicate",
                        available: displayModel.displays.length > 1
                      },
                      {
                        id: "internal",
                        label: "Internal",
                        available: displayModel.displays.some(function (output) {
                          return Boolean(output.internal);
                        })
                      },
                      {
                        id: "external",
                        label: "External",
                        available: displayModel.displays.some(function (output) {
                          return !output.internal;
                        })
                      }
                    ]

                    delegate: ActionButton {
                      required property var modelData
                      Layout.fillWidth: true
                      Layout.fillHeight: true
                      enabled: Boolean(modelData.available)
                      label: modelData.label
                      active: displayModel.displayCurrentPreset() === modelData.id
                      checkable: true
                      checked: active
                      Accessible.role: Accessible.RadioButton
                      onClicked: displayModel.applyDisplayPreset(modelData.id)
                    }
                  }
                }
              }
            }

            DisplayOutputInspector {
              Layout.fillWidth: true
              visible: displayModel.selectedDisplayOutput() !== null
              output: displayModel.selectedDisplayOutput()
            }

            RowLayout {
              Layout.fillWidth: true
              spacing: 8

              ActionButton {
                visible: displayModel.displayProfileAvailable
                label: "Reset layout"
                onClicked: displayModel.resetDisplayProfiles()
              }
              Item {
                Layout.fillWidth: true
              }

              ActionButton {
                label: "Test changes"
                active: true
                enabled: displayModel.displays.length > 0 && displayModel.displayHasChanges
                onClicked: displayModel.applyDisplayPreset("custom")
              }
            }
          }

          Rectangle {
            anchors.fill: parent
            visible: displayModel.displayEditorLocked
            z: 3
            color: "transparent"

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.ForbiddenCursor
            }
          }
        }
      }
    }
  }

  Component {
    id: wifiPage
    ColumnLayout {
      spacing: 14
      RowLayout {
        Layout.fillWidth: true
        implicitHeight: 48
        spacing: 12
        ShellSymbol {
          symbol: "wifi"
          tint: root.wifiEnabled ? Theme.info : Theme.textMuted
          size: 24
          Layout.preferredWidth: 24
          Layout.preferredHeight: 24
          Layout.alignment: Qt.AlignVCenter
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 3
          Text {
            text: root.wifiEnabled ? "On" : "Off"
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 14
            font.bold: true
          }
          Text {
            Layout.fillWidth: true
            text: root.wifiConnected ? "Connected to " + root.wifiHeaderTitle() : root.wifiHeaderSubtitle()
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
        RadioSwitch {
          Accessible.name: "Wi-Fi radio"
          checked: root.wifiEnabled
          accent: Theme.info
          enabled: root.wifiToggleAvailable
          onClicked: root.toggleWifi()
        }
      }
      Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.borderMuted
      }
      ConnectivityError {
        Layout.fillWidth: true
        visible: root.wifiError.length > 0
        message: root.wifiError
        onDismiss: root.wifiError = ""
      }
      RowLayout {
        Layout.fillWidth: true
        visible: root.wifiAdapterAvailable()
        Text {
          text: "Networks"
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          font.bold: true
        }
        Item {
          Layout.fillWidth: true
        }
        Text {
          text: root.wifiNetworks.length + " available"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
        }
        IconButton {
          glyph: "refresh"
          tooltip: "Refresh Wi-Fi networks"
          flatAction: true
          enabled: !root.wifiBusy
          onClicked: root.scanWifi()
        }
      }
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Flickable {
          id: wifiScroll
          anchors.fill: parent
          visible: root.wifiAdapterAvailable() && root.wifiNetworks.length > 0
          clip: true
          contentWidth: width
          contentHeight: wifiContent.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ThemedScrollBar {}
          ColumnLayout {
            id: wifiContent
            width: wifiScroll.width - 6
            spacing: 0
            Repeater {
              model: root.wifiNetworks
              delegate: WifiNetworkRow {
                required property var modelData
                network: modelData
              }
            }
          }
        }
        ConnectivityEmpty {
          anchors.centerIn: parent
          width: Math.min(parent.width - 32, 310)
          visible: !wifiScroll.visible
          glyph: "wifi"
          accent: Theme.info
          title: !wifi.backendAvailable ? "Network service unavailable" : !wifi.hardwareEnabled || !wifi.device ? "Wi-Fi is unavailable" : !root.wifiEnabled ? "Wi-Fi is off" : "No nearby networks"
          message: !wifi.backendAvailable ? "NetworkManager did not provide a networking backend." : !wifi.hardwareEnabled || !wifi.device ? "No wireless adapter is ready." : !root.wifiEnabled ? "Turn it on to discover nearby networks." : "Refresh to look for nearby networks."
          showAction: wifi.backendAvailable && wifi.hardwareEnabled && wifi.device !== null
          actionLabel: root.wifiEnabled ? "Refresh scan" : "Turn on Wi-Fi"
          actionGlyph: root.wifiEnabled ? "refresh" : "wifi"
          actionEnabled: !root.wifiBusy
          onTriggered: root.wifiEnabled ? root.scanWifi() : root.toggleWifi()
        }
      }
    }
  }

  Component {
    id: bluetoothPage
    ColumnLayout {
      spacing: 14
      RowLayout {
        Layout.fillWidth: true
        implicitHeight: 48
        spacing: 12
        ShellSymbol {
          symbol: "bluetooth"
          tint: bluetoothModel.bluetoothEnabled ? Theme.special : Theme.textMuted
          size: 24
          Layout.preferredWidth: 24
          Layout.preferredHeight: 24
          Layout.alignment: Qt.AlignVCenter
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 3
          Text {
            text: !bluetoothModel.bluetoothAvailable ? "Unavailable" : bluetoothModel.bluetoothEnabled ? "On" : "Off"
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 14
            font.bold: true
          }
          Text {
            Layout.fillWidth: true
            text: bluetoothModel.bluetoothHeaderSubtitle()
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
        RadioSwitch {
          Accessible.name: "Bluetooth radio"
          checked: bluetoothModel.bluetoothEnabled
          busy: bluetoothModel.bluetoothOperation === "enable" || bluetoothModel.bluetoothOperation === "disable"
          accent: Theme.special
          enabled: bluetoothModel.bluetoothAvailable && !bluetoothModel.bluetoothBusy
          onClicked: bluetoothModel.toggleBluetooth()
        }
      }
      Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.borderMuted
      }
      ConnectivityError {
        Layout.fillWidth: true
        visible: bluetoothModel.bluetoothError.length > 0
        message: bluetoothModel.bluetoothError
        onDismiss: bluetoothModel.bluetoothError = ""
      }
      RowLayout {
        Layout.fillWidth: true
        visible: bluetoothModel.bluetoothEnabled && bluetoothModel.bluetoothAvailable
        spacing: 8
        ShellSymbol {
          symbol: bluetoothModel.bluetoothDiscoverable ? "eye" : "eye-off"
          tint: Theme.special
          size: 16
        }
        Text {
          Layout.fillWidth: true
          text: bluetoothModel.bluetoothDiscoverable ? "Visible to nearby devices while this page is open" : "Paired devices can still reconnect"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 11
          wrapMode: Text.WordWrap
        }
        IconButton {
          glyph: "refresh"
          tooltip: "Restart Bluetooth discovery"
          flatAction: true
          accent: Theme.special
          enabled: bluetoothModel.bluetoothSessionActive && !bluetoothModel.bluetoothBusy
          onClicked: bluetoothModel.restartBluetoothDiscovery()
        }
      }
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Flickable {
          id: bluetoothScroll
          anchors.fill: parent
          visible: bluetoothModel.bluetoothEnabled && bluetoothModel.bluetoothAvailable && bluetoothModel.bluetoothDevices.length > 0
          clip: true
          contentWidth: width
          contentHeight: bluetoothContent.implicitHeight
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ThemedScrollBar {}
          ColumnLayout {
            id: bluetoothContent
            width: bluetoothScroll.width - 6
            spacing: 0
            Text {
              Layout.fillWidth: true
              Layout.topMargin: 4
              Layout.bottomMargin: 6
              visible: bluetoothModel.bluetoothPairedDevices().length > 0
              text: "My devices"
              color: Theme.textPrimary
              font.family: Theme.uiFontFamily
              font.pixelSize: 13
              font.bold: true
            }
            Repeater {
              model: bluetoothModel.bluetoothPairedDevices()
              delegate: BluetoothDeviceRow {
                required property var modelData
                device: modelData
              }
            }
            Text {
              Layout.fillWidth: true
              Layout.topMargin: bluetoothModel.bluetoothPairedDevices().length > 0 ? 20 : 4
              Layout.bottomMargin: 6
              visible: bluetoothModel.bluetoothNearbyDevices().length > 0
              text: "Nearby devices"
              color: Theme.textPrimary
              font.family: Theme.uiFontFamily
              font.pixelSize: 13
              font.bold: true
            }
            Repeater {
              model: bluetoothModel.bluetoothNearbyDevices()
              delegate: BluetoothDeviceRow {
                required property var modelData
                device: modelData
              }
            }
          }
        }
        ConnectivityEmpty {
          anchors.centerIn: parent
          width: Math.min(parent.width - 32, 310)
          visible: !bluetoothScroll.visible
          glyph: "bluetooth"
          accent: Theme.special
          title: !bluetoothModel.bluetoothAvailable ? "Bluetooth is unavailable" : !bluetoothModel.bluetoothEnabled ? "Bluetooth is off" : "No devices found"
          message: !bluetoothModel.bluetoothAvailable ? "No controller is ready on this system." : !bluetoothModel.bluetoothEnabled ? "Turn it on to reconnect paired devices or add a new one." : "Put the accessory in pairing mode. It will appear here automatically."
          showAction: bluetoothModel.bluetoothAvailable
          actionLabel: bluetoothModel.bluetoothEnabled ? "Scan again" : "Turn on Bluetooth"
          actionGlyph: bluetoothModel.bluetoothEnabled ? "refresh" : "bluetooth"
          actionEnabled: !bluetoothModel.bluetoothBusy
          onTriggered: bluetoothModel.bluetoothEnabled ? bluetoothModel.restartBluetoothDiscovery() : bluetoothModel.toggleBluetooth()
        }
      }
    }
  }

  component ConnectivityError: RowLayout {
    id: connectivityError
    property string message: ""
    signal dismiss
    spacing: 8
    ShellSymbol {
      symbol: "warning"
      tint: Theme.danger
      size: 18
    }
    Text {
      Layout.fillWidth: true
      text: connectivityError.message
      color: Theme.textPrimary
      font.family: Theme.uiFontFamily
      font.pixelSize: 11
      wrapMode: Text.WordWrap
    }
    IconButton {
      glyph: "close"
      tooltip: "Dismiss connectivity error"
      flatAction: true
      onClicked: connectivityError.dismiss()
    }
  }

  component ConnectivityEmpty: ColumnLayout {
    id: empty
    property string glyph
    property string title
    property string message
    property color accent
    property bool showAction: false
    property string actionLabel
    property string actionGlyph
    property bool actionEnabled: true
    signal triggered
    spacing: 10
    ShellSymbol {
      Layout.alignment: Qt.AlignHCenter
      symbol: empty.glyph
      tint: empty.accent
      size: 32
    }
    Text {
      Layout.fillWidth: true
      text: empty.title
      color: Theme.textPrimary
      font.family: Theme.uiFontFamily
      font.pixelSize: 15
      font.bold: true
      horizontalAlignment: Text.AlignHCenter
    }
    Text {
      Layout.fillWidth: true
      text: empty.message
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: 12
      wrapMode: Text.WordWrap
      horizontalAlignment: Text.AlignHCenter
    }
    ActionButton {
      Layout.alignment: Qt.AlignHCenter
      visible: empty.showAction
      label: empty.actionLabel
      glyph: empty.actionGlyph
      enabled: empty.actionEnabled
      onClicked: empty.triggered()
    }
  }

  component Section: ColumnLayout {
    property string title
    property color accent: Theme.accent
    Layout.fillWidth: true
    spacing: 8
    Text {
      text: parent.title
      color: Theme.textPrimary
      font.family: Theme.uiFontFamily
      font.pixelSize: 13
      font.bold: true
    }
  }

  component ThemedScrollBar: ScrollBar {
    id: scrollBar
    policy: ScrollBar.AsNeeded
    width: 6
    padding: 0
    opacity: scrollBar.active || scrollBar.hovered || scrollBar.pressed ? 1 : 0

    background: Rectangle {
      color: "transparent"
    }

    contentItem: Rectangle {
      implicitWidth: 4
      radius: 2
      color: Theme.accent
      opacity: 0.72
    }

    Behavior on opacity {
      MotionNumberAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }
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

  component ActionButton: ShellButton {
    colors: Theme
  }
  component IconButton: ShellButton {
    colors: Theme
    implicitWidth: 32
    implicitHeight: 32
  }
  component RadioSwitch: ShellSwitch {
    colors: Theme
  }

  component GainValueBadge: Rectangle {
    id: gainBadge
    property real value: 0
    property bool muted: false
    readonly property bool boosted: value > 1.005
    implicitWidth: gainText.implicitWidth + (boosted ? 14 : 0)
    implicitHeight: 22
    radius: 7
    color: boosted ? Qt.alpha(Theme.caution, 0.14) : "transparent"
    border.color: boosted ? Qt.alpha(Theme.caution, 0.48) : "transparent"
    border.width: 1
    opacity: muted ? 0.52 : 1

    Text {
      id: gainText
      anchors.centerIn: parent
      text: (gainBadge.boosted ? "Boost " : "") + Math.round(gainBadge.value * 100) + "%"
      color: gainBadge.boosted ? Theme.caution : Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: gainBadge.boosted ? 9 : 11
      font.bold: gainBadge.boosted
    }
  }

  component GainSlider: ShellSlider {
    colors: Theme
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

  component DisplayOutputInspector: Item {
    id: displayInspector
    required property var output
    readonly property var modes: output?.availableModes && output.availableModes.length > 0 ? output.availableModes : ["preferred"]
    readonly property string selectedMode: String(displayModel.displayDraftValue(output?.name, "mode", output?.mode || "preferred"))
    readonly property real selectedScale: Number(displayModel.displayDraftValue(output?.name, "scale", output?.scale || 1))

    implicitHeight: displayInspectorContent.implicitHeight

    ColumnLayout {
      id: displayInspectorContent
      width: parent.width
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 52
        spacing: 9

        ShellSymbol {
          symbol: displayInspector.output?.internal ? "󰌢" : "󰍹"
          tint: Theme.info
          size: 18
          Layout.preferredWidth: 24
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1

          Text {
            Layout.fillWidth: true
            text: displayModel.displayName(displayInspector.output)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 12
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            text: String(displayInspector.output?.name || "")
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 9
          }
        }

        Text {
          visible: displayModel.displays.length > 1 && displayModel.displayPrimary === String(displayInspector.output?.name || "")
          text: "Primary"
          color: Theme.info
          font.family: Theme.uiFontFamily
          font.pixelSize: 9
          font.bold: true
        }

        IconButton {
          visible: displayModel.displays.length > 1
          glyph: displayModel.displayPrimary === String(displayInspector.output?.name || "") ? "" : ""
          tooltip: displayModel.displayPrimary === String(displayInspector.output?.name || "") ? "" : "Set as primary display"
          active: displayModel.displayPrimary === String(displayInspector.output?.name || "")
          accent: Theme.info
          onClicked: displayModel.displayPrimary = String(displayInspector.output?.name || "")
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Theme.borderSubtle
        opacity: 0.72
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 52
        spacing: 10

        Text {
          text: "Mode"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
          Layout.preferredWidth: 48
        }

        ComboBox {
          id: displayModeBox
          Accessible.name: "Display mode for " + String(displayInspector.output?.name || "")
          Layout.fillWidth: true
          model: displayInspector.modes
          currentIndex: {
            for (let i = 0; i < displayInspector.modes.length; i++) {
              if (String(displayInspector.modes[i]) === displayInspector.selectedMode)
                return i;
            }
            return 0;
          }
          onActivated: function (index) {
            displayModel.setDisplayDraftValue(String(displayInspector.output?.name || ""), "mode", String(displayInspector.modes[index]));
          }
          Keys.onPressed: event => {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === Qt.Key_Home || event.key === Qt.Key_End)
              mainInputIntent.claimKeyboard();
          }

          contentItem: Text {
            leftPadding: 10
            rightPadding: 28
            text: displayModel.displayModeLabel(displayModeBox.displayText)
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 10
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
          }
          indicator: ShellSymbol {
            symbol: "down"
            size: 12
            tint: Theme.textSecondary
            x: displayModeBox.width - width - 10
            y: (displayModeBox.height - height) / 2
          }
          background: Rectangle {
            implicitHeight: 34
            radius: 6
            color: displayModeBox.hovered ? Theme.surfaceMutedHover : Theme.surfaceMuted
            border.color: displayModeBox.activeFocus ? Theme.info : Theme.borderSubtle
            border.width: 1
          }
          delegate: ItemDelegate {
            required property var modelData
            width: displayModeBox.width
            // Keep Qt's delegate hover from rewriting keyboard highlightedIndex.
            hoverEnabled: false
            contentItem: Text {
              text: displayModel.displayModeLabel(modelData)
              color: Theme.textSecondary
              font.family: Theme.uiFontFamily
              font.pixelSize: 10
              verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
              color: highlighted || (mainInputIntent.pointerActive && displayModeHover.hovered) ? Theme.surfaceMutedHover : Theme.bgSolid
            }
            HoverHandler {
              id: displayModeHover
              blocking: false
            }
          }
          popup: Popup {
            y: displayModeBox.height + 2
            width: displayModeBox.width
            implicitHeight: Math.min(230, contentItem.implicitHeight + 2)
            padding: 1
            contentItem: ListView {
              clip: true
              implicitHeight: contentHeight
              model: displayModeBox.popup.visible ? displayModeBox.delegateModel : null
              currentIndex: displayModeBox.highlightedIndex
              Keys.onPressed: event => {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === Qt.Key_Home || event.key === Qt.Key_End)
                  mainInputIntent.claimKeyboard();
              }
              ScrollIndicator.vertical: ScrollIndicator {}
            }
            background: Rectangle {
              radius: 7
              color: Theme.bgSolid
              border.color: Theme.borderSubtle
              border.width: 1
            }
          }
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Theme.borderSubtle
        opacity: 0.72
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 48
        spacing: 8

        Text {
          text: "Scale"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
          Layout.preferredWidth: 48
        }

        GainSlider {
          Accessible.name: "Display scale for " + String(displayInspector.output?.name || "")
          Layout.fillWidth: true
          from: 0.5
          to: 3
          stepSize: 0.25
          value: displayInspector.selectedScale
          accent: Theme.info
          onMoved: displayModel.setDisplayDraftValue(String(displayInspector.output?.name || ""), "scale", value)
        }

        Text {
          text: Math.round(displayInspector.selectedScale * 100) + "%"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 10
          horizontalAlignment: Text.AlignRight
          Layout.preferredWidth: 38
        }
      }
    }
  }

  component AudioDeviceSection: Rectangle {
    id: audioSection
    property string title
    property string icon
    property var current
    property var devices: []
    property bool expanded: false
    property bool showDivider: true
    property color accent: Theme.accent
    signal toggleExpanded
    signal volumeChanged(real value)
    signal toggleMute
    signal choose(var node)
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + (showDivider ? 20 : 10)
    radius: 0
    color: "transparent"
    border.color: "transparent"
    border.width: 0

    Rectangle {
      visible: audioSection.showDivider
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: 1
      color: audioSection.expanded ? Qt.alpha(audioSection.accent, 0.7) : Theme.borderSubtle
    }

    ColumnLayout {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: audioSection.showDivider ? 12 : 2
      spacing: 9

      RowLayout {
        Layout.fillWidth: true
        spacing: 9

        IconButton {
          glyph: audioSection.icon
          accent: AudioStatus.accent(audioSection.current?.audio, Theme)
          active: false
          tooltip: (audioSection.current?.audio?.muted ? "Unmute " : "Mute ") + audioSection.title.toLowerCase()
          onClicked: audioSection.toggleMute()
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: audioSection.title
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.deviceName(audioSection.current)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 12
            font.bold: true
            elide: Text.ElideRight
          }
        }

        GainValueBadge {
          value: audioSection.current?.audio?.volume || 0
          muted: audioSection.current?.audio?.muted || false
        }

        IconButton {
          glyph: audioSection.expanded ? "" : ""
          tooltip: (audioSection.expanded ? "Hide " : "Show ") + audioSection.title.toLowerCase() + " devices"
          onClicked: audioSection.toggleExpanded()
        }
      }

      GainSlider {
        Accessible.name: audioSection.title + " volume for " + root.deviceName(audioSection.current)
        Layout.fillWidth: true
        from: 0
        to: 1.5
        value: audioSection.current?.audio?.volume || 0
        accent: audioSection.accent
        boostAllowed: true
        dimmed: audioSection.current?.audio?.muted || false
        onMoved: {
          if (pressed)
            audioSection.volumeChanged(value);
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        visible: audioSection.expanded
        spacing: 6
        Repeater {
          model: audioSection.devices
          delegate: DeviceChoiceRow {
            required property var modelData
            glyph: audioSection.title === "Input" ? "" : ""
            node: modelData
            active: modelData === audioSection.current
            accent: audioSection.accent
            onClicked: audioSection.choose(modelData)
          }
        }
      }
    }
  }

  component DeviceChoiceRow: ShellButtonBase {
    id: deviceRow
    property string glyph
    property var node
    property bool active: false
    property color accent: Theme.info
    Layout.fillWidth: true
    implicitHeight: 46
    focusPolicy: Qt.StrongFocus
    Accessible.name: root.deviceName(node)
    Accessible.role: Accessible.RadioButton
    Accessible.checked: active
    background: Rectangle {
      radius: Theme.controlRadius
      color: deviceRow.active ? Theme.selectedBg : deviceRow.hovered ? Theme.bgHover : "transparent"
      border.color: Theme.accent
      border.width: deviceRow.visualFocus ? 2 : 0
    }

    RowLayout {
      anchors.fill: parent
      anchors.margins: 10
      spacing: 10
      ShellSymbol {
        Layout.preferredWidth: 24
        symbol: deviceRow.glyph
        tint: deviceRow.active ? deviceRow.accent : Theme.textPrimary
        size: 15
      }
      Text {
        Layout.fillWidth: true
        text: root.deviceName(deviceRow.node)
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
      }
      ShellSymbol {
        symbol: deviceRow.active ? "" : ""
        tint: deviceRow.accent
        size: 13
        Layout.preferredWidth: 18
      }
    }
  }

  component StreamVolumeRow: Rectangle {
    id: row
    property var node
    Layout.fillWidth: true
    readonly property color accent: root.streamAccent(node)
    readonly property real streamVolume: node?.audio?.volume || 0
    readonly property bool streamMuted: node?.audio?.muted || false
    property bool showDivider: true
    implicitHeight: 82
    radius: 0
    color: "transparent"
    border.color: "transparent"
    border.width: 0

    Rectangle {
      visible: row.showDivider
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: 1
      color: Theme.borderSubtle
      opacity: 0.38
    }

    ColumnLayout {
      anchors.fill: parent
      anchors.leftMargin: 0
      anchors.rightMargin: 0
      anchors.topMargin: 9
      anchors.bottomMargin: 7
      spacing: 6

      RowLayout {
        Layout.fillWidth: true
        spacing: 9

        Rectangle {
          Layout.preferredWidth: 30
          Layout.preferredHeight: 30
          radius: 8
          color: Qt.alpha(row.accent, 0.14)
          border.color: Qt.alpha(row.accent, 0.42)
          border.width: 1

          ShellSymbol {
            anchors.centerIn: parent
            symbol: root.streamIcon(node)
            tint: row.accent
            size: 13
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1

          Text {
            Layout.fillWidth: true
            text: root.streamName(node)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.streamSubtitle(node)
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 9
            elide: Text.ElideRight
          }
        }

        GainValueBadge {
          value: row.streamVolume
          muted: row.streamMuted
        }

        IconButton {
          glyph: AudioStatus.icon(row.node?.audio)
          accent: AudioStatus.accent(row.node?.audio, Theme)
          tooltip: (row.streamMuted ? "Unmute " : "Mute ") + root.streamName(node)
          active: false
          implicitWidth: 30
          implicitHeight: 30
          onClicked: {
            if (node?.audio)
              node.audio.muted = !node.audio.muted;
          }
        }
      }

      GainSlider {
        Accessible.name: "Volume for " + root.streamName(node)
        Layout.fillWidth: true
        from: 0
        to: 1
        value: Math.min(row.streamVolume, 1)
        accent: row.accent
        boostAllowed: false
        dimmed: row.streamMuted
        onMoved: {
          if (pressed && node?.audio) {
            node.audio.volume = value;
            node.audio.muted = false;
          }
        }
      }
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

    ActionButton {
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
      delegate: ActionButton {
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

  component BluetoothDeviceRow: Rectangle {
    id: bluetoothRow
    property var device
    property bool operationTarget: bluetoothModel.bluetoothOperationAddress === device.address
    Layout.fillWidth: true
    implicitHeight: 64
    radius: 0
    color: bluetoothHover.containsMouse ? Theme.surfaceHover : "transparent"
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Theme.borderMuted
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 10
      anchors.rightMargin: 9
      spacing: 10

      ShellSymbol {
        symbol: bluetoothModel.bluetoothDeviceIcon(bluetoothRow.device)
        tint: bluetoothRow.device.connected ? Theme.special : Theme.textMuted
        size: 24
        Layout.preferredWidth: 24
        Layout.preferredHeight: 24
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Text {
          Layout.fillWidth: true
          text: bluetoothRow.device.name
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          text: bluetoothModel.bluetoothDeviceDescription(bluetoothRow.device)
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 11
          elide: Text.ElideRight
        }
      }

      IconButton {
        visible: bluetoothRow.device.paired
        glyph: bluetoothModel.pendingBluetoothForgetAddress === bluetoothRow.device.address ? "" : "󰆴"
        tooltip: bluetoothModel.pendingBluetoothForgetAddress === bluetoothRow.device.address ? "Confirm forgetting " + bluetoothRow.device.name : "Forget " + bluetoothRow.device.name
        enabled: !bluetoothModel.bluetoothBusy
        onClicked: bluetoothModel.requestForgetBluetoothDevice(bluetoothRow.device)
      }

      ActionButton {
        label: bluetoothModel.bluetoothDeviceAction(bluetoothRow.device)
        maximumWidth: 126
        flatAction: true
        active: false
        accent: Theme.special
        enabled: !bluetoothModel.bluetoothBusy
        onClicked: bluetoothModel.runBluetoothDeviceAction(bluetoothRow.device)
      }
    }

    MouseArea {
      id: bluetoothHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }
  }

  component WifiNetworkRow: Rectangle {
    id: wifiRow
    property var network
    property bool expanded: root.pendingSsid === network.name
    property bool revealPassword: false
    property bool operationTarget: network.stateChanging
    Layout.fillWidth: true
    implicitHeight: expanded ? 120 : 62
    radius: 0
    color: wifiHover.containsMouse ? Theme.surfaceHover : "transparent"
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Theme.borderMuted
    }

    onExpandedChanged: {
      if (expanded)
        passwordInput.forceActiveFocus();
    }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 10
      spacing: 8

      RowLayout {
        Layout.fillWidth: true
        spacing: 10
        SignalMeter {
          Layout.preferredWidth: 34
          Layout.preferredHeight: 18
          value: root.wifiSignal(wifiRow.network)
          accent: wifiRow.network.connected ? Theme.info : Theme.textMuted
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: wifiRow.network.name
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 13
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.wifiNetworkDescription(wifiRow.network)
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
        ActionButton {
          label: wifiRow.expanded && !wifiRow.network.connected && !wifiRow.network.stateChanging ? "Connect" : root.wifiNetworkAction(wifiRow.network)
          maximumWidth: 126
          flatAction: true
          active: false
          enabled: !root.wifiBusy && (!wifiRow.expanded || root.pendingPassword.length > 0)
          onClicked: {
            if (wifiRow.network.connected) {
              root.disconnectWifi(wifiRow.network);
            } else if (wifiRow.expanded) {
              root.connectWifi(wifiRow.network, root.pendingPassword);
            } else if (wifiRow.network.known) {
              root.connectWifi(wifiRow.network, "");
            } else if (root.wifiNetworkNeedsPsk(wifiRow.network)) {
              root.requestWifiPassword(wifiRow.network);
            } else {
              root.connectWifi(wifiRow.network, "");
            }
          }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        visible: wifiRow.expanded
        spacing: 8
        TextField {
          id: passwordInput
          Layout.fillWidth: true
          Accessible.name: "Password for " + wifiRow.network.name
          placeholderText: "Network password"
          placeholderTextColor: Theme.textMuted
          echoMode: wifiRow.revealPassword ? TextInput.Normal : TextInput.Password
          text: root.pendingPassword
          onTextEdited: root.pendingPassword = text
          enabled: !root.wifiBusy
          color: Theme.textSecondary
          selectionColor: Theme.accent
          selectedTextColor: Theme.textOnAccent
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
          background: Rectangle {
            radius: 8
            color: Theme.bgSolid
            border.color: Theme.borderMuted
            border.width: 1
          }
          onAccepted: {
            if (root.pendingPassword.length > 0)
              root.connectWifi(wifiRow.network, root.pendingPassword);
          }
          Keys.onEscapePressed: {
            root.pendingSsid = "";
            root.pendingPassword = "";
            root.connectionTargetSsid = "";
          }
        }
        IconButton {
          glyph: wifiRow.revealPassword ? "󰈈" : "󰈉"
          tooltip: wifiRow.revealPassword ? "Hide network password" : "Show network password"
          enabled: !root.wifiBusy
          onClicked: wifiRow.revealPassword = !wifiRow.revealPassword
        }
        ActionButton {
          label: "Cancel"
          enabled: !root.wifiBusy
          onClicked: {
            root.pendingSsid = "";
            root.pendingPassword = "";
            root.connectionTargetSsid = "";
          }
        }
      }
    }

    Connections {
      target: wifiRow.network

      function onConnectionFailed(reason) {
        root.handleWifiConnectionFailure(wifiRow.network, reason);
      }

      function onConnectedChanged() {
        if (wifiRow.network.connected && root.connectionTargetSsid === wifiRow.network.name) {
          root.pendingSsid = "";
          root.pendingPassword = "";
          root.connectionTargetSsid = "";
          root.wifiError = "";
        }
      }
    }

    MouseArea {
      id: wifiHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }
  }

  component SignalMeter: Item {
    id: meter
    property int value: 0
    property color accent: Theme.accent

    Row {
      anchors.centerIn: parent
      spacing: 2

      Rectangle {
        width: 5
        height: 4
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 1 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 7
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 35 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 11
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 60 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 15
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 80 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }
    }
  }
}
