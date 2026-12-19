import QtQuick

QtObject {
  id: root

  property bool requested: false
  property bool presented: false
  property real progress: 0
  // Show panel content on the first frame; only the scrim fades in.
  readonly property real panelOpacity: requested ? 1 : progress
  property bool animationEnabled: true
  property int enterRole: MotionNumberAnimation.SurfaceEnter
  property real exitSpeedMultiplier: 1
  property int activeRole: MotionNumberAnimation.SurfaceExit
  property real activeSpeedMultiplier: 1
  readonly property bool running: progressAnimation.running

  signal dismissed

  function finishDismiss() {
    if (requested || progress > 0.001 || !presented)
      return;
    presented = false;
    dismissed();
  }

  function snapDismissed() {
    animationEnabled = false;
    progress = 0;
    presented = false;
    animationEnabled = true;
  }

  onRequestedChanged: {
    if (requested) {
      activeRole = enterRole;
      activeSpeedMultiplier = 1;
      presented = true;
      progress = 1;
    } else {
      activeRole = MotionNumberAnimation.SurfaceExit;
      activeSpeedMultiplier = exitSpeedMultiplier;
      progress = 0;
      if (!progressAnimation.running)
        finishDismiss();
    }
  }

  Component.onCompleted: {
    if (requested) {
      activeRole = enterRole;
      activeSpeedMultiplier = 1;
      presented = true;
      progress = 1;
    }
  }

  Behavior on progress {
    enabled: root.animationEnabled
    MotionNumberAnimation {
      id: progressAnimation
      role: root.activeRole
      speedMultiplier: root.activeSpeedMultiplier
      onRunningChanged: {
        if (!running)
          root.finishDismiss();
      }
    }
  }
}
