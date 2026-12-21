pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../common"
import "NetworkStatus.js" as Status
import "../config"

Scope {
  id: root
  property var taskHost: null
  function cancelTask() { closeDetails(); }
  onOpenChanged: { if (!open && taskHost) taskHost.releaseTask(root); }

  required property var model
  property Item popupAnchor: null
  required property var barSurface
  property bool open: false
  readonly property var screen: placement.screen
  readonly property alias surface: window
  readonly property bool wifi: model.connected && model.data.type === "wifi"
  signal wifiRequested(var screen)

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.closeDetails()
  }
  MotionTransition {
    id: transition
    enterRole: MotionNumberAnimation.PopoverEnter
    requested: root.open
  }
  Binding { target: root.model; property: "detailsActive"; value: root.open }

  function openDetails(screen, trigger) {
    if (!placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(root, placement.screen);
    popupAnchor = trigger || barSurface?.popupTrigger?.("network") || null;
    window.keyboardRequested = screen === undefined;
    open = true;
  }
  function closeDetails() { open = false; }
  function toggleDetails(screen, trigger) {
    if (open && placement.matches(screen))
      closeDetails();
    else
      openDetails(screen, trigger);
  }
  function chooseWifi() {
    const target = screen;
    closeDetails();
    wifiRequested(target);
  }
  function connectionSubtitle() {
    if (!model.connected)
      return model.data.available ? "Not connected · Choose Wi-Fi" : "Network service unavailable";
    if (!wifi)
      return "Ethernet connected · Choose Wi-Fi";
    const parts = ["Connected"];
    if (model.signalStrength !== null)
      parts.push(model.signalStrength + "%");
    const band = Status.band(model.data.frequencyMHz);
    if (band)
      parts.push(band);
    if (model.security)
      parts.push(model.security);
    return parts.join(" · ");
  }
  function addressRows() {
    if (!model.connected)
      return [];
    const rows = [];
    for (const address of model.data.ipv4 || [])
      rows.push({ label: "Local IPv4", value: address, copyable: true });
    for (const address of model.data.ipv6 || [])
      rows.push({ label: "IPv6", value: address, copyable: true });
    rows.push({ label: "Gateway", value: model.data.gateway || "", copyable: true });
    if (model.data.gateway6)
      rows.push({ label: "IPv6 gateway", value: model.data.gateway6, copyable: true });
    const dns = model.data.dns || [];
    if (dns.length === 0)
      rows.push({ label: "Link DNS", value: "", copyable: true });
    for (let i = 0; i < dns.length; i++)
      rows.push({ label: i === 0 ? "Link DNS" : "", value: dns[i], copyable: true });
    rows.push({ label: "Interface", value: model.data.interface || "", copyable: false });
    rows.push({ label: "Link rate", value: Status.linkRate(model.data.linkMbps), copyable: false });
    return rows;
  }
  readonly property string pingText: model.ping.state === "reachable" && model.ping.milliseconds !== null
    ? Number(model.ping.milliseconds).toFixed(0) + " ms" : model.ping.state === "timeout" ? "Timed out"
    : model.ping.state === "unavailable" ? "Unavailable" : "…"

  IpcHandler {
    target: "network"
    function status(): string { return JSON.stringify(root.model.snapshot()); }
    function open(): void { root.openDetails(); }
    function close(): void { root.closeDetails(); }
    function toggle(): void { root.toggleDetails(); }
  }

  BarPopupPlacement {
    id: popupPlacement
    trigger: root.popupAnchor
    screenWidth: root.screen?.width || 0
    screenHeight: root.screen?.height || 0
    barHeight: root.barSurface?.height || 0
    preferredWidth: 376
    gap: Theme.barPopoverGap
    active: root.open
    onAnchorLost: root.closeDetails()
  }

  BarOverlayWindow {
    id: window
    barSurface: root.barSurface
    targetScreen: root.screen
    requested: root.open
    presented: transition.presented
    surfaceNamespace: "quickshell:network"
    popupContent: panel
    onDismissRequested: root.closeDetails()

    MouseArea {
      anchors.fill: parent
      enabled: root.open
      onClicked: root.closeDetails()
    }
    FocusScope {
      anchors.fill: parent
      focus: root.open
      Shortcut { sequence: "Esc"; enabled: root.open; onActivated: root.closeDetails() }
      ShellPanel {
        id: panel
        x: popupPlacement.x
        y: popupPlacement.y
        width: popupPlacement.width
        height: Math.min(content.implicitHeight + 32, popupPlacement.maximumHeight)
        clip: true
        opacity: transition.progress
        transform: Translate { y: (1 - transition.progress) * -6 }
        MouseArea { anchors.fill: parent; onClicked: mouse => mouse.accepted = true }
        Flickable {
          anchors.fill: parent
          contentWidth: width
          contentHeight: content.implicitHeight + 32
          boundsBehavior: Flickable.StopAtBounds
          ScrollBar.vertical: ThemedScrollBar {}
          ColumnLayout {
            id: content
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 12
            RowLayout {
              Layout.fillWidth: true
              spacing: 10
              Layout.preferredHeight: 36
              PanelTitle { text: root.model.connected && !root.wifi ? "Ethernet" : "Network" }
              ShellButton { colors: Theme; glyph: "close"; tooltip: "Close network details"; onClicked: root.closeDetails() }
            }
            ShellTaskButton {
              Layout.fillWidth: true
              horizontalPadding: 0
              colors: Theme
              navigation: true
              active: root.wifi
              glyph: root.wifi ? root.model.icon : "wifi"
              title: root.wifi ? root.model.ssid || "Wi-Fi" : root.model.connected ? "Wi-Fi networks" : "Choose Wi-Fi"
              subtitle: root.connectionSubtitle()
              Accessible.name: "Change Wi-Fi, " + title + ", " + subtitle
              onClicked: root.chooseWifi()
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderMuted }
            ColumnLayout {
              Layout.fillWidth: true
              visible: root.model.connected
              spacing: 2
              DetailRow {
                Layout.fillWidth: true
                label: "Ping · 1.1.1.1"
                value: root.pingText
              }
              DetailRow {
                Layout.fillWidth: true
                label: "Public IPv4"
                value: root.model.publicIp.address
                placeholder: root.model.publicIp.state === "unavailable" ? root.model.publicIp.error === "timeout" ? "Lookup timed out" : "Lookup failed" : "…"
                copyable: true
              }
              Repeater {
                model: root.addressRows()
                DetailRow {
                  required property var modelData
                  Layout.fillWidth: true
                  label: modelData.label
                  value: modelData.value
                  copyable: modelData.copyable
                }
              }
              Rectangle { Layout.fillWidth: true; Layout.topMargin: 10; Layout.bottomMargin: 8; implicitHeight: 1; color: Theme.borderMuted }
              PanelTitle { section: true; text: "Current traffic" }
              RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 16
                TrafficValue { glyph: "down"; label: Status.rate(root.model.receiveRate); direction: "received" }
                TrafficValue { glyph: "up"; label: Status.rate(root.model.transmitRate); direction: "sent" }
              }
            }
            Text {
              Layout.fillWidth: true
              visible: !root.model.connected
              text: root.model.data.available ? "No active connection. Choose Wi-Fi or plug in Ethernet." : "NetworkManager is unavailable."
              color: Theme.textSecondary
              font.family: Theme.uiFontFamily
              font.pixelSize: Theme.detailSize
              wrapMode: Text.Wrap
            }
          }
        }
      }
    }
  }

  component DetailRow: RowLayout {
    id: row
    property string label: ""
    property string value: ""
    property string placeholder: "—"
    property bool copyable: false
    Layout.preferredHeight: 34
    spacing: 10
    Text {
      Layout.preferredWidth: implicitWidth
      text: row.label
      color: Theme.textSecondary
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.detailSize
    }
    Item { Layout.fillWidth: true }
    Text {
      visible: !row.copyable || !row.value
      text: row.value || row.placeholder
      color: Theme.textPrimary
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.detailSize
    }
    CopyValue {
      visible: row.copyable && !!value
      Layout.maximumWidth: Math.max(70, row.width - 110)
      value: row.value
      Accessible.name: "Copy " + (row.label || "DNS address") + ": " + row.value
    }
  }

  component TrafficValue: RowLayout {
    property string glyph
    property string label
    property string direction
    Layout.fillWidth: true
    spacing: 5
    ShellSymbol { symbol: parent.glyph; tint: Theme.info; size: 16 }
    Text { text: parent.label; color: Theme.textPrimary; font.family: Theme.uiFontFamily; font.pixelSize: Theme.detailSize }
    Text { text: parent.direction; color: Theme.textMuted; font.family: Theme.uiFontFamily; font.pixelSize: Theme.captionSize }
    Item { Layout.fillWidth: true }
  }
}
