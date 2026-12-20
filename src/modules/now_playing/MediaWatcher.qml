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

  readonly property var players: Mpris.players.values.filter(MediaState.isDirectPlayer)
  property MprisPlayer activePlayer: null
  property var currentTrack: null
  // Never send controls to another session while metadata is settling.
  readonly property MprisPlayer displayPlayer: activePlayer && currentTrack
    && MediaState.key(activePlayer) === currentTrack.trackKey ? activePlayer : null
  property bool wasPlaying: false
  property MprisPlayer preferredPlayer: null
  signal announced(var track)

  function control(action, player = "active") {
    return MediaCommands.command(players, selectedPlayer(), action, player);
  }

  IpcHandler {
    target: "media"
    function status(): string {
      return JSON.stringify(MediaCommands.snapshot(root.players, root.selectedPlayer(), root.durationFor));
    }
    function showTrack(): string {
      const player = root.displayPlayer;
      if (!player || player.playbackState === MprisPlaybackState.Stopped)
        return JSON.stringify({ error: { code: "not-found", message: "No current track" } });
      root.announced(root.currentTrack);
      return JSON.stringify({ accepted: true, player: player.dbusName, action: "show" });
    }
    function command(action: string, player: string): string {
      return JSON.stringify(root.control(action, player));
    }
  }

  function durationFor(player) {
    const index = Mpris.players.values.indexOf(player);
    return observers.objectAt(index)?.duration ?? MediaState.trackDuration(player);
  }

  // IPC can query the latest state. Keep the displayed player paired with
  // its track while a player and its mirrors report playback changes in turn.
  function selectedPlayer() {
    return MediaState.selectPlayer(players, activePlayer, preferredPlayer,
                                   MprisPlaybackState.Paused, durationFor);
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
          length: durationFor(player),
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
    id: observers
    model: Mpris.players
    // Players such as mpv may already be playing when MPRIS discovers them.
    onObjectAdded: (index, object) => {
      if (object.enabled)
        root.scheduleUpdate(object.modelData);
    }
    onObjectRemoved: root.scheduleUpdate()

    Connections {
      required property MprisPlayer modelData
      target: modelData
      // A late mirror event must not overwrite the newest real player.
      enabled: MediaState.isDirectPlayer(modelData)

      // Browsers can withdraw a valid duration before the UI settles.
      // Keep it for this player's current track only.
      property real duration: 0
      Component.onCompleted: duration = MediaState.trackDuration(modelData)
      function onLengthChanged() {
        duration = MediaState.trackDuration(modelData, duration);
      }
      function onPlaybackStateChanged() {
        root.scheduleUpdate(modelData);
      }
      function onMetadataChanged() {
        root.scheduleUpdate();
      }
      function onPostTrackChanged() {
        duration = MediaState.trackDuration(modelData);
        if (modelData.isPlaying)
          root.scheduleUpdate(modelData);
      }
      function onCanTogglePlayingChanged() {
        root.scheduleUpdate();
      }
    }
  }
}
