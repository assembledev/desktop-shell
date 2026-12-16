import QtQuick
import "../common"
import "../config"

QtObject {
  id: feedback

  required property bool hovered
  required property bool pressed
  property color restingColor: Theme.textPrimary

  // Animate artwork only. Labels, hit areas and popup anchors stay put.
  property real iconScale: pressed ? 0.9 : hovered ? 1.1 : 1
  property color foreground: pressed ? Theme.accent : hovered ? Theme.accentHover : restingColor

  Behavior on iconScale {
    MotionNumberAnimation {
      role: feedback.pressed ? MotionNumberAnimation.Feedback : MotionNumberAnimation.FocusTravel
    }
  }

  Behavior on foreground {
    MotionColorAnimation {}
  }
}
