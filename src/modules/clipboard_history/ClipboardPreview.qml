pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell.Io
import "../common"
import "../config"

Item {
  id: root
  required property var entry
  required property string backend
  property var queue: null
  property bool large: false
  property string content: ""
  implicitHeight: entry?.image ? 0 : Math.max(100, body.implicitHeight + 24)

  function scrollPage(step) {
    const bottom = Math.max(0, scroll.contentHeight - scroll.height);
    scroll.contentY = Math.max(0, Math.min(bottom, scroll.contentY + step * scroll.height));
  }

  // Two thumbnail decoders at a time; a single 4K PNG can use over 200 MiB.
  Component.onCompleted: if (!queue || queue.push(root) <= 2) start()
  Component.onDestruction: release()

  function start() {
    if (!entry) return;
    const args = [backend, "internal", "clipboard", "preview", entry.entryId, entry.kind];
    if (large) args.push("large");
    decode.exec(args);
  }

  function release() {
    const slot = queue?.indexOf(root) ?? -1;
    if (slot < 0) return;
    queue.splice(slot, 1);
    if (slot < 2 && queue.length >= 2)
      Qt.callLater(queue[1].start);
  }

  Process {
    id: decode
    onRunningChanged: if (!running) root.release()
    stdout: StdioCollector { id: output }
    onExited: function(code, status) {
      if (code === 0 && status === 0)
        root.content = output.text;
    }
  }

  ShellSymbol {
    anchors.centerIn: parent
    visible: !root.large && image.status !== Image.Ready
    symbol: "image"
    tint: Theme.info
  }

  Image {
    id: image
    anchors.fill: parent
    source: root.entry?.image && root.content ? "data:image/png;base64," + root.content : ""
    cache: false
    asynchronous: true
    fillMode: Image.PreserveAspectFit
  }

  Flickable {
    id: scroll
    anchors.fill: parent
    anchors.margins: 12
    visible: root.large && !root.entry?.image
    clip: true
    contentHeight: body.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ThemedScrollBar {}
    Text {
      id: body
      width: scroll.width - 12
      text: scroll.visible ? root.content : ""
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.resultSize
      lineHeight: 1.25
      color: Theme.textPrimary
    }
  }

  Text {
    visible: root.large && (root.entry?.image ? image.status !== Image.Ready : !root.content)
    anchors.centerIn: parent
    text: decode.running || image.status === Image.Loading ? "Loading…" : "Preview unavailable"
    color: Theme.textMuted
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.resultSize
  }
}
