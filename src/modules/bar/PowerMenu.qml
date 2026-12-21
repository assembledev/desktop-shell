pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "../common"
import "../config"

Scope {
  id: root

  required property var taskHost
  required property var surface
  required property Item trigger
  required property bool hibernateAvailable
  readonly property var screen: surface.screen
  readonly property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property bool open: false
  property bool canHibernate: false

  function cancelTask() { open = false; }
  Component.onDestruction: if (taskHost) taskHost.releaseTask(root)

  MotionTransition {
    id: powerMenuTransition
    enterRole: MotionNumberAnimation.PopoverEnter
    requested: root.open
  }

  // Keep the action under the pointer stable for the whole interaction.
  onOpenChanged: {
    if (open)
      canHibernate = hibernateAvailable;
    else if (taskHost)
      taskHost.releaseTask(root);
  }

  function runAction(action) {
    open = false;
    Quickshell.execDetached(action === "lock" ? [backend, "lock"] : [backend, "internal", "session", action]);
  }

  function movePowerFocus(direction) {
    const actions = powerMenuColumn.children.filter(item => item.visible && item.enabled && item.activeFocusOnTab);
    if (actions.length === 0) return;
    const current = actions.findIndex(item => item.activeFocus);
    const next = current < 0 ? (direction > 0 ? 0 : actions.length - 1) : (current + direction + actions.length) % actions.length;
    actions[next].forceActiveFocus(Qt.TabFocusReason);
  }

  function request(action, keyboard = false) {
    const opening = action === "open" || (action === "toggle" && !open);
    if (opening && taskHost)
      taskHost.requestTask(root, screen);
    powerMenuWindow.keyboardRequested = opening && keyboard;
    open = opening;
    if (opening && keyboard)
      Qt.callLater(() => { if (root.open && powerMenuWindow.keyboardRequested) lockAction.forceActiveFocus(Qt.TabFocusReason); });
  }

  BarPopupPlacement {
    id: powerPlacement
    trigger: root.trigger
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.surface.implicitHeight
    preferredWidth: 226
    gap: Theme.barPopoverGap
    active: root.open
    onAnchorLost: { root.cancelTask(); }
  }

  BarOverlayWindow {
    id: powerMenuWindow
    barSurface: root.surface
    requested: root.open
    presented: powerMenuTransition.presented
    surfaceNamespace: "quickshell:powerMenu"
    popupContent: powerMenuBox
    onDismissRequested: root.cancelTask()

    FocusScope {
      focus: root.open
      Keys.onDownPressed: root.movePowerFocus(1)
      Keys.onUpPressed: root.movePowerFocus(-1)
      anchors.fill: parent

      MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.open = false
      }

      ShellPanel {
        id: powerMenuBox
        clip: true
        width: powerPlacement.width
        height: Math.min(powerMenuColumn.implicitHeight + 20, powerPlacement.maximumHeight)
        x: powerPlacement.x
        y: powerPlacement.y
        opacity: powerMenuTransition.progress
        transform: Translate {
          y: (1 - powerMenuTransition.progress) * -6
        }

        MouseArea {
          anchors.fill: parent
          onClicked: function (mouse) {
            mouse.accepted = true;
          }
        }

        Flickable {
          id: powerFlickable
          anchors.fill: parent
          contentWidth: width
          contentHeight: powerMenuColumn.implicitHeight + 20
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ThemedScrollBar {}
          ColumnLayout {
            id: powerMenuColumn
            x: 10
            y: 10
            width: parent.width - 20
            spacing: 2

            PowerMenuAction {
              id: lockAction
              glyph: "lock"
              title: "Lock"
              glyphColor: Theme.special
              onClicked: root.runAction("lock")
            }

            PowerMenuAction {
              glyph: "moon"
              title: "Sleep"
              glyphColor: Theme.info
              onClicked: root.runAction("sleep")
            }

            PowerMenuAction {
              visible: root.canHibernate
              glyph: "hibernate"
              title: "Hibernate"
              glyphColor: Theme.info
              onClicked: root.runAction("hibernate")
            }

            PowerMenuAction {
              glyph: "refresh"
              title: "Restart"
              glyphColor: Theme.warning
              onClicked: root.runAction("reboot")
            }

            PowerMenuAction {
              glyph: "power"
              title: "Shutdown"
              glyphColor: Theme.danger
              titleColor: Theme.danger
              onClicked: root.runAction("shutdown")
            }
          }
        }
      }
    }

    Shortcut {
      sequence: "Esc"
      onActivated: root.open = false
    }
  }

  component PowerMenuAction: ShellTaskButton {
    id: action
    colors: Theme
    Layout.fillWidth: true
    horizontalPadding: 10
    background: PickerHighlight {
      selected: action.visualFocus
      hovered: action.down || action.hovered
    }
    onActiveFocusChanged: if (activeFocus) {
      const top = y + powerMenuColumn.y;
      powerFlickable.contentY = Math.max(0, Math.min(top, Math.max(powerFlickable.contentY, top + height - powerFlickable.height)));
    }
  }

}
