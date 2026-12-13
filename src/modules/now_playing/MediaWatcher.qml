pragma ComponentBehavior: Bound

import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Io
import "MediaState.js" as MediaState
import "MediaCommands.js" as MediaCommands

Scope {
  id: root

  property MprisPlayer activePlayer: null
  property var currentTrack: null
  // Never send controls to another session while metadata is settling.
  readonly property MprisPlayer displayPlayer: activePlayer && currentTrack
    && MediaState.key(activePlayer) === currentTrack.trackKey ? activePlayer : null
  property bool wasPlaying: false
  property MprisPlayer pendingAnnouncement: null
  signal announced(var track)

  IpcHandler {
    target: "media"
    function status(): string {
      return JSON.stringify(MediaCommands.snapshot(Mpris.players.values, root.activePlayer));
    }
    function command(action: string, player: string): string {
      return JSON.stringify(MediaCommands.command(Mpris.players.values, root.activePlayer, action, player));
    }
  }

  // Select controls immediately and coalesce metadata updates for the view.
  function select(preferred = null) {
    activePlayer = MediaState.selectPlayer(Mpris.players.values, activePlayer, preferred, MprisPlaybackState.Paused);
    if (preferred?.isPlaying && preferred === activePlayer)
      pendingAnnouncement = preferred;
    if (activePlayer !== pendingAnnouncement || !activePlayer?.isPlaying)
      pendingAnnouncement = null;
    if (!settle.running)
      settle.start();
  }

  function publish() {
    const player = activePlayer;
    const track = player && player.playbackState !== MprisPlaybackState.Stopped && player.trackTitle.trim()
      ? MediaState.mergeTrack(currentTrack, {
          sourceId: player.dbusName,
          trackKey: MediaState.key(player),
          title: player.trackTitle,
          artist: player.trackArtist,
          album: player.trackAlbum,
          artwork: player.trackArtUrl,
          lengthSupported: player.lengthSupported,
          length: player.length,
          playerName: player.identity || player.desktopEntry
        }) : null;
    const playing = !!player?.isPlaying && !!track;
    const announce = playing && pendingAnnouncement === player
      && (!wasPlaying || !MediaState.sameTrack(currentTrack, track));
    pendingAnnouncement = null;
    wasPlaying = playing;
    if (currentTrack?.trackKey !== track?.trackKey || currentTrack?.metadataKey !== track?.metadataKey)
      currentTrack = track;
    if (announce)
      announced(track);
  }

  Timer {
    id: settle
    interval: 120
    onTriggered: root.publish()
  }

  Instantiator {
    model: Mpris.players
    // Players such as mpv may already be playing when MPRIS discovers them.
    onObjectAdded: (index, object) => root.select(object.modelData)
    onObjectRemoved: Qt.callLater(root.select)

    Connections {
      required property MprisPlayer modelData
      target: modelData

      function onPlaybackStateChanged() {
        root.select(modelData);
      }
      function onMetadataChanged() {
        root.select();
      }
      function onPostTrackChanged() {
        if (modelData.isPlaying)
          root.select(modelData);
      }
      function onCanTogglePlayingChanged() {
        root.select();
      }
    }
  }
}
