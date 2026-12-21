import QtQuick
import QtQuick.Layouts
import "../config"

ShellTaskButton {
  id: choice
  colors: Theme
  Layout.fillWidth: true
  horizontalPadding: 10
  Accessible.role: Accessible.RadioButton
  Accessible.checked: active
  glyphColor: active ? Theme.accent : Theme.textSecondary
  accessory: ShellSymbol {
    symbol: "check"
    size: 18
    tint: Theme.accent
    visible: choice.active
  }
}
