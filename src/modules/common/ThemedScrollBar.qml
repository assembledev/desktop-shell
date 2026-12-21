import QtQuick
import QtQuick.Controls
import "../config"

ScrollBar {
  id: scrollBar
  policy: ScrollBar.AsNeeded
  width: 6
  padding: 0
  minimumSize: 0.1
  readonly property bool engaged: active || hovered || pressed
  visible: size < 1
  opacity: engaged ? 0.85 : 0.4

  background: Rectangle {
    color: "transparent"
  }

  contentItem: Rectangle {
    implicitWidth: 4
    radius: 2
    color: scrollBar.engaged ? Theme.accent : Theme.textMuted
  }

  Behavior on opacity {
    MotionNumberAnimation {
      role: MotionNumberAnimation.Feedback
    }
  }
}
