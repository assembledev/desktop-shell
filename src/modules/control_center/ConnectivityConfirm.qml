pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../common"
import "../config"

ColumnLayout {
  id: root
  required property string message
  property string action: "Forget"
  property bool destructive: true
  signal cancelled
  signal confirmed
  spacing: 8
  Text {
    Layout.fillWidth: true
    text: root.message
    textFormat: Text.PlainText
    color: Theme.textSecondary
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.detailSize
    wrapMode: Text.Wrap
  }
  RowLayout {
    Layout.fillWidth: true
    Item { Layout.fillWidth: true }
    ShellButton {
      focus: true
      colors: Theme
      label: "Cancel"
      flatAction: true
      accent: Theme.textSecondary
      onClicked: root.cancelled()
    }
    ShellButton {
      colors: Theme
      label: root.action
      accent: root.destructive ? Theme.danger : Theme.accent
      active: true
      onClicked: root.confirmed()
    }
  }
}
