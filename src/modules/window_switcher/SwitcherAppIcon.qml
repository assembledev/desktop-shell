pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import "../common"

Item {
  id: root
  required property string source
  required property color tint

  IconImage {
    id: icon
    anchors.fill: parent
    source: root.source
    visible: status === Image.Ready
    mipmap: true
  }

  ShellSymbol {
    anchors.centerIn: parent
    visible: !icon.visible
    symbol: "display"
    size: Math.min(root.width, root.height)
    tint: root.tint
  }
}
