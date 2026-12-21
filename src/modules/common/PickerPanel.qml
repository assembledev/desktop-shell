pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../config"

ShellPanel {
  id: panel

  default property alias content: viewport.data
  property alias search: field
  property alias actions: header.data
  property alias navigation: tabs.data
  property alias hints: hintsRow.data
  property alias status: countLabel.text
  required property var modes
  required property int currentMode
  required property int resultCount
  required property string emptyTitle
  required property string actionLabel
  signal actionRequested()
  property string emptyGlyph: "search"
  property int previewHeight: 0
  signal modeRequested(int index)
  readonly property alias pointerActive: intent.pointerActive
  signal moveRequested(int delta)
  signal searchKey(var event)

  function focusSearch() {
    intent.claimKeyboard();
    field.forceActiveFocus();
  }

  InputIntent { id: intent }

  readonly property int rowHeight: 50
  readonly property int chrome: header.height + tabs.height + footer.height + 16
  readonly property int capacity: Math.max(1, Math.min(8, Math.floor((parent.height - 32 - chrome) / rowHeight)))
  readonly property int fullHeight: chrome + capacity * rowHeight

  width: Math.min(704, parent.width - 32)
  height: Math.min(parent.height - 32, fullHeight, chrome + (previewHeight || rowHeight * (resultCount || 3)))
  anchors.horizontalCenter: parent.horizontalCenter
  // Only the bottom edge moves when a search narrows the list.
  y: Math.max(16, Math.round((parent.height - fullHeight) / 2))
  clip: true

  MouseArea { anchors.fill: parent }

  RowLayout {
    id: header
    anchors { left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 12 }
    height: 60
    spacing: 8

    ShellSearch {
      id: field
      Layout.fillWidth: true
      focus: true
      Keys.onPressed: event => {
        intent.claimKeyboard();
        const key = event.key;
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (key === Qt.Key_Up || (ctrl && key === Qt.Key_K)) {
          panel.moveRequested(-1);
        } else if (key === Qt.Key_Down || (ctrl && key === Qt.Key_J)) {
          panel.moveRequested(1);
        } else if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
          const step = key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1;
          panel.modeRequested((panel.currentMode + step + panel.modes.length) % panel.modes.length);
        } else if (!text && (key === Qt.Key_Home || key === Qt.Key_End)) {
          panel.moveRequested(key === Qt.Key_Home ? -panel.resultCount : panel.resultCount);
        } else if (!panel.previewHeight && (key === Qt.Key_PageUp || key === Qt.Key_PageDown)) {
          panel.moveRequested(key === Qt.Key_PageUp ? -panel.capacity : panel.capacity);
        } else {
          panel.searchKey(event);
          return;
        }
        event.accepted = true;
      }
    }
  }

  RowLayout {
    id: tabs
    anchors { top: header.bottom; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 20 }
    height: 38
    spacing: 2

    Repeater {
      model: panel.modes
      delegate: ShellButtonBase {
        id: tab
        required property int index
        required property string modelData
        readonly property bool selected: panel.currentMode === index
        visible: !panel.previewHeight
        Layout.fillHeight: true
        text: modelData
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        horizontalPadding: panel.width < 420 ? 6 : 12
        verticalPadding: 0
        Accessible.role: Accessible.PageTab
        Accessible.selected: selected
        Accessible.name: text
        onClicked: { panel.modeRequested(index); panel.focusSearch(); }
        contentItem: Text {
          text: tab.text
          color: tab.selected ? Theme.accentHover : tab.hovered ? Theme.textPrimary : Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.bodySize
          font.weight: Font.Medium
          verticalAlignment: Text.AlignVCenter
          horizontalAlignment: Text.AlignHCenter
        }
        background: Item {
          Rectangle {
            visible: tab.selected
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 6; rightMargin: 6 }
            height: 2
            radius: 1
            color: Theme.accent
          }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
      }
    }

    Text {
      id: countLabel
      visible: !panel.previewHeight
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideLeft
      color: Theme.textMuted
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.detailSize
    }
  }

  Rectangle {
    y: tabs.y + tabs.height
    x: 1
    width: parent.width - 2
    height: 1
    color: Theme.borderSubtle
  }

  Item {
    id: viewport
    anchors {
      left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10
      top: tabs.bottom; bottom: footer.top; topMargin: 8; bottomMargin: 8
    }
  }

  Column {
    visible: !panel.resultCount
    anchors.centerIn: viewport
    width: viewport.width
    spacing: 8

    ShellSymbol {
      anchors.horizontalCenter: parent.horizontalCenter
      symbol: panel.emptyGlyph
      tint: Theme.textMuted
      size: 28
    }
    PanelTitle {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      text: panel.emptyTitle
      section: true
    }
  }

  Rectangle {
    x: 1
    y: footer.y
    width: parent.width - 2
    height: 1
    color: Theme.borderSubtle
  }

  RowLayout {
    id: footer
    anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 12 }
    height: 46
    spacing: 12

    RowLayout {
      id: hintsRow
      Layout.fillWidth: true
      spacing: 24
    }

    ShellButtonBase {
      id: action
      text: panel.resultCount ? panel.actionLabel : "Close"
      focusPolicy: Qt.NoFocus
      hoverEnabled: true
      horizontalPadding: 10
      verticalPadding: 5
      onClicked: panel.actionRequested()
      contentItem: Row {
        KeyHint {
          keys: panel.resultCount ? "Enter" : "Esc"
          label: action.text
          primary: true
        }
      }
      background: Rectangle {
        radius: Theme.controlRadius
        color: action.hovered ? Theme.surfaceHover : "transparent"
      }
      HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
  }
}
