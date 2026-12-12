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
  MotionTransition { id: transition; requested: root.open }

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
      Rectangle {
        id: panel
        x: popupPlacement.x
        y: popupPlacement.y
        width: popupPlacement.width
        height: Math.min(content.implicitHeight + 32, popupPlacement.maximumHeight)
        radius: Theme.groupRadius
        color: Theme.surface
        border.color: Theme.borderMuted
        border.width: 1
        clip: true
        opacity: transition.progress
        scale: 0.94 + transition.progress * 0.06
        transformOrigin: Item.Top
        transform: Translate { y: (1 - transition.progress) * -10 }
        MouseArea { anchors.fill: parent; onClicked: mouse => mouse.accepted = true }
        Flickable {
          anchors.fill: parent
          contentWidth: width
          contentHeight: content.implicitHeight + 32
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
          ColumnLayout {
            id: content
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 6
            RowLayout {
              Layout.fillWidth: true
              Text {
                Layout.fillWidth: true
                text: (root.control?.label || root.controlId) + " profiles"
                color: Theme.textPrimary
                font.family: Theme.uiFontFamily
                font.pixelSize: 16
                font.bold: true
                elide: Text.ElideRight
              }
              ShellButton { colors: Theme; glyph: "close"; tooltip: "Close profiles"; onClicked: root.closeDetails() }
            }
            Repeater {
              id: choices
              model: root.profiles
              delegate: ShellButtonBase {
                id: choice
                required property var modelData
                readonly property bool selected: root.current.selectedProfile === modelData.id
                Layout.fillWidth: true
                implicitHeight: 40
                padding: 8
                hoverEnabled: true
                enabled: !root.current.busy
                Accessible.name: modelData.label
                Accessible.role: Accessible.RadioButton
                Accessible.checked: selected
                onClicked: root.controller.selectProfile(root.control, modelData.id)
                contentItem: RowLayout {
                  spacing: 10
                  Text {
                    Layout.fillWidth: true
                    text: choice.modelData.label
                    color: Theme.textPrimary
                    font.family: Theme.uiFontFamily
                    font.pixelSize: 14
                    elide: Text.ElideRight
                  }
                  ShellSymbol { symbol: "check"; size: 18; tint: Theme.accent; visible: choice.selected }
                }
                background: Rectangle {
                  radius: Theme.controlRadius
                  color: choice.hovered || choice.visualFocus ? Theme.surfaceHover : "transparent"
                }
                HoverHandler { cursorShape: choice.enabled ? Qt.PointingHandCursor : Qt.BusyCursor }
              }
            }
            Text {
              Layout.fillWidth: true
              visible: Boolean(root.current.error)
              text: String(root.current.error || "")
              color: Theme.danger
              font.family: Theme.uiFontFamily
              font.pixelSize: 13
              wrapMode: Text.Wrap
            }
          }
        }
      }
    }
  }
}
