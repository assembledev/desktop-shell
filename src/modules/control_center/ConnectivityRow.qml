import QtQuick
import QtQuick.Layouts
import "../common"

RowLayout {
  id: row
  required property var colors
  required property string title
  required property string glyph
  required property string status
  required property bool active
  required property bool toggleEnabled
  readonly property alias details: details
  signal toggleRequested
  signal detailRequested

  spacing: 12
  ShellTaskButton {
    id: details
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    colors: row.colors
    title: row.title
    glyph: row.glyph
    status: row.status
    navigation: true
    onClicked: row.detailRequested()
  }
  ShellSwitch {
    colors: row.colors
    Accessible.name: row.title + " radio"
    enabled: row.toggleEnabled
    checked: row.active
    onClicked: row.toggleRequested()
  }
}
