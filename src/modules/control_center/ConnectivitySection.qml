pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../config"
import "../common"

ColumnLayout {
  id: group
  required property string title
  property bool divider: true
  property Component action
  function focusAction() { actionLoader.item?.forceActiveFocus(Qt.TabFocusReason); }
  Layout.fillWidth: true
  spacing: 0

  Rectangle {
    visible: group.divider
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
    PanelTitle { section: true; text: group.title }
    Loader { id: actionLoader; sourceComponent: group.action }
  }
}
