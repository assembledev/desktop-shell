import QtQuick
import QtQuick.Layouts
import "../common"
import "../common/AudioStatus.js" as AudioStatus

ColumnLayout {
  id: quick
  required property var controller
  required property var audio
  required property var wifi
  required property var bluetooth
  required property var display
  required property var backlight
  required property var inbox
  required property var colors
  property bool compact: false
  property bool bottomDivider: true
  spacing: compact ? 2 : 4

  function focusDetails(page) {
    const button = page === "bluetooth" ? bluetoothRow.details
      : page === "audio" ? sound.details
      : page === "display" && brightness.visible ? brightness.details
      : page === "display" && displays.visible ? displays : wifiRow.details;
    button.forceActiveFocus(Qt.TabFocusReason);
  }

  component Divider: Rectangle {
    Layout.fillWidth: true
    Layout.topMargin: quick.compact ? 3 : 7
    Layout.bottomMargin: Layout.topMargin
    implicitHeight: 1
    color: quick.colors.borderMuted
  }

  component LevelRow: RowLayout {
    id: level
    property string glyph
    property string name
    property real value
    required property string label
    required property string page
    readonly property alias details: details
    property bool available: true
    property bool pending: false
    property bool muted: false
    property bool muteControl: true
    signal moved(real value)
    signal toggleMute
    spacing: 8
    ShellSymbol {
      visible: !level.muteControl
      symbol: level.glyph
      tint: quick.colors.textSecondary
      size: 20
      Layout.preferredWidth: 30
    }
    ShellButton {
      visible: level.muteControl
      colors: quick.colors
      glyph: level.glyph
      accent: AudioStatus.accent({ muted: level.muted }, quick.colors)
      tooltip: (level.muted ? "Unmute " : "Mute ") + level.name
      flatAction: true
      implicitWidth: 30
      enabled: level.available
      onClicked: level.toggleMute()
    }
    Text {
      Layout.preferredWidth: 48
      text: level.label
      font.family: quick.colors.uiFontFamily
      font.pixelSize: 13
      color: quick.colors.textSecondary
    }
    ShellSlider {
      id: slider
      Layout.fillWidth: true
      colors: quick.colors
      from: 0
      to: 1
      Binding on value {
        when: !slider.pressed && !level.pending
        value: level.value
        restoreMode: Binding.RestoreNone
      }
      dimmed: level.muted
      enabled: level.available
      Accessible.name: level.name + " level"
      onMoved: level.moved(value)
    }
    Text {
      text: Math.round(level.value * 100) + "%"
      color: level.value > 1 ? quick.colors.caution : quick.colors.textSecondary
      font.family: quick.colors.uiFontFamily
      font.pixelSize: 12
      Layout.preferredWidth: 38
      horizontalAlignment: Text.AlignRight
    }
    ShellButton {
      id: details
      colors: quick.colors
      glyph: "right"
      tooltip: level.page === "display" ? "Display settings" : "Sound settings"
      accent: quick.colors.textSecondary
      flatAction: true
      onClicked: quick.controller.page = level.page
    }
  }

  ConnectivityRow {
    id: wifiRow
    Layout.fillWidth: true
    colors: quick.colors
    title: "Wi-Fi"
    glyph: "wifi"
    status: quick.wifi.summaryText()
    active: quick.wifi.enabled
    toggleEnabled: quick.wifi.toggleAvailable
    onToggleRequested: quick.wifi.toggle()
    onDetailRequested: quick.controller.page = "wifi"
  }
  ConnectivityRow {
    id: bluetoothRow
    Layout.fillWidth: true
    colors: quick.colors
    title: "Bluetooth"
    glyph: "bluetooth"
    status: quick.bluetooth.bluetoothSummaryText()
    active: quick.bluetooth.bluetoothEnabled
    toggleEnabled: quick.bluetooth.bluetoothAvailable && !quick.bluetooth.bluetoothBusy
    onToggleRequested: quick.bluetooth.toggleBluetooth()
    onDetailRequested: quick.controller.page = "bluetooth"
  }
  Divider {}
  RowLayout {
    Layout.fillWidth: true
    spacing: 20
    ShellSwitch {
      Layout.fillWidth: true
      Layout.preferredWidth: 200
      colors: quick.colors
      text: "Do Not Disturb"
      glyph: "moon"
      checked: quick.inbox.dnd
      onClicked: quick.inbox.toggleDnd()
    }
    ShellSwitch {
      Layout.fillWidth: true
      Layout.preferredWidth: 174
      colors: quick.colors
      text: "Focus"
      glyph: "focus"
      checked: quick.controller.focusMode
      onClicked: quick.controller.setFocusMode(!quick.controller.focusMode)
    }
  }
  Divider {}
  LevelRow {
    id: brightness
    Layout.fillWidth: true
    visible: quick.backlight.brightnessSupported
    glyph: "sun"
    name: "Brightness"
    label: "Display"
    page: "display"
    muteControl: false
    value: quick.backlight.brightness
    pending: quick.backlight.brightnessBusy
    available: quick.backlight.brightnessWritable
    onMoved: value => quick.backlight.setBrightness(value)
  }
  ShellTaskButton {
    id: displays
    Layout.fillWidth: true
    visible: !brightness.visible && quick.display.displaysReady
    colors: quick.colors
    title: "Display"
    glyph: "sun"
    navigation: true
    onClicked: quick.controller.page = "display"
  }
  Text {
    Layout.fillWidth: true
    visible: quick.backlight.brightnessError.length > 0
    text: quick.backlight.brightnessError
    color: quick.colors.danger
    font.family: quick.colors.uiFontFamily
    font.pixelSize: 12
    wrapMode: Text.Wrap
  }
  LevelRow {
    id: sound
    Layout.fillWidth: true
    glyph: AudioStatus.icon(quick.audio.sink?.audio)
    name: "Output"
    label: "Sound"
    page: "audio"
    value: quick.audio.sink?.audio?.volume || 0
    muted: quick.audio.sink?.audio?.muted || false
    available: !!quick.audio.sink?.audio
    onMoved: value => quick.audio.setNodeVolume(quick.audio.sink, value)
    onToggleMute: quick.audio.toggleNodeMute(quick.audio.sink)
  }
  LevelRow {
    Layout.fillWidth: true
    glyph: AudioStatus.icon(quick.audio.source?.audio, true)
    name: "Input"
    label: "Mic"
    page: "audio"
    value: quick.audio.source?.audio?.volume || 0
    muted: quick.audio.source?.audio?.muted || false
    available: !!quick.audio.source?.audio
    onMoved: value => quick.audio.setNodeVolume(quick.audio.source, value)
    onToggleMute: quick.audio.toggleNodeMute(quick.audio.source)
  }
  Divider { visible: quick.bottomDivider }
}
