import QtQuick
import QtQuick.Controls

Switch {
  id: control
  required property var colors
  property string glyph: ""
  property bool busy: false
  property color accent: colors.accent
  // The backend owns checked; activation only requests a state change.
  checkable: false
  Accessible.role: Accessible.CheckBox
  Accessible.checked: checked
  Accessible.name: text
  Keys.onReturnPressed: event => { if (!event.isAutoRepeat) control.click(); }
  Keys.onEnterPressed: event => { if (!event.isAutoRepeat) control.click(); }
  focusPolicy: Qt.StrongFocus
  hoverEnabled: true
  implicitWidth: 42
  implicitHeight: 32
  padding: 0
  indicator: Rectangle {
    width: 36
    height: 22
    x: control.width - width - 3
    y: (control.height - height) / 2
    radius: 11
    color: control.checked ? control.accent : control.colors.border
    opacity: control.enabled ? 1 : .5
    Rectangle {
      width: 18
      height: 18
      radius: 9
      x: control.checked ? 16 : 2
      y: 2
      color: control.colors.textPrimary
      opacity: control.busy ? .6 : 1
    }
    Rectangle {
      anchors.fill: parent
      anchors.margins: -3
      color: "transparent"
      radius: 14
      border.color: control.colors.accent
      border.width: 2
      visible: control.visualFocus
    }
  }
  contentItem: Item {
    visible: control.text.length > 0
    ShellSymbol {
      id: glyph
      width: 30
      anchors.verticalCenter: parent.verticalCenter
      symbol: control.glyph
      tint: control.colors.textSecondary
      size: 19
    }
    Text {
      anchors.left: glyph.right
      anchors.leftMargin: 8
      anchors.right: parent.right
      anchors.rightMargin: 46
      anchors.verticalCenter: parent.verticalCenter
      text: control.text
      font.family: control.colors.uiFontFamily
      font.weight: Font.Medium
      font.pixelSize: 14
      color: control.colors.textPrimary
      elide: Text.ElideRight
    }
  }
  HoverHandler { cursorShape: Qt.PointingHandCursor }
}
