pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Scope {
  id: root

  readonly property string savedPath: WallpaperSelection.savedPath
  property string previewPath: ""
  readonly property string requestedPath: previewPath || savedPath
  readonly property bool ready: outputs.instances.length > 0
    && outputs.instances.every(layer => layer.displayedPath === requestedPath)
  readonly property bool failed: outputs.instances.some(layer => layer.failedPath !== "" && layer.failedPath === requestedPath)

  function imageUrl(path): url {
    if (!path)
      return "";
    const encoded = encodeURI(path).replace(/#/g, "%23").replace(/\?/g, "%3F");
    return encoded[0] === "/" ? "file://" + encoded : encoded;
  }

  function clearPreview() {
    previewPath = "";
  }

  function accept(path) {
    // The backend finishes its atomic save before the picker calls this.
    WallpaperSelection.savedPath = path;
    clearPreview();
  }

  onSavedPathChanged: clearPreview()

  IpcHandler {
    target: "wallpaper"
    function preview(path: string) {
      root.previewPath = path;
    }
    function reload() {
      root.clearPreview();
      WallpaperSelection.reload();
      Qt.callLater(function() {
        for (const layer of outputs.instances)
          layer.loadRequested(true);
      });
    }
  }

  Variants {
    id: outputs
    model: Quickshell.screens
    WallpaperLayer {
      required property ShellScreen modelData
      screen: modelData
      requestedPath: root.requestedPath
      requestedSource: root.imageUrl(requestedPath)
    }
  }
}
