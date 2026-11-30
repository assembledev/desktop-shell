pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
  id: root

  readonly property string defaultPath: Quickshell.env("DESKTOP_SHELL_DEFAULT_WALLPAPER")
  property string savedPath: defaultPath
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
    savedPath = path;
    clearPreview();
  }

  FileView {
    id: selection
    path: Quickshell.env("DESKTOP_SHELL_WALLPAPER_FILE")
    preload: true
    watchChanges: true
    printErrors: false
    onLoaded: {
      const path = text().replace(/\n$/, "") || root.defaultPath;
      if (path !== root.savedPath)
        root.accept(path);
    }
    onLoadFailed: root.savedPath = root.defaultPath
    onFileChanged: reload()
  }

  IpcHandler {
    target: "wallpaper"
    function preview(path: string) {
      root.previewPath = path;
    }
    function reload() {
      root.clearPreview();
      selection.reload();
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
