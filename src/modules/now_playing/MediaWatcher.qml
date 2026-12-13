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
  property MprisPlayer preferredPlayer: null
  signal announced(var track)

  IpcHandler {
    target: "media"
    function status(): string {
      return JSON.stringify(MediaCommands.snapshot(Mpris.players.values, root.selectedPlayer()));
    }
    function command(action: string, player: string): string {
      return JSON.stringify(MediaCommands.command(Mpris.players.values, root.selectedPlayer(), action, player));
    }
  }

  // IPC can query the latest state. Keep the displayed player paired with
  // its track while a player and its mirrors report playback changes in turn.
  function selectedPlayer() {
    return MediaState.selectPlayer(Mpris.players.values, activePlayer, preferredPlayer, MprisPlaybackState.Paused);
  }

  function scheduleUpdate(preferred = null) {
    if (preferred?.isPlaying)
      preferredPlayer = preferred;
    if (preferred || !settle.running)
      settle.restart();
  }

  function publish() {
    const player = selectedPlayer();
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
    const announce = playing && preferredPlayer?.isPlaying
      && (!wasPlaying || !MediaState.sameTrack(currentTrack, track));
    preferredPlayer = null;
    activePlayer = player;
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
    onObjectAdded: (index, object) => root.scheduleUpdate(object.modelData)
    onObjectRemoved: root.scheduleUpdate()

    Connections {
      required property MprisPlayer modelData
      target: modelData

      function onPlaybackStateChanged() {
        root.scheduleUpdate(modelData);
      }
      function onMetadataChanged() {
        root.scheduleUpdate();
      }
      function onPostTrackChanged() {
        if (modelData.isPlaying)
          root.scheduleUpdate(modelData);
      }
      function onCanTogglePlayingChanged() {
        root.scheduleUpdate();
      }
    }
  }
}
