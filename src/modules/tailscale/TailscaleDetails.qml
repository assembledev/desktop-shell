pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../common"
import "TailscaleStatus.js" as Status
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { closeDetails(); }
  onOpenChanged: { if (!open && taskHost) taskHost.releaseTask(root); }
  required property var model
  required property var networkController
  property Item popupAnchor: null
  required property var barSurface
  property bool open: false
  property string page: "peers"
  property string error: ""
  property bool choosingFiles: false
  property bool choosingDestination: false
  property string receivingName: ""
  property bool savingFromNotification: false
  property var receiveQueue: []
  property var files: []
  property int sendIndex: 0
  property int transferEpoch: 0
  property bool uploadInFlight: false
  property string transferState: "idle"
  property string transferPeerId: ""
  property string transferPeerName: ""
  property string transferError: ""
  readonly property bool sending: transferState === "sending"
  readonly property bool receiving: receiveQueue.length > 0
  readonly property bool dialogOpen: choosingFiles || choosingDestination
  readonly property var screen: placement.screen
  readonly property var selected: model.selected
  readonly property var control: networkController.controls.find(item => item.id === "tailscale") || null
  readonly property bool sameTransfer: !!transferPeerId && transferPeerId === model.selectedId
  readonly property bool devices: page === "peers" || page === "details"
  readonly property bool inbox: page === "received"
  readonly property bool retryable: transferState === "error" || transferState === "cancelled"
  readonly property bool finished: transferState === "sent"
  readonly property bool activity: sending || retryable
  readonly property var provider: control ? networkController.status(control) : ({})
  readonly property bool transitioning: !!provider.busy || ["Starting", "Stopping"].includes(model.data.state)
  // Keep the delegate identity stable as each snapshot replaces the peer objects.
  readonly property var peers: new Map(model.data.peers.map(peer => [peer.id, peer]))
  property bool offlineExpanded: false
  readonly property bool foldOffline: model.offline.length > 3
  readonly property bool offlineShown: !foldOffline || offlineExpanded || !!(selected && !selected.online)
  readonly property alias surface: window

  ScreenPlacement { id: placement; configuration: ShellConfig; onRemoved: root.closeDetails() }
  MotionTransition {
    id: transition
    enterRole: MotionNumberAnimation.PopoverEnter
    requested: root.open
  }
  Binding { target: root.model; property: "detailsActive"; value: root.open }

  function openDetails(screen, trigger) {
    if (!placement.capture(screen)) return;
    if (taskHost) taskHost.requestTask(root, placement.screen);
    popupAnchor = trigger || barSurface?.popupTrigger?.("tailscale") || null;
    window.keyboardRequested = screen === undefined;
    error = "";
    open = true;
    if (window.keyboardRequested) Qt.callLater(focusFirst);
  }
  // A platform chooser owns its request until accepted/rejected. Closing a
  // shell surface must not abandon a portal request or its external window.
  function closeDetails() { open = false; }
  function toggleDetails(screen, trigger) {
    if (open && placement.matches(screen)) closeDetails();
    else openDetails(screen, trigger);
  }
  function showPeer(id) {
    model.selectedId = id;
    page = "details";
    error = "";
  }
  function peerRow(id) {
    if (!id) return null;
    const group = peers.get(id)?.online ? onlineRows : offlineRows;
    for (let i = 0; i < group.count; i++) {
      if (group.itemAt(i)?.modelData === id) return group.itemAt(i);
    }
    return null;
  }
  function focusFirst() {
    if (!open || dialogOpen) return;
    if (!devices) { backButton.forceActiveFocus(Qt.TabFocusReason); return; }
    const row = model.connected && (peerRow(model.selectedId) || onlineRows.itemAt(0) || offlineRows.itemAt(0));
    if (row) row.focusRow();
    else if (offlineHeader.visible && offlineHeader.enabled) offlineHeader.forceActiveFocus(Qt.TabFocusReason);
    else if (radio.visible && radio.enabled) radio.forceActiveFocus(Qt.TabFocusReason);
    else closeButton.forceActiveFocus(Qt.TabFocusReason);
  }
  function back(keyboard = window.keyboardRequested) {
    const previous = page;
    const id = model.selectedId;
    page = previous === "send" && selected ? "details" : "peers";
    if (page === "peers") model.selectedId = "";
    error = "";
    if (!keyboard || !open) return;
    const row = peerRow(id);
    if (previous === "received" && received.visible) received.forceActiveFocus(Qt.TabFocusReason);
    else if (row) row.focusRow();
    else focusFirst();
  }
  function openTransfer() {
    model.selectedId = transferPeerId;
    page = "send";
    error = "";
  }
  function requestSend() {
    if (sameTransfer && files.length && !finished) openTransfer();
    else chooseFiles();
  }
  function chooseFiles() {
    if (sending || uploadInFlight || info.running || dialogOpen || receiving || !model.canSend) return;
    // The chooser and the metadata read can outlive the selected row.
    info.peerId = model.selectedId;
    info.peerName = selected.name;
    choosingFiles = true;
    Qt.callLater(() => fileDialog.open());
  }
  function chooseDestination(name) {
    if (save.running || dialogOpen) return;
    receivingName = name;
    choosingDestination = true;
    Qt.callLater(() => saveDialog.item.open());
  }
  function saveReceived(files, fromNotification = true) {
    if (files.length === 0) return;
    if (fromNotification) closeDetails();
    if (!receiving) error = "";
    savingFromNotification = savingFromNotification || fromNotification;
    const pending = receiveQueue.slice();
    for (const file of files) {
      if (!pending.some(queued => queued.name === file.name && queued.size === file.size))
        pending.push(file);
    }
    receiveQueue = pending;
    nextReceive();
  }
  function nextReceive() {
    if (save.running || dialogOpen) return;
    if (!receiving) { savingFromNotification = false; return; }
    const file = receiveQueue[0];
    if (!model.data.files.some(waiting => waiting.name === file.name && waiting.size === file.size)) {
      receiveError("This file is no longer waiting to be saved.");
      return;
    }
    chooseDestination(file.name);
  }
  function receiveError(message) {
    error = message;
    const notify = savingFromNotification;
    stopReceiving();
    if (notify)
      Quickshell.execDetached(["notify-send", "--app-name=Tailscale", "--icon", control?.icon || "folder-download", "--", message]);
  }
  function stopReceiving() {
    receiveQueue = [];
    receivingName = "";
    savingFromNotification = false;
  }
  function discardTransfer() {
    if (sending || uploadInFlight) return;
    transferState = "idle";
    transferPeerId = "";
    transferPeerName = "";
    transferError = "";
    files = [];
    sendIndex = 0;
  }
  function startSend() {
    if (sending || uploadInFlight || info.running || dialogOpen || !sameTransfer || !model.canSend || sendIndex >= files.length) return;
    transferEpoch++;
    transferError = "";
    transferState = "sending";
    sendNext();
  }
  function sendNext() {
    if (!sending) return;
    if (sendIndex >= files.length) { transferState = "sent"; model.refresh(); return; }
    uploadInFlight = true;
    send.exec([model.backend, "tailscale", "send", transferPeerId, files[sendIndex].path]);
  }
  function cancelSend() {
    transferEpoch++;
    transferState = "cancelled";
    send.running = false;
  }
  function statusText() {
    if (provider.errorKind === "status") return "Status unavailable";
    if (provider.busy) return provider.active ? "Disconnecting…" : "Connecting…";
    if (model.connected) return "";
    if (model.data.state === "Loading") return "Checking status…";
    if (!model.fresh) return "Status unavailable";
    if (!model.data.available) return control && networkController.sharedTailscaleStatus && !provider.active
      ? "Disconnected" : "Tailscale unavailable";
    return ({Stopped:"Disconnected",NoState:"Disconnected",NeedsLogin:"Sign in required",NeedsMachineAuth:"Approval required",
      Starting:"Connecting…",Stopping:"Disconnecting…"})[model.data.state] || model.data.state;
  }
  onPageChanged: {
    if (!devices) {
      viewport.contentY = 0;
      if (window.keyboardRequested) Qt.callLater(focusFirst);
    }
  }
  Connections {
    target: root.model
    function onDataChanged() {
      if ((root.inbox && root.model.data.files.length === 0 && !save.running)
          || (root.page === "details" && !root.selected))
        root.back();
    }
  }
  IpcHandler {
    target: "tailscale"
    function open(): void { root.openDetails(); }
    function close(): void { root.closeDetails(); }
    function toggle(): void { root.toggleDetails(); }
    function status(): string { return JSON.stringify(Object.assign(root.model.snapshot(), {open:root.open,page:root.page,transferState:root.transferState})); }
    function peer(id: string): bool {
      if (!root.model.data.peers.some(item => item.id === id)) return false;
      root.openDetails(); root.showPeer(id); return true;
    }
  }

  BarPopupPlacement {
    id: popupPlacement
    trigger: root.popupAnchor
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barSurface?.height || 0
    preferredWidth: 416
    gap: Theme.barPopoverGap
    active: root.open
    onAnchorLost: root.closeDetails()
  }

  BarOverlayWindow {
    id: window
    barSurface: root.barSurface
    targetScreen: root.screen
    requested: root.open
    presented: transition.presented
    suspended: root.dialogOpen
    surfaceNamespace: "quickshell:tailscale"
    popupContent: panel
    onDismissRequested: root.closeDetails()
    MouseArea { anchors.fill: parent; enabled: root.open; onClicked: root.closeDetails() }
    FocusScope {
      anchors.fill: parent
      focus: root.open
      Shortcut { sequence: "Esc"; enabled: root.open; onActivated: root.page === "peers" ? root.closeDetails() : root.back(true) }
      Rectangle {
        id: panel
        x: popupPlacement.x
        y: popupPlacement.y
        width: popupPlacement.width
        height: Math.min(header.implicitHeight + content.implicitHeight + footer.implicitHeight + 26, popupPlacement.maximumHeight)
        radius: Theme.groupRadius
        color: Theme.surface
        border.color: Theme.borderMuted
        border.width: 1
        clip: true
        opacity: transition.progress
        transform: Translate { y: (1 - transition.progress) * -6 }
        MouseArea { anchors.fill: parent; onClicked: mouse => mouse.accepted = true }

        ColumnLayout {
          id: header
          x: 16; y: 13; width: panel.width - 32
          spacing: 0
          RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 10
            ShellButton {
              id: backButton
              visible: !root.devices
              colors: Theme; glyph: "back"; tooltip: "Back"; flatAction: true
              onClicked: root.back()
            }
            LabelText {
              Layout.fillWidth: true
              text: root.devices ? "Tailscale" : root.inbox ? "Received files" : "Send to " + root.transferPeerName
              font.pixelSize: 19; font.bold: true
            }
            ShellSwitch {
              id: radio
              visible: root.devices && !!root.control && root.provider.errorKind !== "status"
              Layout.rightMargin: 8
              colors: Theme
              Accessible.name: "Tailscale connection"
              checked: !!root.provider.active
              busy: root.transitioning
              enabled: !busy && (root.model.fresh || !root.networkController.sharedTailscaleStatus)
              onClicked: root.networkController.activate(root.control)
            }
            ShellButton {
              visible: root.devices && root.provider.errorKind === "status"
              colors: Theme; glyph: "refresh"; tooltip: "Retry status"; flatAction: true
              onClicked: root.networkController.activate(root.control)
            }
            ShellButton { id: closeButton; colors: Theme; glyph: "close"; tooltip: "Close Tailscale"; onClicked: root.closeDetails() }
          }
          RowLayout {
            visible: root.devices && root.model.connected
            Layout.fillWidth: true; Layout.preferredHeight: 46
            spacing: 10
            Item {
              Layout.preferredWidth: 20; Layout.preferredHeight: 20; Layout.leftMargin: 2
              Image {
                id: logo
                anchors.fill: parent
                source: root.control?.icon || ""
                sourceSize.width: 48; sourceSize.height: 48; fillMode: Image.PreserveAspectFit
              }
              ShellSymbol { visible: logo.status !== Image.Ready; symbol: "display"; size: 20; tint: Theme.textPrimary }
            }
            TailscaleValue {
              hostname: true
              value: root.model.data.self?.hostname || root.model.data.self?.name || ""
              label: root.model.data.self?.name || value
              Layout.maximumWidth: header.width * 0.48
            }
            LabelText {
              Layout.fillWidth: true
              text: root.provider.busy ? root.statusText() : Status.tags(root.model.data.self)
              color: Theme.textSecondary
              font.pixelSize: 12
            }
            TailscaleValue { value: Status.ipv4(root.model.data.self) }
          }
          Rule { visible: root.devices && (root.model.connected || received.visible || transfer.visible) }
          ShellTaskButton {
            id: received
            visible: root.devices && root.model.data.files.length > 0
            Layout.fillWidth: true
            colors: Theme; glyph: "inbox"; glyphColor: Theme.info
            implicitHeight: 46; horizontalPadding: 2; navigation: true
            title: "Received files"
            status: Status.fileSummary(root.model.data.files)
            statusColor: Theme.info
            onClicked: root.page = "received"
          }
          ShellTaskButton {
            id: transfer
            visible: root.devices && root.activity
            Layout.fillWidth: true
            colors: Theme; glyph: root.transferState === "error" ? "warning" : "send"
            glyphColor: root.transferState === "error" ? Theme.danger : Theme.accent
            implicitHeight: 46; horizontalPadding: 2; navigation: true
            title: (root.sending ? "Sending to " : root.transferState === "error" ? "Failed to send to " : "Cancelled send to ") + root.transferPeerName
            status: root.sending ? Math.min(root.sendIndex + 1, root.files.length) + " of " + root.files.length
              : (root.files.length - root.sendIndex) + " left"
            statusColor: glyphColor
            onClicked: root.openTransfer()
          }
          RowLayout {
            visible: !root.devices
            Layout.fillWidth: true; Layout.preferredHeight: 44
            LabelText {
              Layout.fillWidth: true
              color: Theme.textSecondary
              text: Status.fileSummary(root.inbox ? root.model.data.files : root.files)
            }
            ShellButton {
              visible: root.inbox && root.model.data.files.length > 1
              label: "Save all"; colors: Theme; flatAction: true; accent: Theme.info
              onClicked: root.saveReceived(root.model.data.files, false)
            }
            LabelText {
              visible: !root.inbox && root.transferState !== "idle"
              color: Theme.textSecondary
              text: root.sendIndex + " of " + root.files.length + " sent"
            }
          }
          Rule { visible: !root.devices || received.visible || transfer.visible }
          LabelText {
            Layout.fillWidth: true
            Layout.topMargin: 8
            visible: !!text
            text: root.error || (root.devices && root.provider.errorKind === "toggle" && !root.provider.busy ? "Couldn’t change the Tailscale connection." : "")
            wrapMode: Text.Wrap
            maximumLineCount: 3
            color: Theme.danger
          }
        }

        ConnectivityList {
          id: viewport
          contentHeight: content.implicitHeight
          width: panel.width
          y: header.y + header.implicitHeight
          height: Math.max(0, panel.height - y - footer.implicitHeight - 13)
          ColumnLayout {
            id: content
            x: 16; width: panel.width - 32
            spacing: 0
            ConnectionState { visible: root.devices && !root.model.connected }
            ColumnLayout {
              visible: root.devices && root.model.connected
              Layout.fillWidth: true
              spacing: 0
              Heading { visible: onlineRows.count > 0; title: "Online"; count: onlineRows.count; online: true }
              Repeater {
                id: onlineRows
                model: ScriptModel { values: root.model.online.map(peer => peer.id) }
                delegate: Peer {}
              }
              Rule { visible: onlineRows.count > 0 && offlineHeader.visible; Layout.topMargin: 6 }
              Heading {
                id: offlineHeader
                visible: count > 0
                title: "Offline"
                count: root.model.offline.length
                enabled: root.foldOffline
                Keys.onUpPressed: if (onlineRows.count) onlineRows.itemAt(onlineRows.count - 1).focusRow()
                Keys.onDownPressed: if (offlineRows.count) offlineRows.itemAt(0).focusRow()
                onClicked: {
                  const expand = !root.offlineShown;
                  if (root.selected && !root.selected.online) root.back();
                  root.offlineExpanded = expand;
                  forceActiveFocus(Qt.TabFocusReason);
                }
              }
              Repeater {
                id: offlineRows
                model: ScriptModel { values: root.offlineShown ? root.model.offline.map(peer => peer.id) : [] }
                delegate: Peer {}
              }
              LabelText {
                visible: !root.model.data.peers.length
                text: "No devices"
                color: Theme.textSecondary
                Layout.alignment: Qt.AlignHCenter; Layout.margins: 16
              }
            }
            Repeater {
              model: root.page === "send" ? root.files : []
              delegate: FileRow {}
            }
            Repeater {
              model: ScriptModel { values: root.inbox ? root.model.data.files.map(file => file.name) : [] }
              delegate: FileRow { incoming: true }
            }
          }
        }
        ColumnLayout {
          id: footer
          x: 16; width: panel.width - 32
          y: viewport.y + viewport.height
          spacing: 0
          Rule { visible: root.page === "send"; Layout.topMargin: 4 }
          LabelText {
            Layout.fillWidth: true; Layout.topMargin: 8
            visible: root.page === "send" && !root.sending && !root.finished && !root.model.canSend
            text: "The recipient can’t receive files right now."
            color: Theme.warning
          }
          RowLayout {
            visible: root.page === "send"
            Layout.fillWidth: true; Layout.topMargin: 12
            spacing: 6
            ShellButton {
              colors: Theme; label: "Change files…"; flatAction: true
              visible: !root.sending && !root.finished
              enabled: root.model.canSend && !root.uploadInFlight && !info.running
              onClicked: root.chooseFiles()
            }
            Item { Layout.fillWidth: true }
            ShellButton {
              visible: root.sending
              colors: Theme; label: "Cancel"
              onClicked: root.cancelSend()
            }
            ShellButton {
              visible: root.retryable || root.finished
              enabled: !root.uploadInFlight
              colors: Theme; label: root.finished ? "Done" : "Dismiss"
              onClicked: { root.back(); root.discardTransfer(); }
            }
            ShellButton {
              visible: !root.sending && !root.finished
              enabled: root.model.canSend && root.sameTransfer && !root.uploadInFlight && !info.running
              colors: Theme; active: true
              glyph: root.retryable ? "refresh" : "send"
              label: (root.transferState === "error" ? "Retry " : root.transferState === "cancelled" ? "Resume " : "Send ")
                + Status.fileCount(root.files.length - root.sendIndex)
              onClicked: root.startSend()
            }
          }
        }
      }
    }
    FileDialog {
      id: fileDialog
      title: "Choose files to send"
      fileMode: FileDialog.OpenFiles
      currentFolder: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]
      onAccepted: {
        root.choosingFiles = false;
        Qt.callLater(root.nextReceive);
        const paths = selectedFiles.map(value => Status.localPath(value));
        if (paths.length === 0 || paths.some(path => !path)) { root.error = "Choose local files."; return; }
        info.exec([root.model.backend, "internal", "tailscale", "file-info"].concat(paths));
      }
      onRejected: { root.choosingFiles = false; Qt.callLater(root.nextReceive); }
    }
    // QTBUG-114662: Qt's portal helper retains selections across opens.
    // A request owns one dialog so an earlier save cannot supply its filename.
    Loader {
      id: saveDialog
      active: root.choosingDestination
      sourceComponent: FileDialog {
        title: "Save received file"
        fileMode: FileDialog.SaveFile
        currentFolder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
        selectedFile: currentFolder + "/" + encodeURIComponent(root.receivingName)
        onAccepted: {
          const path = Status.localPath(selectedFile);
          root.choosingDestination = false;
          if (!path) { root.receiveError("Choose a local destination."); return; }
          root.error = "";
          save.exec([root.model.backend, "tailscale", "receive", root.receivingName, path]);
        }
        onRejected: {
          root.choosingDestination = false;
          root.stopReceiving();
        }
      }
    }
  }
  Process {
    id: info
    property string peerId
    property string peerName
    stdout: StdioCollector { id: infoOutput }
    onExited: function(code) {
      try {
        const files = JSON.parse(infoOutput.text);
        if (code !== 0 || !Array.isArray(files) || files.length === 0) throw new Error("Invalid files");
        if (peerId !== root.model.selectedId) return;
        root.discardTransfer();
        root.transferPeerId = peerId;
        root.transferPeerName = peerName;
        root.files = files;
        root.openTransfer();
      } catch (error) { root.error = "Could not read the selected files."; }
    }
  }
  Process {
    id: send
    stderr: StdioCollector { id: sendError }
    onExited: function(code) {
      root.uploadInFlight = false;
      if (!root.sending) return;
      if (code !== 0) { root.transferState = "error"; root.transferError = sendError.text.trim() || "Send failed"; root.model.refresh(); return; }
      root.sendIndex++;
      const epoch = root.transferEpoch;
      Qt.callLater(() => { if (root.transferEpoch === epoch) root.sendNext(); });
    }
  }
  Process {
    id: save
    stdout: StdioCollector { id: saveOutput }
    stderr: StdioCollector { id: saveError }
    onExited: function(code) {
      let result = null;
      try { result = JSON.parse(saveOutput.text); } catch (error) {}
      root.error = code !== 0 || !result?.saved ? saveError.text.trim() || "Could not save the file." : result.inboxRemoved ? "" : "File saved; could not remove the inbox copy.";
      root.model.refresh();
      root.model.refreshInbox();
      if (root.error.length > 0) root.receiveError(root.error);
      else {
        root.receiveQueue = root.receiveQueue.slice(1);
        root.receivingName = "";
        Qt.callLater(root.nextReceive);
      }
    }
  }
  component LabelText: Text {
    textFormat: Text.PlainText
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: 13
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
  }
  component Rule: Rectangle { color: Theme.borderMuted; implicitHeight: 1; Layout.fillWidth: true }
  component ConnectionState: ColumnLayout {
    Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 20; Layout.bottomMargin: 15
    spacing: 12
    RowLayout {
      Layout.alignment: Qt.AlignHCenter
      spacing: 8
      ShellSymbol { symbol: "display"; size: 29; tint: Theme.accent }
      Rectangle { implicitWidth: 22; implicitHeight: 1; color: Theme.border }
      ShellSymbol {
        symbol: root.transitioning ? "more" : root.provider.errorKind ? "warning" : "close"
        size: 16
        tint: root.provider.errorKind ? Theme.warning : Theme.textMuted
      }
      Rectangle { implicitWidth: 22; implicitHeight: 1; color: Theme.border }
      Item {
        Layout.preferredWidth: 26; Layout.preferredHeight: 26
        Image {
          id: providerIcon
          anchors.fill: parent
          source: root.control?.icon || ""
          sourceSize.width: 64; sourceSize.height: 64; fillMode: Image.PreserveAspectFit
        }
        ShellSymbol { visible: providerIcon.status !== Image.Ready; symbol: "link"; tint: Theme.textSecondary; size: 26 }
      }
    }
    LabelText {
      Layout.alignment: Qt.AlignHCenter
      Layout.maximumWidth: header.width
      text: root.statusText()
      font.pixelSize: 15; font.weight: Font.DemiBold
    }
  }
  component Heading: ShellButtonBase {
    id: heading
    required property string title
    required property int count
    property bool online: false
    enabled: false
    padding: 0
    Layout.fillWidth: true; implicitHeight: 36
    Accessible.name: title + ", " + count
    hoverEnabled: true
    onActiveFocusChanged: if (activeFocus) viewport.reveal(heading)
    HoverHandler { enabled: heading.enabled; cursorShape: Qt.PointingHandCursor }
    contentItem: RowLayout {
      spacing: 8
      Rectangle { implicitHeight: 6; implicitWidth: 6; radius: 3; color: heading.online ? Theme.success : Theme.textMuted; Layout.leftMargin: 4 }
      LabelText { text: heading.title; color: heading.online ? Theme.success : Theme.textSecondary; font.weight: Font.DemiBold }
      LabelText { text: heading.count; color: Theme.textMuted; Layout.fillWidth: true }
      ShellSymbol {
        visible: heading.enabled
        symbol: root.offlineShown ? "up" : "down"
        size: 15; tint: Theme.textMuted; Layout.rightMargin: 4
      }
    }
    background: Rectangle {
      color: heading.hovered || heading.visualFocus ? Theme.surfaceHover : "transparent"
      radius: Theme.controlRadius
      border.width: heading.visualFocus ? 1 : 0
      border.color: Theme.accent
    }
  }
  component Peer: TailscalePeer {
    required property string modelData
    required property int index
    peer: root.peers.get(modelData) || ({})
    model: root.model
    list: viewport
    expanded: root.page === "details" && modelData === root.model.selectedId
    sendEnabled: root.model.canSend && (!root.sending || root.sameTransfer)
    sendLabel: root.sameTransfer && root.activity ? "View transfer" : "Send files…"
    onToggled: expanded ? root.back() : root.showPeer(modelData)
    onSendRequested: root.requestSend()
    onMove: step => {
      const next = index + step + (peer.online ? 0 : onlineRows.count);
      if (next === onlineRows.count && root.foldOffline && !root.offlineShown)
        offlineHeader.forceActiveFocus(Qt.TabFocusReason);
      else if (next >= 0 && next < onlineRows.count + offlineRows.count)
        (next < onlineRows.count ? onlineRows.itemAt(next) : offlineRows.itemAt(next - onlineRows.count)).focusRow();
    }
  }
  component FileRow: RowLayout {
    id: entry
    required property var modelData
    required property int index
    property bool incoming: false
    readonly property var file: incoming ? root.model.data.files[index] : modelData
    readonly property bool sent: index < root.sendIndex
    readonly property bool current: index === root.sendIndex
    readonly property bool failed: current && root.transferState === "error"
    Layout.fillWidth: true; Layout.minimumHeight: 60
    spacing: 10
    ShellSymbol {
      symbol: Status.fileIcon(entry.file?.name || "")
      tint: symbol === "image" ? Theme.info : symbol === "music" ? Theme.accent : Theme.textSecondary
      size: 20; Layout.leftMargin: 2
    }
    ColumnLayout {
      Layout.fillWidth: true; spacing: 3
      LabelText {
        Layout.fillWidth: true
        text: entry.file?.name || ""
        elide: Text.ElideMiddle
        font.pixelSize: 14; font.weight: Font.Medium
      }
      LabelText {
        Layout.fillWidth: true
        text: !entry.incoming && entry.failed ? root.transferError : Status.bytes(entry.file?.size)
        color: !entry.incoming && entry.failed ? Theme.danger : Theme.textSecondary
        font.pixelSize: 12
        wrapMode: Text.Wrap
        maximumLineCount: 3
      }
    }
    ShellButton {
      visible: entry.incoming
      colors: Theme; flatAction: true; accent: Theme.info
      label: save.running && root.receivingName === entry.file?.name ? "Saving…" : "Save…"
      enabled: !!entry.file && !root.receiveQueue.some(file => file.name === entry.file.name && file.size === entry.file.size)
      onClicked: root.saveReceived([entry.file], false)
      onActiveFocusChanged: if (activeFocus) viewport.reveal(entry)
    }
    RowLayout {
      visible: !entry.incoming && root.transferState !== "idle"
      Layout.rightMargin: 6
      spacing: 6
      ShellSymbol {
        visible: !!symbol
        symbol: entry.sent ? "check" : entry.failed ? "warning" : entry.current && root.sending ? "send" : ""
        size: 15; tint: outcome.color
      }
      LabelText {
        id: outcome
        text: entry.sent ? "Sent" : entry.failed ? "Failed" : entry.current && root.sending ? "Sending…"
          : root.transferState === "cancelled" ? "Cancelled" : "Queued"
        color: entry.sent ? Theme.success : entry.failed ? Theme.danger : entry.current && root.sending ? Theme.info : Theme.textMuted
      }
    }
  }
}
