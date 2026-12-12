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
  readonly property string activeTitle: currentWorkspaceTitle()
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

  function toplevelWindowData(toplevel) {
    const ipc = toplevel?.lastIpcObject || {};
    return {
      hidden: Boolean(ipc.hidden),
      class: String(toplevel?.wayland?.appId || ipc.class || ""),
      initialClass: String(ipc.initialClass || ""),
      title: String(toplevel?.title || ipc.title || ""),
      initialTitle: String(ipc.initialTitle || "")
    };
  }

  function applicationForToplevel(toplevel) {
    const win = toplevelWindowData(toplevel);
    const best = ApplicationIndex.forWindow(win);

    if (best)
      return {
        key: String(best.id || best.name || win.class),
        icon: String(best.icon || "")
      };

    return {
      key: "window:" + String(win.class || win.title),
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
    palette.window: Theme.bgRaised
    palette.windowText: Theme.textPrimary
    palette.text: Theme.textPrimary
    palette.highlight: Theme.bgHover
    palette.highlightedText: Theme.textPrimary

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
        required property var modelData
        readonly property string displayModel: String(modelData.lastIpcObject.model || "").trim()
        text: "Move " + (workspaceMenu.slot?.label || "") + " to "
          + (displayModel ? displayModel + " (" + modelData.name + ")" : modelData.name)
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
      activeTitle: active && root.expandActive ? root.activeTitle : ""
      activeColor: root.outputFocused ? Theme.info : Theme.textMuted
      textColor: Theme.textPrimary
      mutedColor: Theme.textMuted
      hoverColor: Theme.surfaceAccent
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
    Layout.preferredHeight: targetHeight
    color: "transparent"
    radius: 0
    scale: wsPointer.pressed ? 0.94 : (wsPointer.containsMouse ? 1.04 : 1)

    Behavior on scale {
      MotionNumberAnimation {
        role: MotionNumberAnimation.Feedback
      }
    }

    Text {
      id: wsText
      anchors.centerIn: parent
      anchors.verticalCenterOffset: root.textOpticalYOffset
      text: wsButton.label
      color: wsButton.active ? Theme.info : Theme.textPrimary
      opacity: wsButton.active ? 1 : wsButton.inactiveOpacity
      font.family: Theme.uiFontFamily
      font.pixelSize: 16
      font.bold: true

      Behavior on color {
        MotionColorAnimation {
          role: MotionNumberAnimation.FocusTravel
        }
      }
      Behavior on opacity {
        MotionNumberAnimation {
          role: MotionNumberAnimation.Feedback
        }
      }
    }

    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 2
      width: wsButton.active ? parent.width - 8 : (wsButton.occupied ? 14 : 0)
      height: wsButton.active ? 3 : 2
      radius: 2
      color: wsText.color
      opacity: wsButton.active ? 1 : wsButton.inactiveOpacity

      Behavior on width {
        MotionNumberAnimation {
          role: MotionNumberAnimation.FocusTravel
          speedMultiplier: 5
        }
      }
    }

    MouseArea {
      id: wsPointer
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: mouse => mouse.button === Qt.RightButton ? workspaceMenu.openFor(wsButton) : wsButton.clicked()
    }
  }

}
