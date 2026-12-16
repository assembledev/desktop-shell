import QtQuick
import "../common"
import "../config"

Rectangle {
  required property bool hovered
  required property bool pressed
  property color tint: Theme.accent
  property real idleOpacity: 0

  anchors.centerIn: parent
  width: parent.width
  height: Math.min(parent.height, 28)
  radius: Theme.controlRadius
  color: tint
  opacity: pressed ? 0.26 : hovered ? 0.14 : idleOpacity
  z: -1

  Behavior on opacity {
    MotionNumberAnimation { role: MotionNumberAnimation.Feedback }
  }
}
