pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import "../common"
import "../config"
import "MediaState.js" as MediaState

ClippingRectangle {
  id: root
  required property url artwork
  property color accent: Theme.accent
  property real ratio: 1
  property bool ready: false
  implicitWidth: Math.round(Math.min(94, 72 * ratio))
  implicitHeight: Math.round(Math.min(72, 94 / ratio))
  radius: Theme.groupRadius
  color: ready ? "transparent" : Qt.alpha(Theme.accent, 0.14)

  // Share the decoded thumbnail between painting and palette extraction.
  Canvas {
    id: thumbnail
    // A fixed two-pixel backing per logical pixel keeps the cached cover
    // sharp on fractional-scale displays without refetching on output changes.
    width: root.implicitWidth * 2
    height: root.implicitHeight * 2
    scale: 0.5
    transformOrigin: Item.TopLeft
    smooth: true
    property url source
    onAvailableChanged: if (available) load()
    Connections {
      target: root
      function onArtworkChanged() { thumbnail.load(); }
    }

    function load() {
      if (!available || source === root.artwork)
        return;
      if (source.toString())
        unloadImage(source);
      root.ready = false;
      source = root.artwork;
      if (source.toString())
        loadImage(source, Qt.size(0, 144));
      updateImage();
      requestPaint();
    }

    onImageLoaded: updateImage()
    function updateImage() {
      if (!source.toString() || isImageError(source)) {
        root.ratio = 1;
        root.accent = Theme.accent;
        return;
      }
      if (!isImageLoaded(source))
        return;
      const image = getContext("2d").createImageData(source.toString());
      root.ratio = image.width / image.height;
      root.accent = MediaState.coverColor(image, Theme.accent);
      root.ready = true;
      requestPaint();
    }

    onPaint: {
      const ctx = getContext("2d");
      ctx.clearRect(0, 0, width, height);
      if (root.ready)
        ctx.drawImage(source, 0, 0, width, height);
    }
  }

  ShellSymbol {
    visible: !root.ready
    anchors.centerIn: parent
    symbol: "music"
    size: 30
    tint: Theme.accentHover
  }
}
