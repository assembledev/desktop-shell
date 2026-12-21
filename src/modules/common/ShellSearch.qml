import QtQuick
import "../config"

ShellField {
  id: field
  background: null
  implicitHeight: 44
  leftPadding: 40
  rightPadding: clearButton.visible ? clearButton.width + 6 : 8
  font.pixelSize: Theme.titleSize
  Accessible.name: placeholderText

  ShellSymbol {
    x: 6
    anchors.verticalCenter: parent.verticalCenter
    symbol: "search"
    tint: field.activeFocus ? Theme.accent : Theme.textMuted
    size: 22
  }

  ShellButton {
    id: clearButton
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    visible: field.text.length > 0
    colors: Theme
    glyph: "close"
    tooltip: "Clear search"
    focusPolicy: Qt.NoFocus
    onClicked: { field.clear(); field.forceActiveFocus(); }
  }
}
