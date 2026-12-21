pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "../common"
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { closeDetails(); }
  onOpenChanged: { if (!open && taskHost) taskHost.releaseTask(root); }

  required property var controller
  required property var barSurface
  property string controlId: ""
  property bool open: false
  property Item popupAnchor: null
  readonly property var control: controller.controls.find(item => item.id === controlId) || null
  readonly property var current: controller.status(control)
  readonly property var profiles: controller.profiles(control)
  readonly property var screen: placement.screen
  readonly property alias surface: window

  ScreenPlacement { id: placement; configuration: ShellConfig; onRemoved: root.closeDetails() }
  MotionTransition {
    id: transition
    enterRole: MotionNumberAnimation.PopoverEnter
    requested: root.open
  }

  function openDetails(controlId, screen, trigger) {
    if (!controller.controls.some(item => item.id === controlId) || !placement.capture(screen)) return;
    if (taskHost) taskHost.requestTask(root, placement.screen);
    root.controlId = controlId;
    popupAnchor = trigger || barSurface?.popupTrigger?.(controlId) || null;
    window.keyboardRequested = screen === undefined;
    open = true;
    controller.statusRequested(controlId);
    if (window.keyboardRequested)
      Qt.callLater(() => choices.itemAt(0)?.forceActiveFocus());
  }
  function closeDetails() { open = false; }
  function toggleDetails(controlId, screen, trigger) {
    if (open && root.controlId === controlId && placement.matches(screen)) closeDetails();
    else openDetails(controlId, screen, trigger);
  }
  onControlChanged: { if (open && !control) closeDetails(); }

  BarPopupPlacement {
    id: popupPlacement
    trigger: root.popupAnchor
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barSurface?.height || 0
    preferredWidth: 320
    gap: Theme.barPopoverGap
    active: root.open
    onAnchorLost: root.closeDetails()
  }

  BarOverlayWindow {
    id: window
    barSurface: root.barSurface
    targetScreen: root.screen
    requested: root.open
    presented: transition.presented
    surfaceNamespace: "quickshell:network-profiles"
    popupContent: panel
    onDismissRequested: root.closeDetails()

    MouseArea { anchors.fill: parent; enabled: root.open; onClicked: root.closeDetails() }
    FocusScope {
      anchors.fill: parent
      focus: root.open
      Shortcut { sequence: "Esc"; enabled: root.open; onActivated: root.closeDetails() }
      ShellPanel {
        id: panel
        x: popupPlacement.x
        y: popupPlacement.y
        width: popupPlacement.width
        height: Math.min(content.implicitHeight + 32, popupPlacement.maximumHeight)
        clip: true
        opacity: transition.progress
        transform: Translate { y: (1 - transition.progress) * -6 }
        MouseArea { anchors.fill: parent; onClicked: mouse => mouse.accepted = true }
        Flickable {
          anchors.fill: parent
          contentWidth: width
          contentHeight: content.implicitHeight + 32
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ThemedScrollBar {}
          ColumnLayout {
            id: content
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 6
            RowLayout {
              Layout.fillWidth: true
              spacing: 10
              Layout.preferredHeight: 36
              PanelTitle { text: (root.control?.label || root.controlId) + " profiles" }
              ShellButton { colors: Theme; glyph: "close"; tooltip: "Close profiles"; onClicked: root.closeDetails() }
            }
            Repeater {
              id: choices
              model: root.profiles
              delegate: ShellChoice {
                required property var modelData
                title: modelData.label
                active: root.current.selectedProfile === modelData.id
                enabled: !root.current.busy
                onClicked: root.controller.selectProfile(root.control, modelData.id)
              }
            }
            Text {
              Layout.fillWidth: true
              visible: Boolean(root.current.error)
              text: String(root.current.error || "")
              color: Theme.danger
              font.family: Theme.uiFontFamily
              font.pixelSize: Theme.detailSize
              wrapMode: Text.Wrap
            }
          }
        }
      }
    }
  }
}
