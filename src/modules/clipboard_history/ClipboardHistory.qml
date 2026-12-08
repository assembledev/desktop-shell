pragma ComponentBehavior: Bound

import QtQuick
import QtQml.Models
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { closePicker(); }

  Theme {
    id: theme
  }

  ShellConfig { id: shellConfig }
  ScreenPlacement {
    id: placement
    configuration: shellConfig
    onRemoved: root.closePicker()
  }
  MotionTransition {
    id: surfaceTransition
    requested: root.open
  }

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property bool open: false
  property bool loading: false
  property bool hydrated: false
  property bool refreshPending: false
  property int openRevision: 0
  property var entries: []
  property var entriesById: ({})
  property string readError: ""
  property string actionError: ""
  readonly property string message: actionError || readError
  readonly property bool actionRunning: actionInProgress()
  property bool wipeArmed: false

  onOpenChanged: {
    openRevision++;
    if (open) {
      replaceEntries([]);
      refresh(true);
    } else {
      refreshTimer.stop();
      refreshPending = false;
      if (taskHost)
        taskHost.releaseTask(root);
      wipeArmed = false;
      wipeConfirmTimer.stop();
    }
  }

  function displayLabel(item) {
    if (item.image)
      return "Image " + (item.dimensions || "");
    return String(item.label || "").replace(/\s+/g, " ").trim();
  }

  // Reconcile IDs only when cliphist changes, not on each edit to the query.
  function replaceEntries(next) {
    const previousIndex = list.currentIndex;
    const selectedId = currentItem()?.entryId;
    const byId = Object.create(null);
    for (const item of next) {
      item.searchText = (displayLabel(item) + " " + (item.kind || "") + " " + (item.dimensions || "")).toLowerCase();
      byId[item.entryId] = item;
    }
    entries = next;
    entriesById = byId;
    sourceRows.values = next.map(item => item.entryId);
    filteredRows.invalidate();
    const sourceRow = selectedId === undefined ? -1 : next.findIndex(item => item.entryId === selectedId);
    restoreSelection(sourceRow, previousIndex);
  }

  function restoreSelection(sourceRow, previousIndex) {
    const row = sourceRow < 0 ? -1 : filteredRows.mapFromSource(sourceRows.index(sourceRow, 0)).row;
    list.currentIndex = row >= 0 ? row : Math.min(Math.max(0, previousIndex), filteredRows.rowCount() - 1);
  }

  function applyFilter() {
    const query = search.text.toLowerCase().trim();
    if (filteredRows.query === query)
      return;
    const previousIndex = list.currentIndex;
    const sourceRow = previousIndex < 0 ? -1 : filteredRows.mapToSource(filteredRows.index(previousIndex, 0)).row;
    filteredRows.query = query;
    filteredRows.invalidate();
    restoreSelection(sourceRow, previousIndex);
  }

  function refresh(showLoading) {
    if (!open)
      return;
    if (showLoading && entries.length === 0)
      loading = true;
    if (listProc.running) {
      refreshPending = true;
      return;
    }
    listProc.revision = openRevision;
    listProc.running = true;
  }

  function openPicker(screen) {
    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    if (open) {
      Qt.callLater(function() { search.forceActiveFocus(); });
      return;
    }
    inputIntent.claimKeyboard();
    open = true;
    actionError = "";
    if (search.text.length > 0)
      search.text = "";
    Qt.callLater(function() { search.forceActiveFocus(); });
  }

  function closePicker() {
    open = false;
  }

  function togglePicker(screen) {
    if (open && placement.matches(screen))
      closePicker();
    else
      openPicker(screen);
  }

  function currentItem() {
    if (list.currentIndex < 0)
      return null;
    const row = filteredRows.mapToSource(filteredRows.index(list.currentIndex, 0)).row;
    return entries[row] || null;
  }

  function actionInProgress() {
    return copyProc.running || deleteProc.running || wipeProc.running;
  }

  function copyItem(item) {
    if (!item || !item.entryId || actionInProgress())
      return;
    actionError = "";
    copyProc.exec([backend, "clipboard", "copy", item.entryId]);
  }

  function deleteItem(item) {
    if (!item || !item.entryId || actionInProgress())
      return;
    actionError = "";
    deleteProc.exec([backend, "clipboard", "delete", item.entryId]);
  }

  function wipe() {
    if (actionInProgress())
      return;
    actionError = "";
    if (!wipeArmed) {
      wipeArmed = true;
      wipeConfirmTimer.restart();
      return;
    }
    wipeArmed = false;
    wipeConfirmTimer.stop();
    wipeProc.running = true;
  }

  Timer {
    id: refreshTimer
    interval: 100
    onTriggered: root.refresh(false)
  }

  Process {
    running: root.open
    command: [root.backend, "clipboard", "watch"]
    stdout: SplitParser {
      onRead: if (root.open) refreshTimer.restart()
    }
    stderr: SplitParser {
      // Reconcile writes that landed before the directory watch was registered.
      onRead: function(line) {
        if (root.open && line === "Watches established.")
          refreshTimer.restart();
      }
    }
  }

  Timer {
    id: wipeConfirmTimer
    interval: 3000
    onTriggered: root.wipeArmed = false
  }

  IpcHandler {
    target: "clipboardHistory"
    function open(): void { root.openPicker(); }
    function close(): void { root.closePicker(); }
    function toggle(): void { root.togglePicker(); }
    function refresh(): void { root.refresh(false); }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "custom" && event.data === "desktop-shell:clipboard-history:open")
        root.openPicker();
    }
  }

  Process {
    id: listProc
    property int revision: 0
    command: [root.backend, "clipboard", "list-json"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (listProc.revision !== root.openRevision)
          return;
        try {
          const entries = JSON.parse(text);
          if (!Array.isArray(entries))
            throw new Error("Expected a clipboard entry list");
          root.replaceEntries(entries);
          root.readError = "";
          root.hydrated = true;
        } catch (error) {
          root.replaceEntries([]);
          root.readError = "Failed to read clipboard";
          console.error("clipboard-history: JSON parse failed: " + error);
        }
        root.loading = false;
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (revision === root.openRevision) {
        root.loading = false;
        if (exitCode !== 0 || exitStatus !== 0)
          root.readError = "Failed to read clipboard";
      }
      if (root.refreshPending) {
        root.refreshPending = false;
        Qt.callLater(function() { root.refresh(false); });
      }
    }
  }

  Process {
    id: copyProc
    property bool didStart: false
    onStarted: didStart = true
    onRunningChanged: {
      if (!running) {
        if (!didStart)
          root.actionError = "Failed to copy clipboard entry";
        didStart = false;
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode === 0 && exitStatus === 0)
        root.closePicker();
      else
        root.actionError = "Failed to copy clipboard entry";
    }
  }

  Process {
    id: deleteProc
    property bool didStart: false
    onStarted: didStart = true
    onRunningChanged: {
      if (!running) {
        if (!didStart)
          root.actionError = "Failed to delete clipboard entry";
        didStart = false;
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0)
        root.actionError = "Failed to delete clipboard entry";
      root.refresh(false);
    }
  }

  Process {
    id: wipeProc
    property bool didStart: false
    onStarted: didStart = true
    onRunningChanged: {
      if (!running) {
        if (!didStart)
          root.actionError = "Failed to wipe clipboard history";
        didStart = false;
      }
    }
    command: [root.backend, "clipboard", "wipe"]
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0)
        root.actionError = "Failed to wipe clipboard history";
      root.refresh(false);
    }
  }

  ScriptModel { id: sourceRows }
  SortFilterProxyModel {
    id: filteredRows
    model: sourceRows
    property string query: ""
    filters: FunctionFilter {
      function filter(modelData: string): bool {
        return !filteredRows.query || Boolean(root.entriesById[modelData]?.searchText.includes(filteredRows.query));
      }
    }
  }

  PanelWindow {
    screen: placement.screen
    id: window
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0

    WlrLayershell.namespace: "quickshell:clipboardHistory"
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

    InputIntent {
      id: inputIntent
    }

    Rectangle {
      anchors.fill: parent
      color: theme.surfaceScrim
      opacity: surfaceTransition.progress
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.open
      onClicked: root.closePicker()
    }

    Rectangle {
      id: panel

      width: Math.min(740, window.width - 40)
      height: Math.min(600, window.height - 108)
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.verticalCenter: parent.verticalCenter
      radius: 14
      color: theme.surface
      border.color: theme.borderSubtle
      border.width: 1
      clip: true
      opacity: surfaceTransition.progress
      scale: 0.95 + surfaceTransition.progress * 0.05
      transform: Translate {
        y: (1 - surfaceTransition.progress) * 20
      }

      MouseArea {
        anchors.fill: parent
        onClicked: function(mouse) { mouse.accepted = true; }
      }

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12
        opacity: Math.max(0, Math.min(1, (surfaceTransition.progress - 0.14) / 0.86))

        RowLayout {
          Layout.fillWidth: true
          spacing: 12

          Text {
            Layout.fillWidth: true
            text: "Clipboard"
            color: theme.textPrimary
            font.family: theme.uiFontFamily
            font.pixelSize: 20
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            text: String(list.count)
            color: theme.textMuted
            font.family: theme.uiFontFamily
            font.pixelSize: 12
            font.bold: true
          }

          IconButton {
            glyph: "refresh"
            tooltip: "Refresh clipboard history"
            onClicked: root.refresh(true)
          }

          IconButton {
            glyph: root.wipeArmed ? "warning" : "trash"
            tooltip: root.wipeArmed ? "Click again to wipe" : "Wipe clipboard history"
            danger: true
            enabled: !root.actionRunning
            onClicked: root.wipe()
          }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 44
          radius: 10
          color: theme.surfaceMuted
          border.color: search.activeFocus ? theme.accent : theme.borderMuted
          border.width: 1

          ShellSymbol {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            symbol: "search"
            tint: search.activeFocus ? theme.accent : theme.textMuted
            size: 18
          }

          TextInput {
            id: search
            anchors.left: parent.left
            anchors.leftMargin: 42
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            color: theme.textPrimary
            selectionColor: theme.selectedBg
            selectedTextColor: theme.textPrimary
            font.family: theme.uiFontFamily
            font.pixelSize: 13
            clip: true
            focus: true
            onTextChanged: root.applyFilter()

            Keys.onDownPressed: {
              if (list.count === 0)
                return;
              inputIntent.claimKeyboard();
              list.forceActiveFocus();
              list.incrementCurrentIndex();
            }
            Keys.onReturnPressed: root.copyItem(root.currentItem())
            Keys.onEnterPressed: root.copyItem(root.currentItem())
            Keys.onEscapePressed: root.closePicker()
          }
        }

        ListView {
          id: list
          Layout.fillWidth: true
          Layout.fillHeight: true
          visible: count > 0
          clip: true
          spacing: 4
          model: filteredRows
          highlightFollowsCurrentItem: false

          onCurrentIndexChanged: {
            if (currentIndex >= 0)
              Qt.callLater(function() { list.positionViewAtIndex(list.currentIndex, ListView.Contain); });
          }

          highlight: Rectangle {
            width: list.width - (scrollBar.visible ? scrollBar.width + 6 : 0)
            height: list.currentItem?.height || 0
            y: list.currentItem?.y || 0
            radius: 10
            color: theme.surfaceRaised
            border.width: 1
            border.color: theme.accent
            z: 1

            Behavior on y {
              MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
            }
            Behavior on height {
              MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
            }


          }

          add: Transition {
            ParallelAnimation {
              MotionNumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                role: MotionNumberAnimation.Content
              }
              MotionNumberAnimation {
                property: "x"
                from: 12
                to: 0
                role: MotionNumberAnimation.Content
              }
            }
          }
          remove: Transition {
            ParallelAnimation {
              MotionNumberAnimation {
                property: "opacity"
                to: 0
                role: MotionNumberAnimation.SurfaceExit
              }
              MotionNumberAnimation {
                property: "x"
                to: -8
                role: MotionNumberAnimation.SurfaceExit
              }
            }
          }
          displaced: Transition {
            MotionNumberAnimation {
              properties: "x,y"
              role: MotionNumberAnimation.FocusTravel
            }
          }

          Keys.onEscapePressed: root.closePicker()
          Keys.onReturnPressed: root.copyItem(root.currentItem())
          Keys.onEnterPressed: root.copyItem(root.currentItem())
          Keys.onPressed: event => {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down
                || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown
                || event.key === Qt.Key_Home || event.key === Qt.Key_End)
              inputIntent.claimKeyboard();
            if (event.key === Qt.Key_Backspace) {
              search.forceActiveFocus();
              if (search.text.length > 0)
                search.text = search.text.slice(0, -1);
              event.accepted = true;
            }
          }

          ScrollBar.vertical: ScrollBar {
            id: scrollBar
            policy: ScrollBar.AsNeeded
            visible: list.contentHeight > list.height
            width: 8
            padding: 2
            minimumSize: 0.1
            z: 2

            background: Rectangle {
              color: "transparent"
            }

            contentItem: Rectangle {
              implicitWidth: 4
              radius: 2
              color: theme.accent
              opacity: scrollBar.pressed ? 1 : scrollBar.hovered ? 0.9 : 0.65
            }
          }

          delegate: Rectangle {
            id: item

            required property int index
            required property string modelData
            readonly property string entryId: modelData
            readonly property var entry: root.entriesById[entryId]
            readonly property string label: entry?.label || ""
            readonly property string kind: entry?.kind || ""
            readonly property string dimensions: entry?.dimensions || ""
            readonly property bool image: entry?.image || false
            readonly property string size: entry?.size || ""

            readonly property bool selected: ListView.isCurrentItem
            readonly property bool link: !image && /^https?:\/\/[^\s]+$/i.test(label.trim())
            readonly property string cleanLabel: root.displayLabel(item)
            readonly property bool previewVisible: y + height > list.contentY
              && y < list.contentY + list.height
            property bool previewLoaded: false
            property string previewData: ""

            width: list.width - (scrollBar.visible ? scrollBar.width + 6 : 0)
            height: image ? 112 : 64
            radius: 10
            color: !selected && inputIntent.pointerActive && rowMouse.containsMouse
              ? theme.surfaceHover
              : "transparent"
            border.width: 1
            border.color: "transparent"
            clip: true
            scale: rowMouse.pressed ? 0.99 : 1
            z: 2

            Behavior on color {
              MotionColorAnimation { role: MotionNumberAnimation.Feedback }
            }
            Behavior on scale {
              MotionNumberAnimation { role: MotionNumberAnimation.Feedback }
            }

            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.copyItem(item)
            }

            Process {
              running: root.open && item.image && item.previewVisible && !item.previewLoaded
              command: [root.backend, "clipboard", "preview", item.entryId, item.kind]
              stdout: StdioCollector { id: previewOutput }
              onExited: function(code) {
                if (code === 0)
                  item.previewData = previewOutput.text;
                if (code === 0 || item.previewVisible)
                  item.previewLoaded = true;
              }
            }

            RowLayout {
              anchors.fill: parent
              anchors.margins: 10
              spacing: 12

              Rectangle {
                Layout.preferredWidth: item.image ? 168 : 28
                Layout.preferredHeight: item.image ? 92 : 28
                radius: 7
                color: item.image ? theme.surfaceMuted : "transparent"
                border.width: item.image ? 1 : 0
                border.color: theme.border
                clip: true

                Image {
                  id: thumbnail
                  visible: status === Image.Ready
                  anchors.fill: parent
                  anchors.margins: 1
                  source: item.previewData
                    ? "data:image/png;base64," + item.previewData
                    : ""
                  cache: false
                  sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio))
                  sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
                  asynchronous: true
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                }

                ShellSymbol {
                  visible: thumbnail.status !== Image.Ready
                  anchors.centerIn: parent
                  symbol: item.image ? "image" : item.link ? "link" : "document"
                  tint: item.image ? theme.info : theme.textSecondary
                  size: item.image ? 28 : 20
                }

              }

              ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 5

                Text {
                  Layout.fillWidth: true
                  text: item.image ? "Image" : item.cleanLabel
                  textFormat: Text.PlainText
                  color: theme.textPrimary
                  font.family: theme.uiFontFamily
                  font.pixelSize: item.image ? 15 : 13
                  wrapMode: Text.Wrap
                  elide: Text.ElideRight
                  maximumLineCount: item.image ? 1 : 2
                }

                Text {
                  visible: item.image
                  Layout.fillWidth: true
                  text: [item.kind.toUpperCase(), item.dimensions.replace("x", " × "), item.size].filter(Boolean).join(" · ")
                  color: theme.textMuted
                  font.family: theme.uiFontFamily
                  font.pixelSize: 11
                  elide: Text.ElideRight
                }
              }

              Item {
                Layout.preferredWidth: 40
                Layout.fillHeight: true

                IconButton {
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  width: 28
                  height: 28
                  glyph: "trash"
                  visible: item.selected || activeFocus || hovered || (inputIntent.pointerActive && rowMouse.containsMouse)
                  tooltip: "Delete entry"
                  onClicked: root.deleteItem(item)
                }
              }
            }

          }
        }

        Text {
          Layout.fillWidth: true
          Layout.fillHeight: list.count === 0
          visible: root.loading || list.count === 0 || root.message.length > 0
          text: root.message.length > 0 ? root.message : root.loading ? "Loading..." : "Clipboard is empty"
          color: theme.textSecondary
          font.family: theme.uiFontFamily
          font.pixelSize: 13
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }
    }

    Shortcut {
      sequence: "Esc"
      onActivated: root.closePicker()
    }
  }

  component IconButton: ShellButton {
    colors: theme
    property bool danger: false
    accent: danger ? theme.danger : theme.accent
    flatAction: true
  }
}
