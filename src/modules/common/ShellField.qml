import QtQuick
import QtQuick.Controls
import "../config"

TextField {
  id: field
  property bool invalid: false

  implicitHeight: 36
  leftPadding: 10
  rightPadding: 10
  topPadding: 0
  bottomPadding: 0
  verticalAlignment: TextInput.AlignVCenter
  selectByMouse: true
  color: Theme.textPrimary
  selectionColor: Theme.selectedBg
  selectedTextColor: Theme.textPrimary
  placeholderTextColor: Theme.textMuted
  font.family: Theme.uiFontFamily
  font.pixelSize: Theme.bodySize
  background: Rectangle {
    radius: Theme.controlRadius
    color: Theme.surfaceMuted
    border.color: field.invalid ? Theme.danger : field.activeFocus ? Theme.accent : Theme.borderMuted
  }
}
