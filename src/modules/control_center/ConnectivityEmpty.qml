import QtQuick
import QtQuick.Layouts
import "../common"
import "../config"

ColumnLayout {
  id: empty
  property string glyph
  property string title
  property string message
  property color accent
  property bool showAction: false
  property string actionLabel
  property string actionGlyph
  property bool actionEnabled: true
  signal triggered
  spacing: 10
  ShellSymbol {
    Layout.alignment: Qt.AlignHCenter
    symbol: empty.glyph
    tint: empty.accent
    size: 32
  }
  Text {
    Layout.fillWidth: true
    text: empty.title
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: 15
    font.bold: true
    horizontalAlignment: Text.AlignHCenter
  }
  Text {
    Layout.fillWidth: true
    text: empty.message
    color: Theme.textSecondary
    font.family: Theme.uiFontFamily
    font.pixelSize: 12
    wrapMode: Text.WordWrap
    horizontalAlignment: Text.AlignHCenter
  }
  ShellButton {
    colors: Theme
    Layout.alignment: Qt.AlignHCenter
    visible: empty.showAction
    label: empty.actionLabel
    glyph: empty.actionGlyph
    enabled: empty.actionEnabled
    onClicked: empty.triggered()
  }
}
