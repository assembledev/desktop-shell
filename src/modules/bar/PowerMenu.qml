pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../common"
import "../config"

Scope {
  id: root

  required property var taskHost
  required property var surface
  required property Item trigger
  required property bool hasBattery
  readonly property var screen: surface.screen
  readonly property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  property bool open: false
  property bool canHibernate: false

  function cancelTask() { open = false; }
  Component.onDestruction: if (taskHost) taskHost.releaseTask(root)

  MotionTransition {
    id: powerMenuTransition
    requested: root.open
  }

  onOpenChanged: {
    if (open) {
      canHibernate = false;
      if (hasBattery)
        powerCapabilities.running = true;
    }
    if (!open && taskHost)
      taskHost.releaseTask(root);
  }

  Process {
    id: powerCapabilities
    command: [root.backend, "bar", "session", "capabilities"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.canHibernate = JSON.parse(text).hibernate === true; }
        catch (error) { root.canHibernate = false; }
      }
    }
  }

  function runAction(action) {
    open = false;
    Quickshell.execDetached(action === "lock" ? [backend, "lock"] : [backend, "bar", "session", action]);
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
      id: powerLayer
      focus: root.open
      Keys.onDownPressed: root.movePowerFocus(1)
      Keys.onUpPressed: root.movePowerFocus(-1)
      anchors.fill: parent

      MouseArea {
        anchors.fill: parent
        enabled: root.open
        onClicked: root.open = false
      }

      Rectangle {
        id: powerMenuBox
        clip: true
        width: powerPlacement.width
        height: Math.min(powerMenuColumn.implicitHeight + 26, powerPlacement.maximumHeight)
        x: powerPlacement.x
        y: powerPlacement.y
        radius: 12
        color: Theme.surface
        border.color: Theme.borderSubtle
        border.width: 1
        opacity: powerMenuTransition.progress
        scale: 0.9 + powerMenuTransition.progress * 0.1
        transformOrigin: Item.Top
        transform: Translate {
          y: (1 - powerMenuTransition.progress) * -10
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
          contentHeight: powerMenuColumn.implicitHeight + 26
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
          ColumnLayout {
            id: powerMenuColumn
            x: 10
            y: 13
            width: parent.width - 20
            spacing: 5

            PowerMenuAction {
              id: lockAction
              iconText: ""
              label: "Lock"
              accent: Theme.special
              onClicked: root.runAction("lock")
            }

            PowerMenuAction {
              iconText: "󰤄"
              label: "Sleep"
              accent: Theme.info
              onClicked: root.runAction("sleep")
            }

            PowerMenuAction {
              visible: root.hasBattery && root.canHibernate
              iconText: "󰒲"
              label: "Hibernate"
              accent: Theme.info
              onClicked: root.runAction("hibernate")
            }

            PowerMenuAction {
              iconText: ""
              label: "Restart"
              accent: Theme.warning
              onClicked: root.runAction("restart")
            }

            PowerMenuAction {
              iconText: ""
              label: "Shutdown"
              accent: Theme.danger
              danger: true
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

  component PowerMenuAction: PowerAction {
    colors: Theme
    onActiveFocusChanged: if (activeFocus) {
      const top = y + powerMenuColumn.y;
      powerFlickable.contentY = Math.max(0, Math.min(top, Math.max(powerFlickable.contentY, top + height - powerFlickable.height)));
    }
  }

}
