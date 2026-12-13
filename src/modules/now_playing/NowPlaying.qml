pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../common"
import "../config"
import "MediaState.js" as MediaState

Scope {
  id: root

  required property MediaWatcher media
  required property var taskHost
  required property bool dnd
  property var currentTrack: null
  property bool revealed: false
  readonly property bool suppressed: dnd || !!taskHost.activeTaskFor(placement.screen)
  onSuppressedChanged: if (suppressed) hide()

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: root.hide()
  }

  MotionTransition {
    id: surfaceTransition
    enterRole: MotionNumberAnimation.PopoverEnter
    requested: root.revealed
    onDismissed: root.currentTrack = null
  }

  Timer {
    id: lifetime
    interval: 4200
    running: root.revealed && !hover.hovered
    onTriggered: root.hide()
  }

  function showTrack(track) {
    if (!placement.capture() || suppressed)
      return;
    currentTrack = track;
    revealed = true;
    if (!hover.hovered)
      lifetime.restart();
  }

  function hide() {
    revealed = false;
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "custom" && event.data === "desktop-shell:dismiss-now-playing:" + placement.outputName)
        root.hide();
    }
  }

  Connections {
    target: root.media
    function onAnnounced(track) {
      root.showTrack(track);
    }
    function onCurrentTrackChanged() {
      if (!root.revealed)
        return;
      const next = root.media.currentTrack;
      if (MediaState.sameTrack(root.currentTrack, next))
        root.currentTrack = next;
      else
        root.hide();
    }
  }

  PanelWindow {
    screen: placement.screen
    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    exclusiveZone: 0
    implicitWidth: Math.min(384, Math.max(1, (placement.screen?.width || 428) - 44))
    implicitHeight: 94
    WlrLayershell.namespace: "quickshell:nowPlaying"
    WlrLayershell.layer: WlrLayer.Overlay
    anchors {
      bottom: true
      right: true
    }
    margins {
      bottom: 28
      right: 22
    }
    mask: Region { item: card }

    Item {
      id: card
      anchors.fill: parent
      opacity: surfaceTransition.progress
      enabled: root.revealed

      HoverHandler { id: hover }
      MouseArea {
        anchors.fill: parent
        onClicked: root.hide()
      }
      MediaRow {
        anchors.fill: parent
        track: root.currentTrack
        player: root.media.displayPlayer
      }
    }
  }
}
