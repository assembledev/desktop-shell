import QtQuick
import QtQuick.Layouts
import "../common"
import "../config"

RowLayout {
  id: connectivityError
  property string message: ""
  signal dismiss
  spacing: 8
  ShellSymbol {
    symbol: "warning"
    tint: Theme.danger
    size: 18
  }
  Text {
    Layout.fillWidth: true
    text: connectivityError.message
    textFormat: Text.PlainText
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.captionSize
    wrapMode: Text.WordWrap
  }
  IconButton {
    focus: true
    glyph: "close"
    tooltip: "Dismiss connectivity error"
    flatAction: true
    onClicked: connectivityError.dismiss()
  }
}
