pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "../common"
import "SwitcherLayout.js" as SwitcherLayout

Rectangle {
  id: workspaceCard

  required property var controller
  required property Theme theme
  required property var slot

  readonly property string mode: controller.layoutForWorkspace(slot.id)
  readonly property bool scrolling: mode === "scrolling"
  readonly property bool monocle: mode === "monocle"
  readonly property bool selected: controller.selectedWorkspace === slot.id
  readonly property bool dragSource: controller.draggingWorkspace === slot.id
  readonly property bool dropTarget: controller.dropWorkspace === slot.id
  readonly property var windows: monocle ? controller.focusWindows(slot.id) : controller.windowsForWorkspace(slot.id)
  readonly property var monitor: controller.monitors.find(item => item.name === slot.output)
    || controller.monitorForWindow(windows[0])
  readonly property var preview: SwitcherLayout.previewLayout(mode, frame.width, frame.height, monitor, windows)
  readonly property bool overflow: preview.extent > frame.width + 1

  radius: 12
  color: selected ? theme.surfaceRaised : theme.surfaceMuted
  border.color: dropTarget ? theme.special : selected ? Qt.alpha(theme.accent, 0.62) : theme.borderSubtle
  border.width: 1
  z: dragSource ? 50 : 0

  function revealSelection(animate) {
    if (dragSource || frame.width <= 0)
      return;
    const tile = preview.tiles[controller.selectedAddress];
    const inset = monocle ? 8 : 4;
    const viewport = Math.max(0, Math.min(preview.extent - frame.width, preview.viewportX));
    const x = tile ? SwitcherLayout.revealOffset(tile.x - inset, tile.width + 2 * inset,
      selected && animate ? viewportStrip.contentX : viewport, frame.width, preview.extent) : viewport;
    pan.stop();
    if (animate && Math.abs(x - viewportStrip.contentX) > 1) {
      pan.to = x;
      pan.start();
    } else {
      viewportStrip.contentX = x;
    }
  }

  onPreviewChanged: Qt.callLater(revealSelection, false)
  Component.onCompleted: Qt.callLater(revealSelection, false)

  Connections {
    target: workspaceCard.controller
    function onSelectedAddressChanged() { workspaceCard.revealSelection(true); }
  }

  RowLayout {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 12
    height: 14
    spacing: 7

    Text {
      Layout.fillWidth: true
      text: workspaceCard.slot.label
      color: workspaceCard.selected ? workspaceCard.theme.accentHover : workspaceCard.theme.textPrimary
      font.family: workspaceCard.theme.uiFontFamily
      font.pixelSize: 13
      font.weight: Font.DemiBold
      elide: Text.ElideRight
    }

    Text {
      text: workspaceCard.monocle ? "Focus" : workspaceCard.scrolling ? "Scroll" : "Tile"
      color: workspaceCard.theme.textMuted
      font.family: workspaceCard.theme.uiFontFamily
      font.pixelSize: 11
    }
  }

  Rectangle {
    id: frame
    anchors.fill: parent
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    anchors.topMargin: 34
    anchors.bottomMargin: workspaceCard.windows.length > 0 && (workspaceCard.scrolling || workspaceCard.monocle) ? 22 : 8
    radius: 8
    color: workspaceCard.windows.length > 0 ? workspaceCard.theme.bgSolid : "transparent"
    border.color: workspaceCard.windows.length > 0 ? workspaceCard.theme.borderSubtle : "transparent"

    DropArea {
      anchors.fill: parent
      onEntered: {
        workspaceCard.controller.dropWorkspace = workspaceCard.slot.id;
        workspaceCard.controller.dropWindow = "";
      }
      onExited: {
        if (workspaceCard.controller.dropWorkspace === workspaceCard.slot.id)
          workspaceCard.controller.dropWorkspace = 0;
      }
    }

    Text {
      visible: workspaceCard.windows.length === 0 && !workspaceCard.dropTarget
      anchors.centerIn: parent
      text: "Empty"
      color: workspaceCard.theme.textMuted
      font.family: workspaceCard.theme.uiFontFamily
      font.pixelSize: 12
    }

    Flickable {
      id: viewportStrip
      anchors.fill: parent
      clip: !workspaceCard.dragSource
      contentWidth: workspaceCard.preview.extent
      contentHeight: height
      flickableDirection: Flickable.HorizontalFlick
      boundsBehavior: Flickable.StopAtBounds
      interactive: workspaceCard.overflow && !workspaceCard.controller.draggingAddress
      acceptedButtons: Qt.NoButton
      onMovementStarted: pan.stop()

      MotionNumberAnimation {
        id: pan
        target: viewportStrip
        property: "contentX"
        role: MotionNumberAnimation.FocusTravel
      }

      Repeater {
        model: ScriptModel {
          values: workspaceCard.windows.map(win => win.address)
        }
        delegate: SwitcherWindowPreview {
          required property string modelData
          controller: workspaceCard.controller
          theme: workspaceCard.theme
          address: modelData
          workspace: workspaceCard.slot.id
          geometry: workspaceCard.preview.tiles[address] ?? ({ x: 0, y: 0, width: 0, height: 0 })
          swappable: !workspaceCard.monocle
          inViewport: geometry.x + geometry.width > viewportStrip.contentX + 1
            && geometry.x < viewportStrip.contentX + viewportStrip.width - 1
            && geometry.y + geometry.height > 0 && geometry.y < viewportStrip.height
        }
      }
    }

    Rectangle {
      anchors.fill: parent
      visible: workspaceCard.dropTarget && !workspaceCard.dragSource
      radius: frame.radius
      color: Qt.alpha(workspaceCard.theme.special, 0.22)
      border.color: workspaceCard.theme.special
      border.width: 2
      z: 100

      Text {
        anchors.centerIn: parent
        text: "Move here"
        color: workspaceCard.theme.textPrimary
        font.family: workspaceCard.theme.uiFontFamily
        font.weight: Font.DemiBold
        font.pixelSize: 13
      }
    }
  }

  Item {
    id: track
    anchors.left: frame.left
    anchors.right: frame.right
    anchors.bottom: parent.bottom
    anchors.margins: 6
    height: 11
    visible: workspaceCard.overflow

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      height: 3
      radius: 1.5
      color: workspaceCard.theme.borderMuted
    }

    Repeater {
      model: workspaceCard.preview.spans
      Rectangle {
        required property var modelData
        x: modelData.x * track.width / workspaceCard.preview.extent
        width: Math.max(1, modelData.width * track.width / workspaceCard.preview.extent)
        height: 3
        anchors.verticalCenter: track.verticalCenter
        radius: 1.5
        color: workspaceCard.theme.textDisabled
      }
    }

    Rectangle {
      visible: workspaceCard.scrolling
      x: workspaceCard.preview.viewportX * track.width / workspaceCard.preview.extent
      width: workspaceCard.preview.screenWidth * track.width / workspaceCard.preview.extent
      height: 9
      anchors.verticalCenter: parent.verticalCenter
      radius: 3
      color: "transparent"
      border.color: workspaceCard.theme.textMuted
    }

    Rectangle {
      x: viewportStrip.visibleArea.xPosition * track.width
      width: viewportStrip.visibleArea.widthRatio * track.width
      height: 3
      anchors.verticalCenter: parent.verticalCenter
      radius: 1.5
      color: workspaceCard.selected ? workspaceCard.theme.accent : workspaceCard.theme.textSecondary
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onPressed: mouse => {
        pan.stop();
        viewportStrip.contentX = SwitcherLayout.revealOffset(mouse.x / track.width * workspaceCard.preview.extent
          - frame.width / 2, frame.width, viewportStrip.contentX, frame.width, workspaceCard.preview.extent);
      }
    }
  }
}
