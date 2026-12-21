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
  function focusAction() { action.forceActiveFocus(Qt.TabFocusReason); }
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
    font.pixelSize: Theme.bodySize
    font.weight: Font.DemiBold
    horizontalAlignment: Text.AlignHCenter
  }
  Text {
    Layout.fillWidth: true
    text: empty.message
    color: Theme.textSecondary
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.captionSize
    wrapMode: Text.WordWrap
    horizontalAlignment: Text.AlignHCenter
  }
  ShellButton {
    id: action
    colors: Theme
    Layout.alignment: Qt.AlignHCenter
    visible: empty.showAction
    label: empty.actionLabel
    glyph: empty.actionGlyph
    enabled: empty.actionEnabled
    onClicked: empty.triggered()
  }
}
