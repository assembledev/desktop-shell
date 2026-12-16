import QtQuick
import "../common"

QtObject {
  id: feedback

  required property bool hovered
  required property bool pressed

  // Animate artwork only. Labels, hit areas and popup anchors stay put.
  property real iconScale: pressed ? 0.9 : hovered ? 1.1 : 1

  Behavior on iconScale {
    MotionNumberAnimation {
      role: feedback.pressed ? MotionNumberAnimation.Feedback : MotionNumberAnimation.FocusTravel
    }
  }
}
