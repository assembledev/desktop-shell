pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../config"

ColumnLayout {
  id: section
  required property string title
  property bool divider: true
  property Component action
  function focusAction() { actionLoader.item?.forceActiveFocus(Qt.TabFocusReason); }
  Layout.fillWidth: true
  spacing: 0

  Rectangle {
    visible: section.divider
    Layout.fillWidth: true
    Layout.topMargin: 8
    Layout.bottomMargin: 4
    implicitHeight: 1
    color: Theme.borderMuted
  }
  RowLayout {
    Layout.fillWidth: true
    Layout.topMargin: 6
    Layout.preferredHeight: 34
    Text {
      Layout.fillWidth: true
      text: section.title
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: 13
      font.weight: Font.DemiBold
    }
    Loader { id: actionLoader; sourceComponent: section.action }
  }
}
