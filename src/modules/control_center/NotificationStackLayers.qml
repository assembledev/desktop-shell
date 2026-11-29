import QtQuick

Item {
  id: layers
  required property var colors
  property int count: 1
  property real cornerRadius: colors.groupRadius
  readonly property int depth: Math.min(2, Math.max(0, count - 1))

  implicitHeight: 5 * depth
  clip: true

  Repeater {
    model: layers.depth
    delegate: Rectangle {
      required property int index
      x: 9 * (index + 1)
      y: -layers.cornerRadius
      z: -index
      width: Math.max(0, layers.width - 2 * x)
      height: layers.cornerRadius + 5 * (index + 1)
      radius: layers.cornerRadius
      color: layers.colors.surfaceRaised
      border.color: index === 0 ? layers.colors.borderMuted : layers.colors.borderSubtle
      border.width: 1
    }
  }
}
