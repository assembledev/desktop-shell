import QtQuick
import QtQuick.Layouts
import "../common"

ColumnLayout {
  property alias title: heading.text
  Layout.fillWidth: true
  spacing: 8
  PanelTitle { id: heading; section: true }
}
