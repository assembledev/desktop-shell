pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import "../common"
import "../common/HyprlandWindow.js" as HyprlandWindow

ClippingRectangle {
  id: tile

  required property var controller
  required property Theme theme
  required property string address
  required property var geometry
  required property int workspace
  required property bool inViewport
  required property bool swappable

  readonly property var windowData: controller.windowByAddress(address)
  readonly property var previewSource: controller.captureSourcesByAddress[HyprlandWindow.normalizedAddress(address)] ?? null
  readonly property string applicationIcon: controller.iconSource(windowData)
  readonly property string title: windowData?.title || windowData?.class || "Window"
  readonly property bool selected: address === controller.selectedAddress
  readonly property bool dragging: address === controller.draggingAddress
  readonly property bool dropTarget: controller.dropWindow === address
  readonly property bool caption: height >= 40
  property bool suppressClick: false
  property real dragX: 0
  property real dragY: 0

  x: geometry.x + dragX
  y: geometry.y + dragY
  width: geometry.width
  height: geometry.height
  visible: geometry.width > 0 && (inViewport || dragging)
  radius: Math.min(7, height / 5, width / 5)
  color: theme.bgRaised
  border.color: dropTarget ? theme.special : selected ? theme.accent
    : pointer.containsMouse ? theme.border : theme.borderSubtle
  border.width: selected || dropTarget ? 2 : 1
  z: dragging ? 60 : (selected ? 10 : windowData?.floating ? 3 : 2)
  contentUnderBorder: true

  Accessible.role: Accessible.Button
  Accessible.name: title

  Drag.active: dragHandler.active
  Drag.hotSpot.x: width / 2
  Drag.hotSpot.y: height / 2

  DropArea {
    anchors.fill: parent
    enabled: tile.swappable && tile.inViewport
      && tile.controller.draggingAddress.length > 0 && tile.controller.draggingAddress !== tile.address
    onEntered: {
      tile.controller.dropWindow = tile.address;
      tile.controller.dropWorkspace = tile.workspace;
    }
    onExited: {
      if (tile.controller.dropWindow === tile.address)
        tile.controller.dropWindow = "";
    }
  }

  Timer {
    id: clickSuppressTimer
    interval: 120
    onTriggered: tile.suppressClick = false
  }

  Item {
    id: preview
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: tile.caption ? captionBand.top : parent.bottom

    Loader {
      id: previewLoader
      anchors.fill: parent
      active: tile.previewSource !== null && tile.inViewport
      asynchronous: true
      sourceComponent: ScreencopyView {
        id: screencopy
        captureSource: tile.previewSource
        // Snapshot each visible tile once per overview, without background streams.
        live: false
        constraintSize: Qt.size(Math.max(1, width), Math.max(1, height))

        Connections {
          target: tile.controller
          function onOpenChanged() { if (tile.controller.open) screencopy.captureFrame(); }
        }
      }
    }

    SwitcherAppIcon {
      visible: !previewLoader.item?.hasContent && width >= 8
      anchors.centerIn: parent
      width: Math.min(34, preview.width * 0.42, preview.height * 0.47)
      height: width
      source: tile.applicationIcon
      tint: tile.theme.textMuted
    }
  }

  Rectangle {
    id: captionBand
    visible: tile.caption
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 22
    color: tile.selected ? tile.theme.selectedBg : tile.theme.bgSolid

    SwitcherAppIcon {
      id: icon
      visible: captionBand.width >= 42
      width: 13
      height: width
      anchors.left: parent.left
      anchors.leftMargin: 7
      anchors.verticalCenter: parent.verticalCenter
      source: tile.applicationIcon
      tint: tile.theme.textSecondary
    }

    Text {
      anchors.fill: parent
      anchors.leftMargin: icon.visible ? 25 : 6
      anchors.rightMargin: 6
      verticalAlignment: Text.AlignVCenter
      text: tile.title
      color: tile.selected ? tile.theme.textPrimary : tile.theme.textSecondary
      font.family: tile.theme.uiFontFamily
      font.pixelSize: 11
      elide: Text.ElideRight
    }
  }

  MouseArea {
    id: pointer
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: function(mouse) {
      if (tile.suppressClick)
        return;
      if (mouse.button === Qt.MiddleButton) {
        tile.controller.closeWindow(tile.address);
      } else {
        tile.controller.selectedAddress = tile.address;
        tile.controller.commit();
      }
    }
  }

  DragHandler {
    id: dragHandler
    target: null
    xAxis.onActiveValueChanged: tile.dragX = dragHandler.xAxis.activeValue
    yAxis.onActiveValueChanged: tile.dragY = dragHandler.yAxis.activeValue
    onActiveChanged: {
      const owner = tile.controller;
      if (active) {
        owner.draggingAddress = tile.address;
        owner.dropWorkspace = 0;
        owner.dropWindow = "";
      } else {
        if (tile.dragging) {
          tile.suppressClick = true;
          clickSuppressTimer.restart();
          owner.finishDrag();
        }
        tile.dragX = 0;
        tile.dragY = 0;
      }
    }
  }
}
