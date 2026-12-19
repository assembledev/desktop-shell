import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "AudioCommands.js" as AudioCommands

Scope {
  id: root

  signal levelChanged(real level)

  property bool volumeReady: false
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  required property bool active
  readonly property var audioNodes: active ? Pipewire.nodes.values : []
  readonly property var outputDevices: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.ready && !node.isStream && node.isSink);
  })
  readonly property var inputDevices: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.ready && !node.isStream && !node.isSink);
  })
  readonly property var appStreams: audioNodes.filter(function (node) {
    return Boolean(node?.audio && node.isStream);
  })

  function setNodeVolume(node, value) {
    AudioCommands.setVolume(node, Math.max(0, Math.min(1.5, value)), true);
  }

  function toggleNodeMute(node) {
    if (node?.ready && node?.audio)
      node.audio.muted = !node.audio.muted;
  }

  function stepVolume(delta) {
    AudioCommands.stepVolume(sink, delta);
  }

  Timer {
    interval: 600
    running: true
    onTriggered: volumeReady = true
  }

  // CLI inspection temporarily tracks all nodes without keeping the hidden mixer active.
  Timer { id: audioInspection; interval: 5000 }
  PwObjectTracker {
    objects: active || audioInspection.running ? Pipewire.nodes.values : [sink, source]
  }

  IpcHandler {
    target: "audio"
    function status(): string {
      audioInspection.restart();
      return JSON.stringify(AudioCommands.snapshot(Pipewire));
    }
    function command(action: string, target: string, value: string): string {
      audioInspection.restart();
      return JSON.stringify(AudioCommands.command(Pipewire, action, target, value));
    }
  }

  Connections {
    target: sink?.audio ?? null
    function onVolumeChanged() {
      if (volumeReady)
        root.levelChanged(sink.audio.volume || 0);
    }
    function onMutedChanged() {
      if (volumeReady)
        root.levelChanged(sink?.audio?.muted ? 0 : (sink?.audio?.volume || 0));
    }
  }
}
