import QtQuick
import QtQuick.Controls
import "../common"
import "../config"

ScrollBar {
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
