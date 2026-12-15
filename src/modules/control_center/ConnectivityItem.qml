pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../common"
import "../config"

FocusScope {
  id: row
  required property ConnectivityList list
  property string description: ""
  property alias title: primary.title
  property alias subtitle: primary.subtitle
  property alias subtitleColor: primary.subtitleColor
  property alias glyph: primary.glyph
  property alias glyphColor: primary.glyphColor
  property alias status: primary.status
  property alias statusColor: primary.statusColor
  property alias accessory: primary.accessory
  property alias more: options.visible
  property Component details
  property bool expanded: false
  signal activated
  signal optionsRequested

  Layout.fillWidth: true
  implicitHeight: actions.height + editor.height
  function focusRow() { primary.forceActiveFocus(Qt.TabFocusReason); }
  function reveal() {
    if (activeFocus)
      list.reveal(row);
  }
  onExpandedChanged: if (!expanded && activeFocus) focusRow()
  onActiveFocusChanged: if (activeFocus) Qt.callLater(reveal)
  onHeightChanged: if (activeFocus) Qt.callLater(reveal)
  onYChanged: if (activeFocus) Qt.callLater(reveal)

  RowLayout {
    id: actions
    width: parent.width
    spacing: 2
    ShellTaskButton {
      id: primary
      colors: Theme
      Accessible.description: row.description
      focus: true
      Layout.fillWidth: true
      Layout.minimumWidth: 0
      horizontalPadding: 6
      implicitHeight: subtitle ? 56 : 44
      statusColor: Theme.accent
      onClicked: row.activated()
    }
    IconButton {
      id: options
      visible: false
      flatAction: true
      accent: Theme.textMuted
      glyph: row.expanded ? "up" : "more"
      tooltip: "Options for " + row.title
      onClicked: row.optionsRequested()
    }
  }

  Loader {
    id: editor
    sourceComponent: row.details
    active: row.expanded
    visible: height > 0
    y: actions.height
    x: 36
    width: parent.width - x - 5
    height: row.expanded && item ? item.implicitHeight + 8 : 0
    clip: true
    focus: row.expanded
    onLoaded: if (row.expanded) forceActiveFocus(Qt.TabFocusReason)
    Behavior on height { MotionNumberAnimation { role: MotionNumberAnimation.Content } }
  }
}
