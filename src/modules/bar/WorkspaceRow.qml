pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Hyprland
import "../common"
import "../config"

RowLayout {
  id: root

  required property var screen
  required property var outputWorkspaces
  required property var windowsByWorkspace
  required property bool workspaceIcons
  required property bool barOpen
  required property int targetHeight
  required property int compactWidth
  required property int expandedWidth
  required property real textOpticalYOffset
  property bool expandActive: false

  readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
  readonly property bool outputFocused: ShellConfig.focusedOutputName === String(screen?.name || "")
  property int workspaceIconRevision: 0

  HyprlandAdapter {
    id: hyprland
  }

  function workspaceToplevels(id) {
    return windowsByWorkspace?.[id] || [];
  }

  function workspaceOccupied(id) {
    return workspaceToplevels(id).length > 0;
  }

  function workspaceActive(id) {
    return Number(root.monitor?.activeWorkspace?.id || 0) === id;
  }

  function workspacePrimaryToplevel(id) {
    const windows = workspaceToplevels(id);
    return windows.find(function (toplevel) {
      return toplevel.activated;
    }) || windows[0] || null;
  }

  function toplevelFocusHistoryId(toplevel) {
    const value = Number(toplevel?.lastIpcObject?.focusHistoryID);
    return Number.isFinite(value) ? value : 999999;
  }

  function applicationForToplevel(toplevel) {
    const ipc = toplevel?.lastIpcObject || {};
    const appId = String(toplevel?.wayland?.appId || ipc.class || "");
    const best = ApplicationIndex.forWindow({
      hidden: Boolean(ipc.hidden),
      class: appId,
      initialClass: String(ipc.initialClass || "")
    });

    if (best)
      return {
        key: String(best.id || best.name || appId),
        icon: String(best.icon || "")
      };

    return {
      key: "window:" + (appId || toplevel?.title || ipc.title || ""),
      icon: ""
    };
  }

  function workspaceApplications(id) {
    const windows = workspaceToplevels(id).slice().sort(function (a, b) {
      if (Boolean(a?.activated) !== Boolean(b?.activated))
        return a?.activated ? -1 : 1;
      return toplevelFocusHistoryId(a) - toplevelFocusHistoryId(b);
    });
    const seen = {};
    const applications = [];

    for (const toplevel of windows) {
      const app = applicationForToplevel(toplevel);
      if (seen[app.key])
        continue;
      seen[app.key] = true;
      applications.push(app);
      if (applications.length >= 3)
        break;
    }

    return applications.reverse();
  }

  function currentWorkspaceTitle() {
    return String(workspacePrimaryToplevel(root.monitor?.activeWorkspace?.id || 0)?.title || "");
  }

  function focusWorkspace(id) {
    hyprland.focusWorkspace(id, screen?.name);
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (root.workspaceIcons && event.name === "openwindow")
        Qt.callLater(function () {
          root.workspaceIconRevision++;
        });

    }
  }

  Menu {
    id: workspaceMenu
    parent: root
    popupType: Popup.Window
    property int workspaceId: 0
    readonly property var slot: root.outputWorkspaces.find(item => item.id === workspaceId && item.output)
    readonly property var destinations: slot ? Hyprland.monitors.values.filter(monitor =>
      monitor.name !== slot.output && monitor.activeWorkspace && (monitor.lastIpcObject.mirrorOf ?? "none") === "none") : []
    readonly property bool available: root.barOpen && destinations.length > 0
    onAvailableChanged: if (!available) close()
    onClosed: workspaceId = 0
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.bodySize
    font.weight: Font.Medium
    implicitWidth: Math.min(320, root.screen.width - 24)
    padding: 8
    background: ShellPanel { color: Theme.bgSolid }

    function openFor(button) {
      workspaceId = button.workspaceId;
      if (available) {
        const anchor = button.mapToItem(root, 0, button.height);
        popup(anchor.x, anchor.y);
      } else {
        workspaceId = 0;
      }
    }

    Instantiator {
      model: workspaceMenu.destinations
      delegate: MenuItem {
        id: destination
        required property var modelData
        implicitHeight: 40
        horizontalPadding: 12
        readonly property string displayModel: String(modelData.lastIpcObject.model || "").trim()
        text: "Move " + (workspaceMenu.slot?.label || "") + " to "
          + (displayModel ? displayModel + " (" + modelData.name + ")" : modelData.name)
        contentItem: Text {
          text: destination.text
          textFormat: Text.PlainText
          font: destination.font
          color: Theme.textPrimary
          verticalAlignment: Text.AlignVCenter
          elide: Text.ElideRight
        }
        background: PickerHighlight {
          selected: destination.highlighted && (destination.visualFocus || !destination.hovered)
          hovered: destination.highlighted
        }
        onTriggered: hyprland.moveWorkspaceToMonitor(workspaceMenu.workspaceId, modelData.name)
      }
      onObjectAdded: (index, item) => workspaceMenu.insertItem(index, item)
      onObjectRemoved: (index, item) => workspaceMenu.removeItem(item)
    }
  }

  Repeater {
    model: root.workspaceIcons ? root.outputWorkspaces : []
    delegate: WorkspaceIconButton {
      required property var modelData
      workspaceId: modelData.id
      label: modelData.label
      active: root.workspaceActive(workspaceId)
      occupied: root.workspaceOccupied(workspaceId)
      applications: {
        root.workspaceIconRevision;
        return root.workspaceApplications(workspaceId);
      }
      activeTitle: active && root.expandActive ? root.currentWorkspaceTitle() : ""
      activeColor: root.outputFocused ? Theme.info : Theme.textMuted
      textColor: Theme.textPrimary
      mutedColor: Theme.textMuted
      compactWidth: root.compactWidth
      expandedWidth: root.expandedWidth
      expandActive: root.expandActive
      targetHeight: root.targetHeight
      onClicked: root.focusWorkspace(workspaceId)
      onMoveMenuRequested: button => workspaceMenu.openFor(button)
    }
  }

  Repeater {
    model: root.workspaceIcons ? [] : root.outputWorkspaces
    delegate: WorkspaceButton {
      required property var modelData
      workspaceId: modelData.id
      label: modelData.label
      active: root.workspaceActive(workspaceId)
      occupied: root.workspaceOccupied(workspaceId)
      onClicked: root.focusWorkspace(workspaceId)
    }
  }

  component WorkspaceButton: Rectangle {
    id: wsButton
    property int workspaceId
    property string label
    property bool active
    property bool occupied
    property int targetHeight: root.targetHeight
    readonly property real inactiveOpacity: occupied ? 0.86 : 0.42
    signal clicked

    Layout.preferredWidth: Math.max(30, wsText.implicitWidth + 12)
    Layout.fillWidth: true
    Layout.preferredHeight: targetHeight
    color: "transparent"
    radius: 0

    Text {
      id: wsText
      anchors.centerIn: parent
      anchors.verticalCenterOffset: root.textOpticalYOffset
      text: wsButton.label
      color: wsButton.active ? Theme.info : Theme.textPrimary
      opacity: wsButton.active ? 1 : wsButton.inactiveOpacity
      font.family: Theme.uiFontFamily
      font.pixelSize: 16
      font.weight: Font.DemiBold
    }

    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 2
      visible: wsButton.active
      width: parent.width - 8
      height: 3
      radius: 2
      color: wsText.color
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: mouse => mouse.button === Qt.RightButton ? workspaceMenu.openFor(wsButton) : wsButton.clicked()
    }
  }

}
