import QtQuick
import QtQuick.Layouts
import Quickshell
import "../common"
import "../config"

ShellButtonBase {
  id: button
  required property string value
  property string label: value
  property bool hostname: false
  property bool selected: false
  property bool showIcon: !hostname
  readonly property bool highlight: hovered || visualFocus
  readonly property color ink: feedback.running ? Theme.success : highlight ? Theme.info
    : selected ? Theme.accent : hostname ? Theme.textPrimary : Theme.textSecondary

  visible: !!value
  implicitHeight: 32
  implicitWidth: caption.implicitWidth + (showIcon ? 26 : 0)
  padding: 0
  focusPolicy: Qt.StrongFocus
  hoverEnabled: true
  Accessible.name: "Copy " + value
  onClicked: {
    Quickshell.clipboardText = value;
    feedback.restart();
  }
  Timer { id: feedback; interval: 1400 }
  contentItem: RowLayout {
    spacing: 8
    Text {
      id: caption
      Layout.fillWidth: true
      text: button.label
      textFormat: Text.PlainText
      elide: Text.ElideMiddle
      horizontalAlignment: button.hostname ? Text.AlignLeft : Text.AlignRight
      color: button.ink
      font.family: Theme.uiFontFamily
      font.pixelSize: button.hostname ? 14 : 13
      font.weight: button.hostname ? Font.DemiBold : Font.Normal
      font.underline: button.highlight
    }
    ShellSymbol {
      visible: button.showIcon
      symbol: feedback.running ? "check" : "copy"
      size: 15
      Layout.rightMargin: 3
      tint: button.highlight || feedback.running ? button.ink : Theme.textMuted
    }
  }
  background: Rectangle {
    radius: Theme.controlRadius
    color: "transparent"
    border.width: button.visualFocus ? 1 : 0
    border.color: Theme.accent
  }
  HoverHandler { cursorShape: Qt.PointingHandCursor }
  ThemedToolTip {
    colors: Theme
    visible: button.hovered || button.visualFocus
    text: feedback.running ? "Copied" : "Copy " + button.value
    delay: feedback.running ? 0 : 500
  }
}
