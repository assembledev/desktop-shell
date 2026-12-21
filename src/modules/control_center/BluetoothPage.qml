pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "../common"
import "../config"
import "../common/BatteryStatus.js" as BatteryStatus

ColumnLayout {
  id: root
  required property BluetoothModel bluetooth
  required property var batteryState
  property var selected: null
  property bool confirming: false
  readonly property var errorDevice: bluetooth.bluetoothDevices.find(device =>
    device.address === bluetooth.errorAddress && (device.connected || device.paired || bluetooth.adding)) ?? null
  spacing: 0

  function focusFirst() {
    if (!deviceList.visible)
      return false;
    const row = connected.itemAt(0) || saved.itemAt(0);
    if (row)
      row.focusRow();
    else
      addDevice.forceActiveFocus(Qt.TabFocusReason);
    return true;
  }
  function cancel() {
    if (selected) {
      selected = null;
      return true;
    }
    if (bluetooth.adding) {
      bluetooth.adding = false;
      addDevice.forceActiveFocus(Qt.TabFocusReason);
      return true;
    }
    return false;
  }
  Connections {
    target: root.bluetooth
    function onActiveChanged() {
      root.selected = null;
      deviceList.contentY = 0;
    }
    function onBluetoothDevicesChanged() {
      if (!root.bluetooth.bluetoothDevices.includes(root.selected))
        root.selected = null;
    }
  }

  ConnectivityError {
    Layout.fillWidth: true
    visible: !!message && !root.errorDevice
    message: root.bluetooth.bluetoothError
    onDismiss: root.bluetooth.clearError()
  }

  ConnectivityEmpty {
    visible: !deviceList.visible
    Layout.alignment: Qt.AlignCenter
    Layout.preferredWidth: 310
    glyph: "bluetooth"
    accent: Theme.special
    title: root.bluetooth.bluetoothAvailable ? "Bluetooth is off" : "Bluetooth is unavailable"
    message: root.bluetooth.bluetoothAvailable ? "Turn on Bluetooth to connect to devices." : "No Bluetooth adapter is ready."
  }

  ConnectivityList {
    id: deviceList
    visible: root.bluetooth.bluetoothEnabled
    ColumnLayout {
      width: deviceList.width
      spacing: 0
      ConnectivitySection {
        visible: connected.count > 0
        divider: false
        title: "Connected"
      }
      Repeater {
        id: connected
        model: ScriptModel { values: root.bluetooth.bluetoothConnectedDevices() }
        delegate: DeviceRow {}
      }

      ConnectivitySection {
        visible: saved.count > 0
        divider: connected.count > 0
        title: "Saved devices"
      }
      Repeater {
        id: saved
        model: ScriptModel { values: root.bluetooth.bluetoothSavedDevices() }
        delegate: DeviceRow {}
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.bottomMargin: 4
        implicitHeight: 1
        color: Theme.borderMuted
        visible: saved.count + connected.count > 0
      }
      ShellTaskButton {
        id: addDevice
        Layout.fillWidth: true
        horizontalPadding: 6
        implicitHeight: subtitle ? 56 : 44
        colors: Theme
        navigation: !root.bluetooth.adding
        glyph: root.bluetooth.adding ? "bluetooth" : "add"
        glyphColor: root.bluetooth.adding ? Theme.special : Theme.accent
        title: !root.bluetooth.adding ? "Add device" : root.bluetooth.bluetoothDiscoveryStarted ? "Searching for devices…" : "Starting discovery…"
        titleColor: root.bluetooth.adding ? Theme.textPrimary : Theme.accent
        subtitle: !root.bluetooth.adding ? "" : root.bluetooth.bluetoothDiscoverable ? "Visible to nearby devices while searching" : "Other devices can’t see this computer"
        status: root.bluetooth.adding ? "Done" : ""
        statusColor: Theme.accent
        onActiveFocusChanged: if (activeFocus) deviceList.reveal(addDevice)
        onClicked: {
          root.selected = null;
          root.bluetooth.adding = !root.bluetooth.adding;
          Qt.callLater(() => deviceList.reveal(addDevice));
        }
      }
      Repeater {
        model: ScriptModel { values: root.bluetooth.adding ? root.bluetooth.bluetoothNearbyDevices() : [] }
        delegate: DeviceRow {}
      }
    }
  }

  component DeviceRow: ConnectivityItem {
    id: deviceRow
    required property var modelData
    readonly property var device: modelData
    readonly property bool pending: root.bluetooth.bluetoothOperationAddress === device.address
    readonly property bool failed: device === root.errorDevice
    readonly property bool pairing: pending && root.bluetooth.bluetoothOperation === "pair"
    list: deviceList
    glyph: root.bluetooth.bluetoothDeviceIcon(device)
    glyphColor: device.connected || pairing ? Theme.special : Theme.textSecondary
    title: device.name || device.address
    subtitle: pairing ? "Check both devices for a pairing request" : failed ? root.bluetooth.bluetoothError : ""
    subtitleColor: failed ? Theme.danger : Theme.textSecondary
    status: expanded ? "" : root.bluetooth.bluetoothDeviceAction(device)
    statusColor: pending ? Theme.special : Theme.accent
    accessory: device.connected && device.batteryAvailable && !pending ? battery : null
    description: accessory ? Math.round(device.battery * 100) + "% battery" : ""
    more: device.paired || device.connected
    expanded: root.selected === device
    onFailedChanged: if (failed) Qt.callLater(() => deviceList.reveal(deviceRow))

    onActivated: {
      if (expanded || device.connected) {
        optionsRequested();
      } else {
        root.selected = null;
        root.bluetooth.runBluetoothDeviceAction(device);
      }
    }
    onOptionsRequested: {
      if (root.bluetooth.bluetoothBusy)
        return;
      if (expanded) {
        root.cancel();
        return;
      }
      root.confirming = !device.connected;
      root.selected = device;
    }

    Component {
      id: battery
      RowLayout {
        id: cell
        readonly property var reading: ({
          capacity: Math.round(deviceRow.device.battery * 100),
          onBattery: true,
          lowPercentage: root.batteryState.lowPercentage,
          criticalPercentage: root.batteryState.criticalPercentage
        })
        readonly property string level: BatteryStatus.severity(reading)
        spacing: 5
        Text {
          text: BatteryStatus.icon(cell.reading)
          color: BatteryStatus.iconColor(cell.level, Theme)
          font.family: Theme.fontFamily
          font.pixelSize: 16
          font.bold: true
        }
        Text {
          text: cell.reading.capacity + "%"
          color: BatteryStatus.textColor(cell.level, Theme)
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.bodySize
          font.features: ({ "tnum": 1 })
        }
      }
    }
    details: root.confirming ? confirm : options
    Component {
      id: options
      RowLayout {
        Item { Layout.fillWidth: true }
        ShellButton {
          colors: Theme
          label: "Disconnect"
          focus: true
          flatAction: true
          onClicked: {
            root.selected = null;
            if (deviceRow.device.connected)
              root.bluetooth.runBluetoothDeviceAction(deviceRow.device);
          }
        }
        ShellButton {
          visible: deviceRow.device.paired
          colors: Theme
          label: "Forget…"
          flatAction: true
          accent: Theme.danger
          onClicked: root.confirming = true
        }
      }
    }
    Component {
      id: confirm
      ConnectivityConfirm {
        message: "Forget " + deviceRow.title + "? You’ll need to pair again to reconnect."
        onCancelled: root.cancel()
        onConfirmed: {
          root.selected = null;
          root.bluetooth.runBluetoothDeviceAction(deviceRow.device, true);
        }
      }
    }
  }
}
