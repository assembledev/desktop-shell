import QtQuick
import "../config"

Rectangle {
  required property bool selected
  required property bool hovered
  anchors.fill: parent
  anchors.topMargin: 1
  anchors.bottomMargin: 1
  radius: Theme.controlRadius
  color: selected ? Qt.alpha(Theme.accent, 0.16) : hovered ? Theme.surfaceHover : "transparent"

  Rectangle {
    visible: parent.selected
    anchors.verticalCenter: parent.verticalCenter
    width: 3
    height: 24
    radius: 2
    color: Theme.accent
  }
}
