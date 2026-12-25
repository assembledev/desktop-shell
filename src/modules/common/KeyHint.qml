pragma ComponentBehavior: Bound

import QtQuick
import "../config"

Row {
  id: hint
  required property string keys
  property string label: ""
  property bool primary: false
  spacing: 5

  // Only unlabeled cheat sheet chords wrap. Footer labels change in place.
  Flow {
    width: hint.label ? undefined : hint.width
    spacing: hint.spacing

    Repeater {
      model: hint.keys.split(/( \+ )/)
      delegate: Text {
        required property string modelData
        text: modelData.trim()
        textFormat: Text.PlainText
        width: hint.label ? implicitWidth : Math.min(implicitWidth, hint.width)
        height: Math.max(22, implicitHeight)
        wrapMode: Text.Wrap
        verticalAlignment: Text.AlignVCenter
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.detailSize
        font.weight: text === "+" ? Font.Normal : Font.DemiBold
        color: {
          if (text === "+") return Theme.textMuted;
          if (text === "Super" || text === "Left Super" || text === "Right Super") return Theme.accent;
          if (text === "Alt" || text === "Left Alt" || text === "Right Alt") return Theme.info;
          if (text === "Shift") return Theme.utility;
          return hint.primary ? Theme.accentHover : Theme.textPrimary;
        }
      }
    }
  }

  Text {
    visible: !!hint.label
    text: hint.label
    height: 22
    verticalAlignment: Text.AlignVCenter
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.detailSize
    color: hint.primary ? Theme.accentHover : Theme.textSecondary
  }
}
