import QtQuick
import QtQuick.Layouts

ShellButtonBase {
  id: task
  required property var colors
  property string title: ""
  property string subtitle: ""
  property string status: ""
  property string glyph: ""
  property bool active: false
  property color titleColor: colors.textPrimary
  property color subtitleColor: colors.textSecondary
  property color glyphColor: active ? colors.info : colors.textSecondary
  property color statusColor: colors.textMuted
  property Component accessory
  property bool navigation: false

  implicitHeight: subtitle.length > 0 ? 50 : 40
  horizontalPadding: subtitle.length > 0 ? 12 : 6
  verticalPadding: 6
  focusPolicy: Qt.StrongFocus
  hoverEnabled: true
  Accessible.role: checkable ? Accessible.CheckBox : Accessible.Button
  Accessible.checked: checked
  Accessible.name: title + (subtitle ? ", " + subtitle : "") + (status ? ", " + status : "")
  contentItem: RowLayout {
    spacing: 10
    ShellSymbol {
      visible: task.glyph.length > 0
      symbol: task.glyph
      tint: task.glyphColor
      size: 20
      Layout.preferredWidth: 20
    }
    ColumnLayout {
      Layout.fillWidth: true
      Layout.minimumWidth: 0
      spacing: 2
      Text {
        Layout.fillWidth: true
        text: task.title
        textFormat: Text.PlainText
        color: task.titleColor
        font.family: task.colors.uiFontFamily
        font.pixelSize: 14
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: task.subtitle.length > 0
        Layout.fillWidth: true
        text: task.subtitle
        textFormat: Text.PlainText
        color: task.subtitleColor
        font.family: task.colors.uiFontFamily
        font.pixelSize: 12
        elide: Text.ElideRight
      }
    }
    Text {
      visible: task.status.length > 0
      Layout.fillWidth: true
      Layout.minimumWidth: Math.min(implicitWidth, 100)
      text: task.status
      textFormat: Text.PlainText
      color: task.statusColor
      font.family: task.colors.uiFontFamily
      font.pixelSize: 13
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideRight
    }
    Loader {
      visible: sourceComponent !== null
      sourceComponent: task.accessory
    }
    ShellSymbol {
      visible: task.navigation
      symbol: "right"
      size: 13
      tint: task.colors.textSecondary
      Layout.preferredWidth: 14
    }
  }
  HoverHandler { cursorShape: Qt.PointingHandCursor }
  background: Rectangle {
    radius: task.colors.controlRadius
    color: task.down || task.hovered ? task.colors.surfaceHover : "transparent"
    border.color: task.colors.accent
    border.width: task.visualFocus ? 2 : 0
    Behavior on color {
      MotionColorAnimation { role: MotionNumberAnimation.Feedback }
    }
  }
}
