pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
  id: footer
  required property var colors
  required property var info
  implicitHeight: 16
  spacing: 10

  Text {
    Layout.fillWidth: true
    text: footer.info?.activeSince ? "Active since " + Qt.formatDateTime(new Date(footer.info.activeSince * 1000), "MMM dd HH:mm") : ""
    elide: Text.ElideRight
    color: footer.colors.textMuted
    font.family: footer.colors.uiFontFamily
    font.pixelSize: 12
  }
  Text {
    visible: footer.info?.nextBootDiffers === true
    text: "Next boot differs"
    color: footer.colors.textSecondary
    font.family: footer.colors.uiFontFamily
    font.pixelSize: 12
  }
}
