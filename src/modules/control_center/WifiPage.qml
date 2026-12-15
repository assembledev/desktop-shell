pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import "../common"
import "../config"
import "../network/NetworkStatus.js" as NetworkStatus

Item {
  id: root
  required property WifiModel wifi
  readonly property var current: wifi.activeNetwork
  property var ordered: []

  // Preserve row positions while signal strengths fluctuate. New arrivals
  // follow the networks already on screen until the next explicit refresh.
  function syncOrder() {
    const visible = wifi.networks;
    const retained = ordered.filter(n => visible.includes(n));
    const arrivals = visible.filter(n => !retained.includes(n));
    if (retained.length !== ordered.length || arrivals.length)
      ordered = retained.concat(arrivals);
  }
  Component.onCompleted: syncOrder()
  Connections {
    target: root.wifi
    function onNetworksChanged() { root.syncOrder(); }
    function onScannerActiveChanged() {
      if (root.wifi.scannerActive) {
        root.ordered = root.wifi.networks;
        networkList.contentY = 0;
      }
    }
  }

  function focusFirst() {
    const row = saved.itemAt(0) || nearby.itemAt(0);
    if (!wifi.canScan())
      return false;
    if (row)
      row.focusRow();
    else if (networkList.visible)
      nearbyHeader.focusAction();
    else
      empty.focusAction();
    return true;
  }
  function cancel() {
    if (!wifi.prompt)
      return false;
    const network = wifi.target;
    wifi.clearConnectionRequest();
    // A profile created during authentication can move to Saved on cancel.
    if (network) {
      const group = network.known ? saved : nearby;
      group.itemAt(group.model.values.indexOf(network))?.focusRow();
    }
    return true;
  }

  ConnectivityEmpty {
    id: empty
    anchors.centerIn: parent
    width: Math.min(parent.width - 32, 310)
    visible: !networkList.visible
    glyph: "wifi"
    accent: Theme.info
    title: !root.wifi.backendAvailable ? "Network service unavailable"
      : !root.wifi.adapterAvailable ? "Wi-Fi is unavailable"
      : !root.wifi.enabled ? "Wi-Fi is off" : "No nearby networks"
    message: !root.wifi.backendAvailable ? "NetworkManager is unavailable."
      : !root.wifi.adapterAvailable ? "No wireless adapter is ready."
      : !root.wifi.enabled ? "Turn on Wi-Fi to find networks."
      : root.wifi.refreshMessage || "Refresh to look for nearby networks."
    showAction: root.wifi.canScan()
    actionLabel: "Refresh"
    actionGlyph: "refresh"
    onTriggered: root.wifi.scan()
  }

  ConnectivityList {
    id: networkList
    anchors.fill: parent
    visible: root.wifi.canScan() && root.ordered.length > 0
    ColumnLayout {
      width: networkList.width
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.preferredHeight: 56
        spacing: 10
        visible: root.current !== null
        ShellSymbol {
          symbol: NetworkStatus.signalLevel(root.wifi.signal)
          tint: Theme.info
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: root.wifi.ssid
            textFormat: Text.PlainText
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: 14
            font.weight: Font.Medium
            elide: Text.ElideRight
          }
          Text {
            text: "Connected  ·  " + root.wifi.signal + "% signal"
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: 12
          }
        }
        ShellButton {
          colors: Theme
          flatAction: true
          label: root.wifi.disconnecting ? "Disconnecting…" : "Disconnect"
          enabled: !root.wifi.busy
          onActiveFocusChanged: if (activeFocus) networkList.contentY = 0
          onClicked: root.wifi.disconnectWifi(root.current)
        }
      }

      ConnectivitySection {
        visible: saved.count > 0
        divider: root.current !== null
        title: "Saved networks"
      }
      Repeater {
        id: saved
        model: ScriptModel { values: root.ordered.filter(n => n && root.wifi.saved(n) && !n.connected) }
        delegate: WifiNetworkRow {}
      }
      ConnectivitySection {
        id: nearbyHeader
        title: root.wifi.refreshMessage || "Nearby networks"
        divider: root.current !== null || saved.count > 0
        action: IconButton {
          glyph: "refresh"
          tooltip: "Refresh Wi-Fi networks"
          flatAction: true
          enabled: !root.wifi.busy
          onActiveFocusChanged: if (activeFocus) networkList.reveal(nearbyHeader)
          onClicked: {
            root.ordered = root.wifi.networks;
            root.wifi.scan();
          }
        }
      }
      Repeater {
        id: nearby
        model: ScriptModel { values: root.ordered.filter(n => n && !root.wifi.saved(n) && !n.connected) }
        delegate: WifiNetworkRow {}
      }
      Text {
        visible: nearby.count === 0
        text: "No other networks in range"
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: 13
      }
    }
  }

  component WifiNetworkRow: ConnectivityItem {
    id: wifiRow
    required property var modelData
    readonly property var network: modelData
    readonly property bool open: root.wifi.openNetwork(network)
    readonly property bool selected: root.wifi.target === network
    list: networkList
    title: network.name
    glyph: NetworkStatus.signalLevel(root.wifi.networkSignal(network))
    glyphColor: expanded ? Theme.info : network.known ? Theme.textSecondary : Theme.textMuted
    expanded: selected && !!root.wifi.prompt
    more: network.known || expanded
    status: network.stateChanging ? "Connecting…" : expanded ? "" : network.known ? "Connect"
      : network.security === WifiSecurityType.Open ? "Open" : open ? "Enhanced open" : ""
    statusColor: !network.known && open && !network.stateChanging ? Theme.warning : Theme.accent
    accessory: more || status ? null : lock
    description: root.wifi.networkSignal(network) + "% signal" + (accessory ? ", secured" : "")
    onActivated: {
      if (expanded)
        root.cancel();
      else
        root.wifi.join(network);
    }
    onOptionsRequested: {
      if (expanded)
        root.cancel();
      else if (!root.wifi.busy)
        root.wifi.select(network, "options");
    }
    Connections {
      target: wifiRow.network
      function onConnectionFailed(reason) { root.wifi.connectionFailed(wifiRow.network, reason); }
      function onConnectedChanged() {
        if (wifiRow.selected && wifiRow.network.connected)
          root.wifi.clearConnectionRequest();
      }
    }
    Component {
      id: lock
      ShellSymbol { symbol: "lock"; tint: Theme.textMuted; size: 16 }
    }
    details: root.wifi.prompt === "password" ? passwordEditor : root.wifi.prompt === "options" ? options
      : root.wifi.prompt === "error" ? failure : confirm
    Component {
      id: options
      RowLayout {
        Item { Layout.fillWidth: true }
        ShellButton {
          colors: Theme
          visible: root.wifi.needsPsk(wifiRow.network)
          focus: visible
          label: "Update password"
          flatAction: true
          onClicked: root.wifi.select(wifiRow.network, "password")
        }
        ShellButton {
          colors: Theme
          focus: !root.wifi.needsPsk(wifiRow.network)
          label: "Forget…"
          flatAction: true
          accent: Theme.danger
          onClicked: root.wifi.select(wifiRow.network, "forget")
        }
      }
    }
    Component {
      id: confirm
      ConnectivityConfirm {
        destructive: root.wifi.prompt === "forget"
        message: destructive ? "Forget all saved profiles for " + wifiRow.title + "?"
          : wifiRow.network.security === WifiSecurityType.Open ? "This network is unencrypted. Connect anyway?"
          : "Connect to " + wifiRow.title + " without a password?"
        action: destructive ? "Forget" : "Connect"
        onCancelled: root.cancel()
        onConfirmed: {
          if (destructive)
            root.wifi.forget(wifiRow.network);
          else
            root.wifi.connectWifi(wifiRow.network, "");
        }
      }
    }
    Component {
      id: failure
      ConnectivityError {
        message: root.wifi.errorMessage
        onDismiss: root.cancel()
      }
    }
    Component {
      id: passwordEditor
      ColumnLayout {
        spacing: 6
        TextField {
          id: password
          property bool revealed: false
          Layout.fillWidth: true
          implicitHeight: 36
          rightPadding: 38
          leftPadding: 10
          focus: true
          Accessible.name: "Password for " + wifiRow.title
          placeholderText: root.wifi.saved(wifiRow.network) ? "New network password" : "Network password"
          placeholderTextColor: Theme.textMuted
          echoMode: revealed ? TextInput.Normal : TextInput.Password
          readOnly: root.wifi.busy
          color: Theme.textPrimary
          selectionColor: Theme.accent
          selectedTextColor: Theme.textOnAccent
          font.family: Theme.uiFontFamily
          font.pixelSize: 13
          background: Rectangle {
            radius: Theme.controlRadius
            color: Theme.bgMuted
            border.color: root.wifi.errorMessage ? Theme.danger : password.activeFocus ? Theme.accent : Theme.borderMuted
          }
          IconButton {
            anchors.right: parent.right
            anchors.rightMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            flatAction: true
            glyph: password.revealed ? "eye-off" : "eye"
            tooltip: password.revealed ? "Hide password" : "Show password"
            accent: Theme.textSecondary
            onClicked: password.revealed = !password.revealed
          }
          onTextEdited: root.wifi.errorMessage = ""
          onAccepted: if (submit.enabled) submit.click()
        }
        Text {
          visible: !!text
          Layout.fillWidth: true
          text: root.wifi.errorMessage
          color: Theme.danger
          font.family: Theme.uiFontFamily
          font.pixelSize: 12
          wrapMode: Text.Wrap
        }
        RowLayout {
          Layout.fillWidth: true
          Item { Layout.fillWidth: true }
          ShellButton {
            colors: Theme
            label: "Cancel"
            flatAction: true
            accent: Theme.textSecondary
            enabled: !root.wifi.busy
            onClicked: root.cancel()
          }
          ShellButton {
            id: submit
            colors: Theme
            active: true
            label: wifiRow.network.stateChanging ? "Connecting…" : "Connect"
            enabled: password.length > 0 && !root.wifi.busy
            onClicked: {
              password.revealed = false;
              password.forceActiveFocus();
              root.wifi.connectWifi(wifiRow.network, password.text);
            }
          }
        }
      }
    }
  }
}
