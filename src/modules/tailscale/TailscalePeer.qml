pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../common"
import "../config"
import "TailscaleStatus.js" as Status

FocusScope {
  id: row
  required property var peer
  required property var model
  required property ConnectivityList list
  required property bool expanded
  required property bool sendEnabled
  property string sendLabel: "Send files…"
  signal toggled
  signal sendRequested
  signal move(int step)

  readonly property var addresses: peer.addresses || []
  readonly property string ipv4: Status.ipv4(peer)
  readonly property string tags: Status.tags(peer)
  readonly property bool showTags: !!tags && !peer.expired && !!peer.online
  Layout.fillWidth: true
  implicitHeight: primary.height + details.height
  function focusRow() { primary.forceActiveFocus(Qt.TabFocusReason); }
  function reveal() { if (activeFocus || expanded) list.reveal(row); }
  onActiveFocusChanged: if (activeFocus) Qt.callLater(reveal)
  onHeightChanged: if (activeFocus || expanded) Qt.callLater(reveal)
  onYChanged: if (activeFocus) Qt.callLater(reveal)
  Keys.onUpPressed: move(-1)
  Keys.onDownPressed: move(1)

  ShellButtonBase {
    id: primary
    width: parent.width
    height: 42
    padding: 0
    focus: true
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.name: (row.expanded ? "Collapse " : "Expand ") + (row.peer.name || "")
    Accessible.description: [row.peer.online ? "Online" : "Offline", row.tags, row.ipv4].filter(Boolean).join(", ")
    onClicked: row.toggled()
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
      color: primary.visualFocus || (primary.hovered && !name.hovered && !address.hovered) ? Theme.surfaceHover : "transparent"
      radius: Theme.controlRadius
      border.width: primary.visualFocus ? 1 : 0
      border.color: Theme.accent
    }
    contentItem: RowLayout {
      spacing: 10
      ShellSymbol {
        symbol: Status.icon(row.peer.os)
        size: 20
        Layout.leftMargin: 2
        tint: row.expanded ? Theme.accent : row.peer.online ? Theme.textSecondary : Theme.textMuted
      }
      CopyValue {
        id: name
        emphasized: true
        selected: row.expanded
        label: row.peer.name || row.peer.hostname || ""
        value: row.peer.hostname || row.peer.name || ""
        Layout.maximumWidth: Math.max(50, row.width - address.implicitWidth - (row.showTags && !row.expanded ? 158 : 86))
      }
      Text {
        id: subtitle
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        text: row.peer.expired ? "Key expired" : !row.peer.online ? Status.lastSeen(row.peer.lastSeen, row.model.now)
          : row.tags
        opacity: row.expanded && row.showTags && truncated ? 0 : 1
        textFormat: Text.PlainText
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.captionSize
        elide: Text.ElideRight
        color: row.peer.expired ? Theme.danger : Theme.textMuted
      }
      CopyValue { id: address; value: row.ipv4; showIcon: false }
      ShellSymbol {
        symbol: row.expanded ? "up" : "down"
        tint: row.expanded ? Theme.accent : Theme.textMuted
        size: 16
        Layout.rightMargin: 3
      }
    }
  }

  Loader {
    id: details
    active: row.expanded
    y: primary.height
    x: 32
    width: parent.width - x
    height: active && item ? item.implicitHeight + 8 : 0
    sourceComponent: ColumnLayout {
      spacing: 0
      RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        spacing: 8
        DetailText { text: Status.osName(row.peer.os) }
        DetailText { text: "·"; color: Theme.textMuted; visible: !!row.peer.online && !row.peer.expired }
        DetailText {
          visible: !!row.peer.online && !row.peer.expired && text !== "Unknown"
          text: row.model.connectionText
          color: text === "Direct" ? Theme.success : Theme.info
        }
        DetailText {
          visible: !!row.peer.online && !row.peer.expired
          text: row.model.pingText === "Timed out" ? "Ping timed out" : row.model.pingText
          color: row.model.pingText === "Timed out" ? Theme.warning : Theme.textPrimary
        }
        Item { Layout.fillWidth: true }
      }
      DetailText {
        Layout.fillWidth: true
        Layout.bottomMargin: 6
        visible: !!text && (!row.showTags || subtitle.truncated)
        text: row.tags
        wrapMode: Text.Wrap
      }
      Address { label: "Hostname"; value: row.peer.hostname !== row.peer.name ? row.peer.hostname || "" : "" }
      Address { label: "DNS"; value: row.peer.dnsName || "" }
      Repeater {
        model: row.addresses.filter(address => address !== row.ipv4)
        delegate: Address {
          required property string modelData
          label: modelData.includes(":") ? "IPv6" : "IPv4"
          value: modelData
        }
      }
      ShellButton {
        colors: Theme
        Layout.topMargin: 5
        visible: row.sendEnabled
        label: row.sendLabel
        glyph: "send"
        onClicked: row.sendRequested()
      }
      Rectangle { Layout.fillWidth: true; Layout.topMargin: 10; implicitHeight: 1; color: Theme.borderMuted }
    }
  }

  component DetailText: Text {
    textFormat: Text.PlainText
    color: Theme.textSecondary
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.detailSize
  }
  component Address: RowLayout {
    id: line
    required property string label
    required property string value
    visible: !!value
    Layout.fillWidth: true
    spacing: 8
    DetailText { text: line.label }
    CopyValue { value: line.value; Layout.fillWidth: true }
  }
}
