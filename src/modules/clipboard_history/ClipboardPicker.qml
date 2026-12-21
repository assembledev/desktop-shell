pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../common"
import "../config"

PickerPanel {
  id: root

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property bool open: false
  property bool loading: false
  property bool refreshPending: false
  property int openRevision: 0
  property var entries: []
  property var entriesById: ({})
  property var visibleIds: []
  readonly property var categories: ["All", "Text", "Links", "Images"]
  property int category: 0
  readonly property string query: search.text.toLowerCase().trim()
  property bool inspecting: false
  property string readError: ""
  property string actionError: ""
  readonly property string message: actionError || readError
  readonly property alias actionRunning: action.running
  property bool wipeArmed: false

  modes: categories
  currentMode: category
  resultCount: list.count
  emptyGlyph: readError ? "warning" : query ? "search" : "stack"
  emptyTitle: loading ? "Loading…" : readError ? "History unavailable"
    : query ? "No matches" : !entries.length ? "Clipboard is empty"
    : category === 1 ? "No text entries" : "No " + categories[category].toLowerCase()
  previewHeight: inspecting ? preview.current?.implicitHeight || fullHeight : 0
  actionLabel: "Copy"
  onActionRequested: {
    if (resultCount) copyItem(currentItem());
    else open = false;
  }
  status: !list.count || inspecting ? "" : query || category
    ? list.count + " of " + entries.length
    : list.count + (list.count === 1 ? " item" : " items")
  search.placeholderText: "Search clipboard…"
  onModeRequested: index => { inspecting = false; category = index; }
  onMoveRequested: delta => navigate(delta)
  onSearchKey: event => handleKey(event)

  function reset() {
    replaceEntries([]);
    search.clear();
    category = 0;
    inspecting = false;
    actionError = readError = "";
  }

  onOpenChanged: {
    openRevision++;
    // Watch before reading so a change during startup gets a second read.
    database.path = open ? Quickshell.env("DESKTOP_SHELL_CLIPBOARD_DB") : "";
    if (open) {
      reset();
      refresh(true);
    } else {
      refreshTimer.stop();
      refreshPending = false;
      wipeArmed = false;
      wipeConfirmTimer.stop();
    }
  }

  function replaceEntries(next) {
    const byId = Object.create(null);
    for (const entry of next) {
      entry.category = entry.image ? 3 : /^https?:\/\/\S+$/i.test(entry.label.trim()) ? 2 : 1;
      byId[entry.entryId] = entry;
    }
    entries = next;
    entriesById = byId;
    applyFilter(true);
  }

  function applyFilter(refreshing) {
    const index = list.currentIndex;
    const selected = visibleIds[index];
    const terms = query ? query.split(/\s+/) : [];
    const ids = [];
    for (const entry of entries) {
      if (category && entry.category !== category)
        continue;
      if (terms.length) {
        if (entry.searchText === undefined)
          entry.searchText = (entry.image ? "image " + entry.kind + " " + entry.dimensions + " " + entry.size
                                          : entry.label).toLowerCase();
        if (!terms.every(term => entry.searchText.includes(term)))
          continue;
      }
      ids.push(entry.entryId);
    }
    visibleIds = ids;
    const row = ids.indexOf(selected);
    list.currentIndex = row >= 0 ? row : Math.min(refreshing ? Math.max(index, 0) : 0, ids.length - 1);
    if (!ids.length)
      inspecting = false;
  }

  function filterChanged() {
    wipeArmed = false;
    inspecting = false;
    applyFilter(false);
  }

  onQueryChanged: filterChanged()
  onCategoryChanged: filterChanged()
  onInspectingChanged: if (inspecting) wipeArmed = false

  function currentItem() {
    return entriesById[visibleIds[list.currentIndex]] || null;
  }

  function navigate(delta) {
    if (list.count)
      list.currentIndex = Math.max(0, Math.min(list.count - 1, list.currentIndex + delta));
  }

  function imageDetails(entry) {
    return entry.dimensions.replace("x", " × ") + "   ·   " + entry.size;
  }

  function handleKey(event) {
    const key = event.key;
    const ctrl = event.modifiers & Qt.ControlModifier;
    if (key === Qt.Key_Escape) {
      if (wipeArmed) wipeArmed = false;
      else if (inspecting) inspecting = false;
      else open = false;
    } else if (key === Qt.Key_PageUp || key === Qt.Key_PageDown) {
      preview.current?.scrollPage(key === Qt.Key_PageUp ? -1 : 1);
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      if (!event.isAutoRepeat) copyItem(currentItem());
    } else if (ctrl && key === Qt.Key_D) {
      if (!event.isAutoRepeat) deleteItem(currentItem());
    } else if (ctrl && key === Qt.Key_P) {
      if (!event.isAutoRepeat && currentItem()) inspecting = !inspecting;
    } else {
      return;
    }
    event.accepted = true;
  }

  function refresh(showLoading) {
    if (!open)
      return;
    if (showLoading && !entries.length)
      loading = true;
    if (listProc.running) {
      refreshPending = true;
      return;
    }
    listProc.revision = openRevision;
    listProc.running = true;
  }

  function copyItem(item) {
    if (item?.entryId) runAction("copy", item.entryId);
  }

  function deleteItem(item) {
    if (item?.entryId) runAction("delete", item.entryId);
  }

  function wipe() {
    if (actionRunning) return;
    actionError = "";
    if (wipeArmed) {
      runAction("wipe");
    } else {
      wipeArmed = true;
      wipeConfirmTimer.restart();
    }
  }

  function runAction(operation, entryId) {
    if (actionRunning) return;
    wipeArmed = false;
    actionError = "";
    action.operation = operation;
    action.revision = openRevision;
    const argv = [backend, "clipboard", operation];
    if (entryId) argv.push(entryId);
    action.exec(argv);
  }

  Timer { id: refreshTimer; interval: 100; onTriggered: root.refresh(false) }
  Timer { id: wipeConfirmTimer; interval: 3000; onTriggered: root.wipeArmed = false }

  FileView {
    id: database
    watchChanges: true
    preload: false
    onFileChanged: if (root.open) refreshTimer.restart()
  }

  Process {
    id: listProc
    property int revision: 0
    command: [root.backend, "clipboard", "list"]
    stdout: StdioCollector { id: output }
    onExited: function(code, status) {
      if (revision === root.openRevision) {
        root.loading = false;
        try {
          const next = code === 0 && status === 0 ? JSON.parse(output.text) : null;
          if (!Array.isArray(next)) throw new Error();
          root.replaceEntries(next);
          root.readError = "";
        } catch (error) {
          root.replaceEntries([]);
          root.readError = "Failed to read clipboard";
        }
      }
      if (root.refreshPending) {
        root.refreshPending = false;
        Qt.callLater(() => root.refresh(false));
      }
    }
  }

  Process {
    id: action
    property string operation
    property int revision
    property bool didStart: false
    readonly property string failure: operation === "wipe" ? "Failed to wipe clipboard history"
      : "Failed to " + operation + " clipboard entry"
    onStarted: didStart = true
    onRunningChanged: {
      if (!running) {
        if (!didStart && revision === root.openRevision)
          root.actionError = failure;
        didStart = false;
      }
    }
    onExited: function(code, status) {
      if (revision !== root.openRevision) return;
      if (code !== 0 || status !== 0)
        root.actionError = failure;
      else if (operation === "copy")
        root.open = false;
      if (operation !== "copy")
        root.refresh(false);
    }
  }

  actions: [
    Tool {
      visible: !!root.readError
      glyph: "refresh"
      tooltip: "Retry reading clipboard history"
      onClicked: root.refresh(true)
    },
    Tool {
      glyph: "trash"
      visible: root.entries.length > 0 && !root.inspecting
      label: root.wipeArmed ? "Clear all " + root.entries.length + "?" : root.width >= 420 ? "Clear all" : ""
      tooltip: root.wipeArmed ? "Click again to clear all history" : "Clear all history"
      accent: root.wipeArmed || hovered ? Theme.danger : Theme.textMuted
      enabled: !root.actionRunning
      onClicked: root.wipe()
    }
  ]

  navigation: [
    Tool {
      visible: root.inspecting
      glyph: "back"
      label: "Back"
      accent: Theme.accentHover
      onClicked: root.inspecting = false
    },

    Text {
      readonly property var entry: root.inspecting ? root.currentItem() : null
      visible: root.inspecting
      Layout.fillWidth: true
      Layout.leftMargin: 10
      text: entry?.image ? entry.kind.toUpperCase() + "   ·   " + root.imageDetails(entry)
        : entry?.category === 2 ? "Link preview" : "Text preview"
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.detailSize
    },

    Text {
      visible: root.inspecting
      text: (list.currentIndex + 1) + " of " + list.count
      color: Theme.textMuted
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.detailSize
    },
    Tool {
      visible: root.inspecting
      glyph: "up"
      tooltip: "Previous entry"
      enabled: list.currentIndex > 0
      onClicked: root.navigate(-1)
    },
    Tool {
      visible: root.inspecting
      glyph: "down"
      tooltip: "Next entry"
      enabled: list.currentIndex + 1 < list.count
      onClicked: root.navigate(1)
    }
  ]

  ListView {
    id: list
    readonly property var thumbnails: []
    anchors.fill: parent
    visible: !root.inspecting && count > 0
    clip: true
    reuseItems: true
    cacheBuffer: 0
    keyNavigationEnabled: false
    interactive: contentHeight > height
    boundsBehavior: Flickable.StopAtBounds
    highlightMoveDuration: 0
    model: ScriptModel { values: root.visibleIds }
    ScrollBar.vertical: ThemedScrollBar {}

    delegate: Item {
      id: row
      required property int index
      required property string modelData
      readonly property string entryId: modelData
      readonly property var entry: root.entriesById[entryId]
      readonly property bool selected: ListView.isCurrentItem
      readonly property bool hovered: hover.hovered && root.pointerActive
      readonly property bool image: entry?.image ?? false
      readonly property bool link: entry?.category === 2
      readonly property string label: (entry?.label ?? "").trim().replace(/\s+/g, " ")
      readonly property bool swatch: /^#([a-f0-9]{3}|[a-f0-9]{6})$/i.test(label)
      property bool pooled: false
      ListView.onPooled: pooled = true
      ListView.onReused: pooled = false
      width: list.width - (list.contentHeight > list.height ? 10 : 0)
      height: root.rowHeight

      PickerHighlight { selected: row.selected; hovered: row.hovered }
      HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
      MouseArea {
        anchors.fill: parent
        onClicked: root.copyItem(row.entry)
      }

      Item {
        id: icon
        anchors.verticalCenter: parent.verticalCenter
        x: 8
        width: 52
        height: 36
        ShellSymbol {
          visible: !row.swatch && !row.image
          anchors.centerIn: parent
          symbol: row.link ? "link" : "document"
          tint: row.link ? Theme.info : Theme.textMuted
          size: 19
        }
        Rectangle {
          visible: row.swatch
          anchors.centerIn: parent
          width: 21
          height: 21
          radius: Theme.controlRadius
          color: row.swatch ? row.label : "transparent"
          border.color: Theme.border
        }
        Loader {
          anchors.fill: parent
          active: row.image && !row.pooled && root.open
          sourceComponent: ClipboardPreview {
            entry: row.entry
            backend: root.backend
            queue: list.thumbnails
          }
        }
      }

      Column {
        anchors {
          left: icon.right; leftMargin: 12
          right: parent.right; rightMargin: 82
          verticalCenter: parent.verticalCenter
        }
        spacing: 2
        Text {
          width: parent.width
          text: row.image ? row.entry.kind.toUpperCase() + " image" : row.label
          textFormat: Text.PlainText
          color: row.selected ? Theme.textPrimary : Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.resultSize
          maximumLineCount: row.link ? 1 : 2
          wrapMode: row.link ? Text.NoWrap : Text.Wrap
          elide: row.link ? Text.ElideMiddle : Text.ElideRight
        }
        Text {
          visible: row.image
          width: parent.width
          text: row.image ? root.imageDetails(row.entry) : ""
          textFormat: Text.PlainText
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
          elide: Text.ElideRight
        }
      }

      Loader {
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        active: row.hovered || row.selected
        sourceComponent: Row {
          spacing: 2
          Tool {
            glyph: "eye"
            tooltip: "Preview  ·  Ctrl+P"
            onClicked: { list.currentIndex = row.index; root.inspecting = true; }
          }
          Tool {
            glyph: "trash"
            tooltip: "Delete entry  ·  Ctrl+D"
            accent: hovered ? Theme.danger : Theme.textMuted
            onClicked: root.deleteItem(row.entry)
          }
        }
      }
    }
  }

  Repeater {
    id: preview
    property ClipboardPreview current: null
    onItemAdded: (index, item) => current = item
    model: ScriptModel { values: root.inspecting && root.currentItem() ? [root.currentItem().entryId] : [] }
    delegate: ClipboardPreview {
      required property string modelData
      anchors.fill: list
      entry: root.entriesById[modelData]
      backend: root.backend
      large: true
    }
  }

  hints: [
    Text {
      visible: root.message !== ""
      text: root.message
      color: Theme.danger
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.bodySize
      elide: Text.ElideRight
      Layout.fillWidth: true
    },
    KeyHint { keys: "Esc"; label: "Back"; visible: !root.message && root.inspecting },
    KeyHint { keys: "↑ ↓"; label: "Move"; visible: !root.message && list.count > 1 && root.width >= 520 },
    KeyHint { keys: "Tab"; label: "Filter"; visible: !root.message && !root.inspecting && root.entries.length > 0 },
    KeyHint { keys: "Ctrl + P"; label: "Preview"; visible: !root.message && list.visible && root.width >= 380 },
    KeyHint { keys: "Ctrl + D"; label: "Delete"; visible: !root.message && list.count && root.width >= 620 },
    Item { Layout.fillWidth: true; visible: !root.message }
  ]

  component Tool: ShellButton {
    colors: Theme
    flatAction: true
    focusPolicy: Qt.NoFocus
    accent: hovered ? Theme.textPrimary : Theme.textMuted
  }

}
