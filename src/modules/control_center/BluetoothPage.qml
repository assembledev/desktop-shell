pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../common"
import "../config"

ColumnLayout {
  id: root
  required property BluetoothModel bluetooth

  spacing: 14
  RowLayout {
    Layout.fillWidth: true
    implicitHeight: 48
    spacing: 12
    ShellSymbol {
      symbol: "bluetooth"
      tint: root.bluetooth.bluetoothEnabled ? Theme.special : Theme.textMuted
      size: 24
      Layout.preferredWidth: 24
      Layout.preferredHeight: 24
      Layout.alignment: Qt.AlignVCenter
    }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 3
      Text {
        text: !root.bluetooth.bluetoothAvailable ? "Unavailable" : root.bluetooth.bluetoothEnabled ? "On" : "Off"
        color: Theme.textPrimary
        font.family: Theme.uiFontFamily
        font.pixelSize: 14
        font.bold: true
      }
      Text {
        Layout.fillWidth: true
        text: root.bluetooth.bluetoothHeaderSubtitle()
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
      }
    }
    ShellSwitch {
      colors: Theme
      Accessible.name: "Bluetooth radio"
      checked: root.bluetooth.bluetoothEnabled
      busy: root.bluetooth.bluetoothOperation === "enable" || root.bluetooth.bluetoothOperation === "disable"
      accent: Theme.special
      enabled: root.bluetooth.bluetoothAvailable && !root.bluetooth.bluetoothBusy
      onClicked: root.bluetooth.toggleBluetooth()
    }
  }
  Rectangle {
    Layout.fillWidth: true
    implicitHeight: 1
    color: Theme.borderMuted
  }
  ConnectivityError {
    Layout.fillWidth: true
    visible: root.bluetooth.bluetoothError.length > 0
    message: root.bluetooth.bluetoothError
    onDismiss: root.bluetooth.bluetoothError = ""
  }
  RowLayout {
    Layout.fillWidth: true
    visible: root.bluetooth.bluetoothEnabled && root.bluetooth.bluetoothAvailable
    spacing: 8
    ShellSymbol {
      symbol: root.bluetooth.bluetoothDiscoverable ? "eye" : "eye-off"
      tint: Theme.special
      size: 16
    }
    Text {
      Layout.fillWidth: true
      text: root.bluetooth.bluetoothDiscoverable ? "Visible to nearby devices while this page is open" : "Paired devices can still reconnect"
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: 11
      wrapMode: Text.WordWrap
    }
    IconButton {
      glyph: "refresh"
      tooltip: "Restart Bluetooth discovery"
      flatAction: true
      accent: Theme.special
      enabled: root.bluetooth.bluetoothSessionActive && !root.bluetooth.bluetoothBusy
      onClicked: root.bluetooth.restartBluetoothDiscovery()
    }
  }
  Item {
    Layout.fillWidth: true
    Layout.fillHeight: true
    Flickable {
      id: bluetoothScroll
      anchors.fill: parent
      visible: root.bluetooth.bluetoothEnabled && root.bluetooth.bluetoothAvailable && root.bluetooth.bluetoothDevices.length > 0
      clip: true
      contentWidth: width
      contentHeight: bluetoothContent.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ThemedScrollBar {}
      ColumnLayout {
        id: bluetoothContent
        width: bluetoothScroll.width - 6
        spacing: 0
        Text {
          Layout.fillWidth: true
          Layout.topMargin: 4
          Layout.bottomMargin: 6
          visible: root.bluetooth.bluetoothPairedDevices().length > 0
          text: "My devices"
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          font.bold: true
        }
        Repeater {
          model: root.bluetooth.bluetoothPairedDevices()
          delegate: BluetoothDeviceRow {
            required property var modelData
            device: modelData
          }
        }
        Text {
          Layout.fillWidth: true
          Layout.topMargin: root.bluetooth.bluetoothPairedDevices().length > 0 ? 20 : 4
          Layout.bottomMargin: 6
          visible: root.bluetooth.bluetoothNearbyDevices().length > 0
          text: "Nearby devices"
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          font.bold: true
        }
        Repeater {
          model: root.bluetooth.bluetoothNearbyDevices()
          delegate: BluetoothDeviceRow {
            required property var modelData
            device: modelData
          }
        }
      }
    }
    ConnectivityEmpty {
      anchors.centerIn: parent
      width: Math.min(parent.width - 32, 310)
      visible: !bluetoothScroll.visible
      glyph: "bluetooth"
      accent: Theme.special
      title: !root.bluetooth.bluetoothAvailable ? "Bluetooth is unavailable" : !root.bluetooth.bluetoothEnabled ? "Bluetooth is off" : "No devices found"
      message: !root.bluetooth.bluetoothAvailable ? "No controller is ready on this system." : !root.bluetooth.bluetoothEnabled ? "Turn it on to reconnect paired devices or add a new one." : "Put the accessory in pairing mode. It will appear here automatically."
      showAction: root.bluetooth.bluetoothAvailable
      actionLabel: root.bluetooth.bluetoothEnabled ? "Scan again" : "Turn on Bluetooth"
      actionGlyph: root.bluetooth.bluetoothEnabled ? "refresh" : "bluetooth"
      actionEnabled: !root.bluetooth.bluetoothBusy
      onTriggered: root.bluetooth.bluetoothEnabled ? root.bluetooth.restartBluetoothDiscovery() : root.bluetooth.toggleBluetooth()
    }
  }

  component BluetoothDeviceRow: Rectangle {
    id: bluetoothRow
    property var device
    property bool operationTarget: root.bluetooth.bluetoothOperationAddress === device.address
    Layout.fillWidth: true
    implicitHeight: 64
    radius: 0
    color: bluetoothHover.containsMouse ? Theme.surfaceHover : "transparent"
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Theme.borderMuted
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 10
      anchors.rightMargin: 9
      spacing: 10

      ShellSymbol {
        symbol: root.bluetooth.bluetoothDeviceIcon(bluetoothRow.device)
        tint: bluetoothRow.device.connected ? Theme.special : Theme.textMuted
        size: 24
        Layout.preferredWidth: 24
        Layout.preferredHeight: 24
        Layout.alignment: Qt.AlignVCenter
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        Text {
          Layout.fillWidth: true
          text: bluetoothRow.device.name
          color: Theme.textPrimary
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          Layout.fillWidth: true
          text: root.bluetooth.bluetoothDeviceDescription(bluetoothRow.device)
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: 11
          elide: Text.ElideRight
        }
      }

      IconButton {
        visible: bluetoothRow.device.paired
        glyph: root.bluetooth.pendingBluetoothForgetAddress === bluetoothRow.device.address ? "" : "󰆴"
        tooltip: root.bluetooth.pendingBluetoothForgetAddress === bluetoothRow.device.address ? "Confirm forgetting " + bluetoothRow.device.name : "Forget " + bluetoothRow.device.name
        enabled: !root.bluetooth.bluetoothBusy
        onClicked: root.bluetooth.requestForgetBluetoothDevice(bluetoothRow.device)
      }

      ShellButton {
        colors: Theme
        label: root.bluetooth.bluetoothDeviceAction(bluetoothRow.device)
        maximumWidth: 126
        flatAction: true
        active: false
        accent: Theme.special
        enabled: !root.bluetooth.bluetoothBusy
        onClicked: root.bluetooth.runBluetoothDeviceAction(bluetoothRow.device)
      }
    }

    MouseArea {
      id: bluetoothHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }
  }
}
