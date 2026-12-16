import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import "../common"
import "../config"

Item {
  id: network

  required property var controller
  property var tailscaleModel: null
  property bool tailscaleDetailsOpen: false
  signal tailscaleDetailsRequested(var trigger)
  property string profileDetailsId: ""
  signal profilesRequested(string controlId, var trigger)
  property bool compactLabels: false
  property int targetHeight: 37
  required property int itemPadding
  required property int itemGap
  required property int contentGap
  readonly property var controls: controller.controls
  readonly property int textOpticalYOffset: 1
  readonly property real fullWidth: {
    let total = Math.max(0, providers.count - 1) * network.itemGap;
    for (let i = 0; i < providers.count; i++)
      total += providers.itemAt(i)?.fullWidth || 0;
    return total;
  }

  visible: controls.length > 0
  Layout.preferredWidth: visible ? content.implicitWidth : 0
  Layout.preferredHeight: targetHeight

  function status(control) {
    const current = controller.status(control);
    if (control.id !== "tailscale" || controller.sharedTailscaleStatus || !tailscaleModel || !tailscaleModel.fresh) return current;
    return Object.assign({}, current, {active:tailscaleModel.connected,
      login:tailscaleModel.data.state === "NeedsLogin" || tailscaleModel.data.state === "NeedsMachineAuth"});
  }
  function popupTrigger(controlId) {
    for (let i = 0; i < providers.count; i++) {
      const provider = providers.itemAt(i);
      if (provider?.modelData.id === controlId && provider.detailsTrigger.visible)
        return provider.detailsTrigger;
    }
    return null;
  }
  function activate(control) { controller.activate(control); }

  RowLayout {
    id: content
    anchors.centerIn: parent
    spacing: network.itemGap

    Repeater {
      id: providers
      model: network.controls

      delegate: RowLayout {
        readonly property alias detailsTrigger: detailsArrow
        required property int index
        required property var modelData

        readonly property bool hasProfiles: network.controller.profiles(modelData).length > 1
        readonly property bool hasDetails: hasProfiles || modelData.id === "tailscale"
        readonly property int trailingPadding: hasDetails ? 2 : network.itemPadding
        readonly property real fullWidth: Math.ceil(18 + statusLabel.implicitWidth + 6
          + network.contentGap * 2 + network.itemPadding + trailingPadding)
          + (hasDetails ? 20 : 0)
          + (index < network.controls.length - 1 ? network.itemGap + 1 : 0)
        spacing: hasDetails ? 0 : network.itemGap

        Item {
          id: statusItem
          property var currentStatus: network.status(modelData)
          readonly property bool active: Boolean(currentStatus.active)
          readonly property bool login: Boolean(currentStatus.login)
          readonly property bool busy: Boolean(currentStatus.busy)
          readonly property bool failed: String(currentStatus.error || "").length > 0

          Layout.preferredWidth: statusContent.implicitWidth + network.itemPadding + trailingPadding
          Layout.preferredHeight: network.targetHeight

          BarFeedback {
            id: statusFeedback
            hovered: itemMouse.containsMouse
            pressed: itemMouse.pressed
          }

          Row {
            id: statusContent
            anchors.left: parent.left
            anchors.leftMargin: network.itemPadding
            anchors.verticalCenter: parent.verticalCenter
            spacing: network.contentGap

            Image {
              width: 18
              height: 18
              anchors.verticalCenter: parent.verticalCenter
              scale: statusFeedback.iconScale
              source: modelData.icon || ""
              fillMode: Image.PreserveAspectFit
              sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio))
              sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
            }

            Text {
              id: statusLabel
              visible: !network.compactLabels
              anchors.verticalCenter: parent.verticalCenter
              anchors.verticalCenterOffset: network.textOpticalYOffset
              text: statusItem.failed
                ? ((modelData.label || statusItem.currentStatus.text || "Network") + " !")
                : (statusItem.currentStatus.text || modelData.label || "")
              color: statusItem.failed ? Theme.danger : statusFeedback.foreground
              font.family: Theme.uiFontFamily
              font.pixelSize: 16
              font.weight: Font.Medium
            }

            Rectangle {
              width: 6
              height: 6
              radius: 3
              anchors.verticalCenter: parent.verticalCenter
              color: statusItem.failed ? Theme.danger : statusItem.busy
                ? Theme.warning
                : (statusItem.active ? Theme.success : (statusItem.login ? Theme.warning : Theme.textMuted))
            }
          }

          MouseArea {
            id: itemMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: statusItem.busy ? Qt.BusyCursor : Qt.PointingHandCursor
            onClicked: modelData.id === "tailscale" ? network.tailscaleDetailsRequested(detailsArrow) : network.activate(modelData)
          }
        }

        ShellButtonBase {
          id: detailsArrow
          readonly property bool expanded: hasProfiles ? network.profileDetailsId === modelData.id : network.tailscaleDetailsOpen
          visible: hasDetails
          hoverEnabled: true
          focusPolicy: Qt.StrongFocus
          padding: 0
          background: null
          Accessible.name: hasProfiles ? (modelData.label || modelData.id) + " profiles" : "Tailscale peers"
          Layout.preferredWidth: 20
          Layout.preferredHeight: 28
          onClicked: hasProfiles ? network.profilesRequested(modelData.id, detailsArrow) : network.tailscaleDetailsRequested(detailsArrow)

          HoverHandler { cursorShape: Qt.PointingHandCursor }

          BarFeedback {
            id: arrowFeedback
            hovered: detailsArrow.hovered || detailsArrow.visualFocus
            pressed: detailsArrow.down
            restingColor: detailsArrow.expanded ? Theme.info : Theme.textMuted
          }

          contentItem: ShellSymbol {
            symbol: "down"
            size: 16
            tint: arrowFeedback.foreground
            scale: arrowFeedback.iconScale
            rotation: detailsArrow.expanded ? 180 : 0
            Behavior on rotation { MotionNumberAnimation {} }
          }
        }

        Rectangle {
          visible: index < network.controls.length - 1
          Layout.preferredWidth: visible ? 1 : 0
          Layout.leftMargin: hasDetails && visible ? network.itemGap : 0
          Layout.preferredHeight: 14
          Layout.alignment: Qt.AlignVCenter
          color: Qt.alpha(Theme.textMuted, 0.44)
          radius: 1
        }
      }
    }
  }
}
