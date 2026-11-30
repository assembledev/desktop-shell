pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
  id: root

  required property string requestedPath
  required property url requestedSource
  readonly property string displayedPath: front.wallpaperPath
  property string failedPath: ""
  property Image front: first
  readonly property Image back: front === first ? second : first

  visible: true
  color: "transparent"
  WlrLayershell.layer: WlrLayer.Background
  WlrLayershell.namespace: "quickshell:wallpaper"
  WlrLayershell.exclusionMode: ExclusionMode.Ignore
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  mask: Region {}
  anchors { top: true; bottom: true; left: true; right: true }

  function loadRequested(reload) {
    failedPath = "";
    const next = back;
    next.source = "";
    next.wallpaperPath = "";
    if (!requestedPath) {
      front.source = "";
      front.wallpaperPath = "";
    } else if (reload || requestedPath !== displayedPath) {
      next.wallpaperPath = requestedPath;
      next.source = requestedSource;
    }
  }

  function finish(image) {
    if (image !== back || !image.wallpaperPath || image.wallpaperPath !== requestedPath)
      return;
    if (image.status === Image.Ready) {
      const previous = front;
      front = image;
      previous.source = "";
      previous.wallpaperPath = "";
    } else if (image.status === Image.Error) {
      failedPath = image.wallpaperPath;
    }
  }

  onRequestedPathChanged: Qt.callLater(loadRequested)
  Component.onCompleted: Qt.callLater(loadRequested)

  component Buffer: Image {
    id: buffer
    property string wallpaperPath: ""
    anchors.fill: parent
    visible: root.front === buffer && status === Image.Ready
    asynchronous: true
    cache: false
    fillMode: Image.PreserveAspectCrop
    onStatusChanged: root.finish(buffer)
  }

  Buffer { id: first }
  Buffer { id: second }
}
