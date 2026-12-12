pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../common"
import "../config"

ColumnLayout {
  id: root
  required property WifiModel wifi

  spacing: 14
  RowLayout {
    Layout.fillWidth: true
    implicitHeight: 48
    spacing: 12
    ShellSymbol {
      symbol: "wifi"
      tint: root.wifi.enabled ? Theme.info : Theme.textMuted
      size: 24
      Layout.preferredWidth: 24
      Layout.preferredHeight: 24
      Layout.alignment: Qt.AlignVCenter
    }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 3
      Text {
        text: root.wifi.enabled ? "On" : "Off"
        color: Theme.textPrimary
        font.family: Theme.uiFontFamily
        font.pixelSize: 14
        font.bold: true
      }
      Text {
        Layout.fillWidth: true
        text: root.wifi.connected ? "Connected to " + root.wifi.headerTitle() : root.wifi.headerSubtitle()
        color: Theme.textSecondary
        font.family: Theme.uiFontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
      }
    }
    ShellSwitch {
      colors: Theme
      Accessible.name: "Wi-Fi radio"
      checked: root.wifi.enabled
      accent: Theme.info
      enabled: root.wifi.toggleAvailable
      onClicked: root.wifi.toggle()
    }
  }
  Rectangle {
    Layout.fillWidth: true
    implicitHeight: 1
    color: Theme.borderMuted
  }
  ConnectivityError {
    Layout.fillWidth: true
    visible: root.wifi.errorMessage.length > 0
    message: root.wifi.errorMessage
    onDismiss: root.wifi.errorMessage = ""
  }
  RowLayout {
    Layout.fillWidth: true
    visible: root.wifi.canScan()
    Text {
      text: "Networks"
      color: Theme.textPrimary
      font.family: Theme.uiFontFamily
      font.pixelSize: 13
      font.bold: true
    }
    Item {
      Layout.fillWidth: true
    }
    Text {
      text: root.wifi.networks.length + " available"
      color: Theme.textMuted
      font.family: Theme.uiFontFamily
      font.pixelSize: 10
    }
    IconButton {
      glyph: "refresh"
      tooltip: "Refresh Wi-Fi networks"
      flatAction: true
      enabled: !root.wifi.busy
      onClicked: root.wifi.scan()
    }
  }
  Item {
    Layout.fillWidth: true
    Layout.fillHeight: true
    Flickable {
      id: wifiScroll
      anchors.fill: parent
      visible: root.wifi.canScan() && root.wifi.networks.length > 0
      clip: true
      contentWidth: width
      contentHeight: wifiContent.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ThemedScrollBar {}
      ColumnLayout {
        id: wifiContent
        width: wifiScroll.width - 6
        spacing: 0
        Repeater {
          model: root.wifi.networks
          delegate: WifiNetworkRow {
            required property var modelData
            network: modelData
          }
        }
      }
    }
    ConnectivityEmpty {
      anchors.centerIn: parent
      width: Math.min(parent.width - 32, 310)
      visible: !wifiScroll.visible
      glyph: "wifi"
      accent: Theme.info
      title: !root.wifi.backendAvailable ? "Network service unavailable" : !root.wifi.hardwareEnabled || !root.wifi.device ? "Wi-Fi is unavailable" : !root.wifi.enabled ? "Wi-Fi is off" : "No nearby networks"
      message: !root.wifi.backendAvailable ? "NetworkManager did not provide a networking backend." : !root.wifi.hardwareEnabled || !root.wifi.device ? "No wireless adapter is ready." : !root.wifi.enabled ? "Turn it on to discover nearby networks." : "Refresh to look for nearby networks."
      showAction: root.wifi.backendAvailable && root.wifi.hardwareEnabled && root.wifi.device !== null
      actionLabel: root.wifi.enabled ? "Refresh scan" : "Turn on Wi-Fi"
      actionGlyph: root.wifi.enabled ? "refresh" : "wifi"
      actionEnabled: !root.wifi.busy
      onTriggered: root.wifi.enabled ? root.wifi.scan() : root.wifi.toggle()
    }
  }

  component WifiNetworkRow: Rectangle {
    id: wifiRow
    property var network
    property bool expanded: root.wifi.pendingSsid === network.name
    property bool revealPassword: false
    property bool operationTarget: network.stateChanging
    Layout.fillWidth: true
    implicitHeight: expanded ? 120 : 62
    radius: 0
    color: wifiHover.containsMouse ? Theme.surfaceHover : "transparent"
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Theme.borderMuted
    }

    onExpandedChanged: {
      if (expanded)
        passwordInput.forceActiveFocus();
    }

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 10
      spacing: 8

      RowLayout {
        Layout.fillWidth: true
        spacing: 10
        SignalMeter {
          Layout.preferredWidth: 34
          Layout.preferredHeight: 18
          value: root.wifi.networkSignal(wifiRow.network)
          accent: wifiRow.network.connected ? Theme.info : Theme.textMuted
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: wifiRow.network.name
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 13
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: root.wifi.networkDescription(wifiRow.network)
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 11
            elide: Text.ElideRight
          }
        }
        ShellButton {
          colors: Theme
          label: wifiRow.expanded && !wifiRow.network.connected && !wifiRow.network.stateChanging ? "Connect" : root.wifi.networkAction(wifiRow.network)
          maximumWidth: 126
          flatAction: true
          active: false
          enabled: !root.wifi.busy && (!wifiRow.expanded || root.wifi.pendingPassword.length > 0)
          onClicked: {
            if (wifiRow.network.connected) {
              root.wifi.disconnectWifi(wifiRow.network);
            } else if (wifiRow.expanded) {
              root.wifi.connectWifi(wifiRow.network, root.wifi.pendingPassword);
            } else if (wifiRow.network.known) {
              root.wifi.connectWifi(wifiRow.network, "");
            } else if (root.wifi.needsPsk(wifiRow.network)) {
              root.wifi.requestPassword(wifiRow.network);
            } else {
              root.wifi.connectWifi(wifiRow.network, "");
            }
          }
        }
      }

      RowLayout {
        Layout.fillWidth: true
        visible: wifiRow.expanded
        spacing: 8
        TextField {
          id: passwordInput
          Layout.fillWidth: true
          Accessible.name: "Password for " + wifiRow.network.name
          placeholderText: "Network password"
          placeholderTextColor: Theme.textMuted
          echoMode: wifiRow.revealPassword ? TextInput.Normal : TextInput.Password
          text: root.wifi.pendingPassword
          onTextEdited: root.wifi.pendingPassword = text
          enabled: !root.wifi.busy
          color: Theme.textSecondary
          selectionColor: Theme.accent
          selectedTextColor: Theme.textOnAccent
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
          background: Rectangle {
            radius: 8
            color: Theme.bgSolid
            border.color: Theme.borderMuted
            border.width: 1
          }
          onAccepted: {
            if (root.wifi.pendingPassword.length > 0)
              root.wifi.connectWifi(wifiRow.network, root.wifi.pendingPassword);
          }
          Keys.onEscapePressed: {
            root.wifi.pendingSsid = "";
            root.wifi.pendingPassword = "";
            root.wifi.connectionTargetSsid = "";
          }
        }
        IconButton {
          glyph: wifiRow.revealPassword ? "󰈈" : "󰈉"
          tooltip: wifiRow.revealPassword ? "Hide network password" : "Show network password"
          enabled: !root.wifi.busy
          onClicked: wifiRow.revealPassword = !wifiRow.revealPassword
        }
        ShellButton {
          colors: Theme
          label: "Cancel"
          enabled: !root.wifi.busy
          onClicked: {
            root.wifi.pendingSsid = "";
            root.wifi.pendingPassword = "";
            root.wifi.connectionTargetSsid = "";
          }
        }
      }
    }

    Connections {
      target: wifiRow.network

      function onConnectionFailed(reason) {
        root.wifi.connectionFailed(wifiRow.network, reason);
      }

      function onConnectedChanged() {
        if (wifiRow.network.connected && root.wifi.connectionTargetSsid === wifiRow.network.name) {
          root.wifi.pendingSsid = "";
          root.wifi.pendingPassword = "";
          root.wifi.connectionTargetSsid = "";
          root.wifi.errorMessage = "";
        }
      }
    }

    MouseArea {
      id: wifiHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }
  }

  component SignalMeter: Item {
    id: meter
    property int value: 0
    property color accent: Theme.accent

    Row {
      anchors.centerIn: parent
      spacing: 2

      Rectangle {
        width: 5
        height: 4
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 1 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 7
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 35 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 11
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 60 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }

      Rectangle {
        width: 5
        height: 15
        radius: 1
        anchors.bottom: parent.bottom
        color: meter.value >= 80 ? meter.accent : Qt.alpha(meter.accent, 0.22)
      }
    }
  }
}
