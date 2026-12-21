import QtQuick
import QtQuick.Layouts
import "../config"

Text {
  property bool section: false
  Layout.fillWidth: true
  textFormat: Text.PlainText
  elide: Text.ElideRight
  color: Theme.textPrimary
  font.family: Theme.uiFontFamily
  font.pixelSize: section ? Theme.bodySize : Theme.titleSize
  font.weight: Font.DemiBold
}
