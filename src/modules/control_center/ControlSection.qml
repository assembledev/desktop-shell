import QtQuick
import QtQuick.Layouts
import "../config"

ColumnLayout {
  property string title
  property color accent: Theme.accent
  Layout.fillWidth: true
  spacing: 8
  Text {
    text: parent.title
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: 13
    font.bold: true
  }
}
