import QtQuick
import QtQuick.Layouts
import Quickshell
import "../config"

ShellButtonBase {
  id: button
  required property string value
  property string label: value
  property bool emphasized: false
  property bool selected: false
  property bool showIcon: !emphasized
  readonly property bool highlight: hovered || visualFocus
  readonly property color ink: feedback.running ? Theme.success : highlight ? Theme.info
    : selected ? Theme.accent : emphasized ? Theme.textPrimary : Theme.textSecondary

  visible: !!value
  onValueChanged: feedback.stop()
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
      horizontalAlignment: button.emphasized ? Text.AlignLeft : Text.AlignRight
      color: button.ink
      font.family: Theme.uiFontFamily
      font.pixelSize: button.emphasized ? Theme.bodySize : Theme.detailSize
      font.weight: button.emphasized ? Font.DemiBold : Font.Normal
      font.underline: button.highlight && !button.showIcon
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
    color: button.hovered && button.showIcon ? Theme.surfaceHover : "transparent"
    border.width: button.visualFocus ? 2 : 0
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
