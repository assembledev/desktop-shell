pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() {
    closeSheet();
    surfaceTransition.snapDismissed();
  }
  onOpenChanged: { if (!open && taskHost) taskHost.releaseTask(root); }

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.closeSheet()
  }
  MotionTransition {
    id: surfaceTransition
    requested: root.open
  }

  property string hotkeysPath: Quickshell.env("DESKTOP_SHELL_CONFIG")
  property bool open: false
  property var entries: []
  property var categories: []
  property string message: ""

  readonly property var categoryOrder: [
    "Shell",
    "Windows",
    "Workspaces",
    "Apps",
    "Utilities"
  ]
  readonly property var columnOrder: [
    ["Shell", "Utilities"],
    ["Windows"],
    ["Apps", "Workspaces"]
  ]

  function openSheet() {
    if (!placement.capture())
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    viewport.contentY = 0;
    open = true;
  }

  function closeSheet() {
    open = false;
  }

  function toggleSheet() {
    if (open && placement.matches())
      closeSheet();
    else
      openSheet();
  }

  function loadHotkeys(raw) {
    try {
      const parsed = JSON.parse(raw);
      const hotkeys = Array.isArray(parsed)
        ? parsed
        : (parsed?.integrations?.hotkeys || []);
      entries = hotkeys.filter(function(item) {
        return item && !item.hidden && String(item.key || "").length > 0 && String(item.title || "").length > 0;
      });
      message = "";
    } catch (error) {
      entries = [];
      message = "Failed to read hotkeys";
      console.error("cheatsheet: JSON parse failed: " + error);
    }

    buildCategories();
  }

  function orderCategory(name) {
    const index = categoryOrder.indexOf(name);
    return index >= 0 ? index : categoryOrder.length + 1;
  }

  function buildCategories() {
    const groups = {};
    const merged = {};

    for (const entry of entries) {
      const category = String(entry.category || "Other");
      const mergeKey = category + "\u0000" + String(entry.title || "") + "\u0000" + String(entry.description || "");

      if (!merged[mergeKey]) {
        merged[mergeKey] = {
          category: category,
          title: entry.title,
          description: entry.description || "",
          keys: [],
          displayKeys: []
        };
      }

      merged[mergeKey].keys.push(entry.key);
    }

    for (const key in merged) {
      const entry = merged[key];
      const category = entry.category;
      entry.displayKeys = compactKeys(entry.keys);
      if (!groups[category])
        groups[category] = [];
      groups[category].push(entry);
    }

    categories = Object.keys(groups).sort(function(a, b) {
      const order = orderCategory(a) - orderCategory(b);
      return order !== 0 ? order : a.localeCompare(b);
    }).map(function(name) {
      return { name: name, entries: groups[name] };
    });
  }

  function categoryByName(name) {
    for (const category of categories) {
      if (category.name === name)
        return category;
    }
    return null;
  }

  function columnCategories(column) {
    const result = [];
    for (const name of columnOrder[column]) {
      const category = categoryByName(name);
      if (category)
        result.push(category);
    }
    if (column === 2) {
      for (const category of categories) {
        if (categoryOrder.indexOf(category.name) < 0)
          result.push(category);
      }
    }
    return result;
  }

  function keyPrefixAndTail(key) {
    const parts = String(key || "").split(" + ");
    if (parts.length === 0)
      return null;

    return {
      prefix: parts.slice(0, parts.length - 1).join(" + "),
      tail: parts[parts.length - 1]
    };
  }

  function numericTail(tail) {
    const value = String(tail || "");
    let match = value.match(/^F([0-9]+)$/);
    if (match)
      return { kind: "F", number: Number(match[1]), width: 0 };

    match = value.match(/^([0-9]+)$/);
    if (match)
      return { kind: "", number: Number(match[1]), width: value.length };

    return null;
  }

  function compactKeys(keys) {
    const byPrefixAndKind = {};
    const passthrough = [];

    for (const key of keys) {
      const parsed = keyPrefixAndTail(key);
      const tail = parsed ? numericTail(parsed.tail) : null;

      if (!parsed || !tail) {
        passthrough.push(key);
        continue;
      }

      const groupKey = parsed.prefix + "\u0000" + tail.kind + "\u0000" + tail.width;
      if (!byPrefixAndKind[groupKey]) {
        byPrefixAndKind[groupKey] = {
          prefix: parsed.prefix,
          kind: tail.kind,
          width: tail.width,
          numbers: []
        };
      }

      byPrefixAndKind[groupKey].numbers.push(tail.number);
    }

    const compacted = [];
    for (const groupKey in byPrefixAndKind) {
      const group = byPrefixAndKind[groupKey];
      const numbers = group.numbers.sort(function(a, b) { return a - b; });
      let start = numbers[0];
      let end = numbers[0];

      function pushRange(from, to) {
        const left = group.kind + String(from).padStart(group.width, "0");
        const right = group.kind + String(to).padStart(group.width, "0");
        const tail = from === to ? left : left + "-" + right;
        compacted.push(group.prefix.length > 0 ? group.prefix + " + " + tail : tail);
      }

      for (let i = 1; i < numbers.length; i++) {
        if (numbers[i] === end + 1) {
          end = numbers[i];
          continue;
        }

        pushRange(start, end);
        start = numbers[i];
        end = numbers[i];
      }

      pushRange(start, end);
    }

    return compacted.concat(passthrough);
  }

  function displayKeyToken(token) {
    const value = String(token || "");
    const map = {
      "SUPER": "Super",
      "Super_L": "Left Super",
      "Super_R": "Right Super",
      "SPACE": "Space",
      "ALT": "Alt",
      "ALT_L": "Left Alt",
      "ALT_R": "Right Alt",
      "CTRL": "Ctrl",
      "SHIFT": "Shift",
      "Slash": "/",
      "apostrophe": "'",
      "left": "←",
      "right": "→",
      "up": "↑",
      "down": "↓",
      "mouse:272": "LMB",
      "mouse:273": "RMB"
    };

    return map[value] || value;
  }

  function displayKey(key) {
    return String(key || "").split(" + ").map(displayKeyToken).join(" + ");
  }

  Component.onCompleted: {
    if (hotkeysPath.length === 0)
      message = "No hotkey source";
  }

  FileView {
    path: root.hotkeysPath
    preload: true
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.loadHotkeys(text())
    onLoadFailed: function() {
      root.entries = [];
      root.message = "Failed to read hotkeys";
      root.buildCategories();
    }
  }

  function keys(entry) {
    const displayed = entry.displayKeys;
    const parts = displayed.map(function(key) { return root.keyPrefixAndTail(key); });
    const arrows = ["left", "up", "down", "right"];
    if (parts.length === 4 && parts.every(function(part) { return part.prefix === parts[0].prefix; })
        && arrows.every(function(arrow) { return parts.some(function(part) { return part.tail === arrow; }); }))
      return root.displayKey(parts[0].prefix) + " + ← ↑ ↓ →";
    return displayed.map(function(key) {
      return root.displayKey(key).replace(/(F?\d+)-(F?\d+)/g, "$1–$2");
    }).join("\n");
  }
  component ReferenceText: Text {
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.detailSize
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
  }
  component KeyFirstAction: Item {
    id: action
    required property var entry
    implicitHeight: Math.max(36, Math.max(chord.implicitHeight, title.implicitHeight) + 12)
    Column {
      id: chord
      width: Math.min(154, action.width * 0.46)
      y: 6
      spacing: 6
      Repeater {
        model: root.keys(action.entry).split("\n")
        delegate: KeyHint {
          required property string modelData
          width: chord.width
          keys: modelData
        }
      }
    }
    ReferenceText {
      id: title
      x: chord.width + 12
      y: chord.y
      height: Math.max(22, implicitHeight)
      verticalAlignment: Text.AlignVCenter
      width: parent.width - x
      text: action.entry.title
      color: Theme.textSecondary
    }
  }
  component SectionHeading: Item {
    id: heading
    required property string label
    implicitHeight: 44
    PanelTitle { width: parent.width; section: true; text: heading.label }
    Rectangle {
      y: 28
      width: parent.width
      height: 1
      color: Theme.borderMuted
    }
  }
  component KeyFirstSection: Column {
    id: section
    required property var group
    SectionHeading { width: parent.width; label: section.group.name }
    Repeater {
      model: section.group.entries
      delegate: KeyFirstAction {
        required property var modelData
        width: section.width
        entry: modelData
      }
    }
  }

  PanelWindow {
    id: window
    screen: placement.screen
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.namespace: "quickshell:cheatsheet"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open
      ? WlrKeyboardFocus.Exclusive
      : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Theme.surfaceScrim
      opacity: surfaceTransition.progress
      MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.closeSheet()
      }
    }

    ShellPanel {
      id: panel
      width: Math.min(1200, window.width - 56)
      height: Math.min(window.height - 56, Math.max(240, contentColumns.implicitHeight + 108))
      anchors.centerIn: parent
      clip: true
      opacity: surfaceTransition.panelOpacity
      MouseArea {
        anchors.fill: parent
        onClicked: function(mouse) { mouse.accepted = true; }
      }

      RowLayout {
        x: 24
        y: 20
        width: parent.width - 48
        spacing: 16
        PanelTitle { text: "Shortcuts" }
        ShellButton {
          colors: Theme
          glyph: "close"
          tooltip: "Close shortcuts"
          flatAction: true
          enabled: root.open
          onClicked: root.closeSheet()
        }
      }
      Rectangle {
        x: 24
        y: 64
        width: parent.width - 48
        height: 1
        color: Theme.borderMuted
      }

      Flickable {
        id: viewport
        x: 24
        y: 84
        width: parent.width - 40
        height: parent.height - y - 24
        contentHeight: contentColumns.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        focus: true
        visible: root.categories.length > 0 && !root.message
        ScrollBar.vertical: ThemedScrollBar {}
        Keys.onPressed: event => {
          const bottom = Math.max(0, contentHeight - height);
          if (event.key === Qt.Key_PageDown) contentY = Math.min(bottom, contentY + height);
          else if (event.key === Qt.Key_PageUp) contentY = Math.max(0, contentY - height);
          else if (event.key === Qt.Key_Home) contentY = 0;
          else if (event.key === Qt.Key_End) contentY = bottom;
          else return;
          event.accepted = true;
        }

        Row {
          id: contentColumns
          readonly property int columns: Math.max(1, Math.min(3, Math.floor(width / 340)))
          width: viewport.width - 12
          spacing: 24
          Repeater {
            model: contentColumns.columns
            delegate: Column {
              id: referenceColumn
              required property int index
              width: (contentColumns.width + contentColumns.spacing) / contentColumns.columns - contentColumns.spacing
              spacing: 24
              Repeater {
                model: contentColumns.columns === 3 ? root.columnCategories(referenceColumn.index)
                  : root.categories.filter((group, i) => i % contentColumns.columns === referenceColumn.index)
                delegate: KeyFirstSection {
                  required property var modelData
                  width: referenceColumn.width
                  group: modelData
                }
              }
            }
          }
        }
      }
      ReferenceText {
        anchors.centerIn: parent
        width: parent.width - 48
        visible: root.categories.length === 0 || root.message.length > 0
        text: root.message.length > 0 ? root.message : "No shortcuts"
        color: Theme.textSecondary
        horizontalAlignment: Text.AlignHCenter
      }
    }
    Shortcut {
      sequence: "Esc"
      enabled: root.open
      onActivated: root.closeSheet()
    }
  }
}
