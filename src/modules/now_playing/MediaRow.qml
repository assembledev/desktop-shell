pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "../common"
import "../config"
import "MediaState.js" as MediaState

Item {
  id: root
  required property var track
  required property var player
  property bool expanded: false
  readonly property bool playing: !!player?.isPlaying
  readonly property bool timed: MediaState.finitePositive(track?.length) > 0
  readonly property real current: timed && player?.positionSupported ? Number(player.position) : -1
  readonly property string elapsed: MediaState.formatTime(Math.min(current, track?.length || 0))
  readonly property color ink: cover.accent
  // Fade the saturated end of the gradient before the text column.
  property color pigment: Qt.hsla(ink.hslHue, 0.72, 0.35, 1)
  Behavior on pigment { MotionColorAnimation { role: MotionNumberAnimation.Content } }
  property color shade: Qt.hsla((ink.hslHue + (ink.r > ink.b ? 0.9 : 0.1)) % 1, 0.68, 0.28, 1)
  Behavior on shade { MotionColorAnimation { role: MotionNumberAnimation.Content } }
  implicitHeight: 94

  Timer {
    interval: 1000
    repeat: true
    running: root.visible && root.playing && root.timed && !!root.player?.positionSupported
    onTriggered: root.player?.positionChanged()
  }

  Rectangle {
    anchors.fill: parent
    anchors.leftMargin: root.expanded ? -20 : 0
    anchors.rightMargin: root.expanded ? -20 : 0
    radius: root.expanded ? 0 : Theme.panelRadius
    border.color: Qt.alpha(root.ink, 0.24)
    border.width: root.expanded ? 0 : 1
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: Qt.tint(Theme.bgSolid, Qt.alpha(root.pigment, root.expanded ? 0.62 : 0.76)) }
      GradientStop { position: 0.32; color: Qt.tint(Theme.bgSolid, Qt.alpha(root.pigment, root.expanded ? 0.21 : 0.25)) }
      GradientStop { position: 1; color: Qt.tint(Theme.bgSolid, Qt.alpha(root.shade, root.expanded ? 0.22 : 0.46)) }
    }
  }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: root.expanded ? 0 : 11
    anchors.rightMargin: root.expanded ? 0 : 14
    spacing: 12

    MediaCover {
      id: cover
      artwork: root.track?.artwork || ""
      Layout.alignment: Qt.AlignVCenter
    }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 2

      Text {
        Layout.fillWidth: true
        text: root.track?.title || ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: Theme.uiFontFamily
        font.pixelSize: 15
        font.weight: Font.DemiBold
        color: Theme.textPrimary
      }
      Text {
        Layout.fillWidth: true
        visible: text.length > 0
        text: MediaState.subtitle(root.track)
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.captionSize
        color: Theme.textSecondary
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 6
        ShellSymbol {
          visible: !root.playing
          symbol: "media-paused"
          tint: root.ink
          size: 14
        }
        Row {
          visible: root.playing
          spacing: 2
          Layout.preferredHeight: 14
          Repeater {
            model: 4
            Rectangle {
              id: bar
              required property int index
              width: 2
              radius: 1
              anchors.verticalCenter: parent.verticalCenter
              height: pulse
              color: root.ink
              property real pulse: 4
              // Playback status only. No audio capture or spectrum service.
              SequentialAnimation on pulse {
                running: root.visible && root.playing && !!root.track
                loops: Animation.Infinite
                NumberAnimation { to: 14 - (bar.index % 2) * 3; duration: 230 + bar.index * 60; easing.type: Easing.InOutSine }
                NumberAnimation { to: 4; duration: 270 + bar.index * 47; easing.type: Easing.InOutSine }
              }
            }
          }
        }
        Text {
          Layout.fillWidth: true
          text: root.track?.playerName || ""
          textFormat: Text.PlainText
          elide: Text.ElideRight
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
          font.weight: Font.Medium
          color: root.ink
        }
        Text {
          visible: root.timed
          text: (root.elapsed ? root.elapsed + " / " : "") + MediaState.formatTime(root.track?.length)
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
          font.features: ({ "tnum": 1 })
          color: Theme.textSecondary
        }
      }
    }

    RowLayout {
      visible: !!root.player?.canControl && (root.player.canTogglePlaying || (root.expanded && (root.player.canGoPrevious || root.player.canGoNext)))
      spacing: 1
      ShellButton {
        colors: Theme
        visible: root.expanded && !!root.player?.canGoPrevious
        flatAction: true
        glyph: "media-previous"
        accent: Theme.textPrimary
        tooltip: "Previous"
        onClicked: root.player?.previous()
      }
      Item {
        visible: !!root.player?.canTogglePlaying
        implicitWidth: 48
        implicitHeight: 48
        Rectangle {
          id: rail
          visible: !!root.elapsed
          anchors.fill: parent
          radius: 24
          color: "transparent"
          border.color: Qt.alpha(root.ink, 0.24)
          border.width: 2
          Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: 2.5
              strokeColor: root.ink
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              PathAngleArc {
                centerX: 24
                centerY: 24
                radiusX: 23
                radiusY: 23
                startAngle: -90
                sweepAngle: root.elapsed ? 360 * Math.min(1, root.current / root.track.length) : 0
              }
            }
          }
        }
        ShellButton {
          anchors.fill: parent
          leftInset: rail.visible ? 6 : 4
          topInset: leftInset
          bottomInset: leftInset
          rightInset: leftInset
          cornerRadius: width / 2 - leftInset
          colors: Theme
          active: true
          accent: hovered ? Qt.lighter(root.ink, 1.15) : root.ink
          glyph: root.playing ? "media-paused" : "media-play"
          tooltip: root.playing ? "Pause" : "Play"
          onClicked: root.player?.togglePlaying()
        }
      }
      ShellButton {
        colors: Theme
        visible: root.expanded && !!root.player?.canGoNext
        flatAction: true
        glyph: "media-next"
        accent: Theme.textPrimary
        tooltip: "Next"
        onClicked: root.player?.next()
      }
    }
  }
}
