pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import "../common/AudioStatus.js" as AudioStatus
import "../common"
import "../config"

Flickable {
  id: root
  required property AudioModel audio

  function deviceName(node) {
    return node?.nickname || node?.description || node?.name || "Device";
  }

  function streamProperty(node, name) {
    return String(node?.properties?.[name] || "").trim();
  }

  function sameStreamLabel(left, right) {
    return left.localeCompare(right, undefined, {
      sensitivity: "accent"
    }) === 0;
  }

  function streamApplicationName(node) {
    return streamProperty(node, "application.name") || node?.description || node?.name || "App";
  }

  function streamName(node) {
    const application = streamApplicationName(node);
    const media = streamProperty(node, "media.name");
    return media && !sameStreamLabel(media, application) ? media : application;
  }

  function streamDirection(node) {
    const mediaClass = streamProperty(node, "media.class");
    if (mediaClass === "Stream/Input/Audio")
      return "Recording";
    if (mediaClass === "Stream/Output/Audio")
      return "Playback";
    return "Audio";
  }

  function streamSubtitle(node) {
    const application = streamApplicationName(node);
    const title = streamName(node);
    const role = streamProperty(node, "media.role");
    const details = [];
    if (!sameStreamLabel(application, title))
      details.push(application);
    details.push(streamDirection(node));
    if (role && !details.some(function (detail) {
      return sameStreamLabel(detail, role);
    }))
      details.push(role);
    return details.join(" · ");
  }

  function streamIcon(node) {
    return streamProperty(node, "media.class") === "Stream/Input/Audio" ? "mic" : "music";
  }

  function streamAccent(node) {
    return streamProperty(node, "media.class") === "Stream/Input/Audio" ? Theme.special : Theme.info;
  }

  component GainValueBadge: Rectangle {
    id: gainBadge
    property real value: 0
    property bool muted: false
    readonly property bool boosted: value > 1.005
    implicitWidth: gainText.implicitWidth + (boosted ? 14 : 0)
    implicitHeight: 22
    radius: 7
    color: boosted ? Qt.alpha(Theme.caution, 0.14) : "transparent"
    border.color: boosted ? Qt.alpha(Theme.caution, 0.48) : "transparent"
    border.width: 1
    opacity: muted ? 0.52 : 1

    Text {
      id: gainText
      anchors.centerIn: parent
      text: (gainBadge.boosted ? "Boost " : "") + Math.round(gainBadge.value * 100) + "%"
      color: gainBadge.boosted ? Theme.caution : Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: gainBadge.boosted ? 9 : 11
      font.bold: gainBadge.boosted
    }
  }

  property bool outputExpanded: false
  property bool inputExpanded: false

  clip: true
  contentWidth: width
  contentHeight: audioContent.implicitHeight
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ThemedScrollBar {}
  ColumnLayout {
    id: audioContent
    width: root.width
    spacing: 16
    ShellGroup {
      Layout.fillWidth: true
      colors: Theme
      implicitHeight: audioMixer.implicitHeight + 24
      ColumnLayout {
        id: audioMixer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8
        AudioDeviceSection {
          title: "Output"
          icon: AudioStatus.icon(root.audio.sink?.audio)
          current: root.audio.sink
          devices: root.audio.outputDevices
          expanded: root.outputExpanded
          showDivider: false
          accent: Theme.info
          onToggleExpanded: root.outputExpanded = !root.outputExpanded
          onVolumeChanged: value => root.audio.setNodeVolume(root.audio.sink, value)
          onToggleMute: root.audio.toggleNodeMute(root.audio.sink)
          onChoose: node => {
            Pipewire.preferredDefaultAudioSink = node;
            root.outputExpanded = false;
          }
        }
        AudioDeviceSection {
          title: "Input"
          icon: AudioStatus.icon(root.audio.source?.audio, true)
          current: root.audio.source
          devices: root.audio.inputDevices
          expanded: root.inputExpanded
          accent: Theme.special
          onToggleExpanded: root.inputExpanded = !root.inputExpanded
          onVolumeChanged: value => root.audio.setNodeVolume(root.audio.source, value)
          onToggleMute: root.audio.toggleNodeMute(root.audio.source)
          onChoose: node => {
            Pipewire.preferredDefaultAudioSource = node;
            root.inputExpanded = false;
          }
        }
      }
    }
    ControlSection {
      title: "Applications"
      visible: root.audio.appStreams.length > 0
    }
    Repeater {
      model: root.audio.appStreams
      delegate: StreamVolumeRow {
        required property var modelData
        required property int index
        node: modelData
        showDivider: index > 0
      }
    }
    Text {
      visible: root.audio.appStreams.length === 0
      Layout.fillWidth: true
      text: "No applications are playing or recording audio"
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: 12
      wrapMode: Text.Wrap
    }
  }

  component AudioDeviceSection: Rectangle {
    id: audioSection
    property string title
    property string icon
    property var current
    property var devices: []
    property bool expanded: false
    property bool showDivider: true
    property color accent: Theme.accent
    signal toggleExpanded
    signal volumeChanged(real value)
    signal toggleMute
    signal choose(var node)
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + (showDivider ? 20 : 10)
    radius: 0
    color: "transparent"
    border.color: "transparent"
    border.width: 0

    Rectangle {
      visible: audioSection.showDivider
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: 1
      color: audioSection.expanded ? Qt.alpha(audioSection.accent, 0.7) : Theme.borderSubtle
    }

    ColumnLayout {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: audioSection.showDivider ? 12 : 2
      spacing: 9

      RowLayout {
        Layout.fillWidth: true
        spacing: 9

        IconButton {
          glyph: audioSection.icon
          accent: AudioStatus.accent(audioSection.current?.audio, Theme)
          active: false
          tooltip: (audioSection.current?.audio?.muted ? "Unmute " : "Mute ") + audioSection.title.toLowerCase()
          onClicked: audioSection.toggleMute()
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: audioSection.title
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.deviceName(audioSection.current)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 12
            font.bold: true
            elide: Text.ElideRight
          }
        }

        GainValueBadge {
          value: audioSection.current?.audio?.volume || 0
          muted: audioSection.current?.audio?.muted || false
        }

        IconButton {
          glyph: audioSection.expanded ? "up" : "down"
          tooltip: (audioSection.expanded ? "Hide " : "Show ") + audioSection.title.toLowerCase() + " devices"
          onClicked: audioSection.toggleExpanded()
        }
      }

      ShellSlider {
        colors: Theme
        Accessible.name: audioSection.title + " volume for " + root.deviceName(audioSection.current)
        Layout.fillWidth: true
        from: 0
        to: 1.5
        value: audioSection.current?.audio?.volume || 0
        accent: audioSection.accent
        boostAllowed: true
        dimmed: audioSection.current?.audio?.muted || false
        onMoved: {
          if (pressed)
            audioSection.volumeChanged(value);
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        visible: audioSection.expanded
        spacing: 6
        Repeater {
          model: audioSection.devices
          delegate: DeviceChoiceRow {
            required property var modelData
            glyph: audioSection.title === "Input" ? "mic" : "speaker"
            node: modelData
            active: modelData === audioSection.current
            accent: audioSection.accent
            onClicked: audioSection.choose(modelData)
          }
        }
      }
    }
  }

  component DeviceChoiceRow: ShellButtonBase {
    id: deviceRow
    property string glyph
    property var node
    property bool active: false
    property color accent: Theme.info
    Layout.fillWidth: true
    implicitHeight: 46
    focusPolicy: Qt.StrongFocus
    Accessible.name: root.deviceName(node)
    Accessible.role: Accessible.RadioButton
    Accessible.checked: active
    background: Rectangle {
      radius: Theme.controlRadius
      color: deviceRow.active ? Theme.selectedBg : deviceRow.hovered ? Theme.bgHover : "transparent"
      border.color: Theme.accent
      border.width: deviceRow.visualFocus ? 2 : 0
    }

    RowLayout {
      anchors.fill: parent
      anchors.margins: 10
      spacing: 10
      ShellSymbol {
        Layout.preferredWidth: 24
        symbol: deviceRow.glyph
        tint: deviceRow.active ? deviceRow.accent : Theme.textPrimary
        size: 15
      }
      Text {
        Layout.fillWidth: true
        text: root.deviceName(deviceRow.node)
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
      }
      ShellSymbol {
        symbol: deviceRow.active ? "check" : ""
        tint: deviceRow.accent
        size: 13
        Layout.preferredWidth: 18
      }
    }
  }

  component StreamVolumeRow: Rectangle {
    id: row
    property var node
    Layout.fillWidth: true
    readonly property color accent: root.streamAccent(node)
    readonly property real streamVolume: node?.audio?.volume || 0
    readonly property bool streamMuted: node?.audio?.muted || false
    property bool showDivider: true
    implicitHeight: 82
    radius: 0
    color: "transparent"
    border.color: "transparent"
    border.width: 0

    Rectangle {
      visible: row.showDivider
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      height: 1
      color: Theme.borderSubtle
      opacity: 0.38
    }

    ColumnLayout {
      anchors.fill: parent
      anchors.leftMargin: 0
      anchors.rightMargin: 0
      anchors.topMargin: 9
      anchors.bottomMargin: 7
      spacing: 6

      RowLayout {
        Layout.fillWidth: true
        spacing: 9

        Rectangle {
          Layout.preferredWidth: 30
          Layout.preferredHeight: 30
          radius: 8
          color: Qt.alpha(row.accent, 0.14)
          border.color: Qt.alpha(row.accent, 0.42)
          border.width: 1

          ShellSymbol {
            anchors.centerIn: parent
            symbol: root.streamIcon(node)
            tint: row.accent
            size: 13
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1

          Text {
            Layout.fillWidth: true
            text: root.streamName(node)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.streamSubtitle(node)
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: 9
            elide: Text.ElideRight
          }
        }

        GainValueBadge {
          value: row.streamVolume
          muted: row.streamMuted
        }

        IconButton {
          glyph: AudioStatus.icon(row.node?.audio)
          accent: AudioStatus.accent(row.node?.audio, Theme)
          tooltip: (row.streamMuted ? "Unmute " : "Mute ") + root.streamName(node)
          active: false
          implicitWidth: 30
          implicitHeight: 30
          onClicked: {
            if (node?.audio)
              node.audio.muted = !node.audio.muted;
          }
        }
      }

      ShellSlider {
        colors: Theme
        Accessible.name: "Volume for " + root.streamName(node)
        Layout.fillWidth: true
        from: 0
        to: 1
        value: Math.min(row.streamVolume, 1)
        accent: row.accent
        boostAllowed: false
        dimmed: row.streamMuted
        onMoved: {
          if (pressed && node?.audio) {
            node.audio.volume = value;
            node.audio.muted = false;
          }
        }
      }
    }
  }
}
