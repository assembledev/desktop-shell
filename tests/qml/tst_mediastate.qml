import QtQuick
import QtTest
import "../../src/modules/now_playing/MediaState.js" as Media
import "../../src/modules/now_playing/MediaCommands.js" as Commands

TestCase {
  name: "MediaState"

  function test_duration_withdrawn_before_publication() {
    const player = { lengthSupported: false, length: 10 };
    let duration = Media.trackDuration(player);
    compare(duration, 0);
    player.lengthSupported = true;
    player.length = 175;
    duration = Media.trackDuration(player, duration);
    player.lengthSupported = false;
    player.length = 0.05;
    duration = Media.trackDuration(player, duration);
    compare(duration, 175);
    compare(Commands.snapshot([player], player, () => duration).players[0].length, 175);
    // A new track starts without the previous duration.
    compare(Media.trackDuration(player), 0);
  }

  function test_duration_corrections_and_track_boundary() {
    const player = { lengthSupported: true, length: 178 };
    const raw = { sourceId: "a", trackKey: "a1", title: "One", length: Media.trackDuration(player) };
    const initial = Media.mergeTrack(null, raw);
    player.length = 179;
    raw.length = Media.trackDuration(player, initial.length);
    const updated = Media.mergeTrack(initial, raw);
    compare(updated.length, 179);
    verify(Media.sameTrack(initial, updated));
    raw.trackKey = "a2";
    raw.length = 0;
    const next = Media.mergeTrack(updated, raw);
    compare(next.length, 0);
    verify(!Media.sameTrack(updated, next));
  }

  function test_unknown_duration_and_formatting() {
    for (const value of [-1, 0, NaN, Infinity])
      compare(Commands.describe({ length: value, lengthSupported: true }).length, null);
    compare(Commands.describe({ length: 22, lengthSupported: false }).length, null);
    compare(Media.formatTime(-1), "");
    compare(Media.formatTime(0), "0:00");
    compare(Media.formatTime(72.5), "1:12");
    compare(Media.formatTime(3627), "1:00:27");
    compare(Media.subtitle({ title: "One", artist: "Band", album: "Band" }), "Band");
    compare(Media.subtitle({ title: "One", artist: "One", album: "Music", playerName: "Music" }), "");
  }

  function test_playerctld_outlives_last_player() {
    const proxy = { dbusName: "org.mpris.MediaPlayer2.playerctld", isPlaying: true, trackTitle: "Old" };
    const real = { dbusName: "org.mpris.MediaPlayer2.mpv", playbackState: 2 };
    const players = [proxy, real].filter(Media.isDirectPlayer);
    compare(Media.selectPlayer(players, proxy, proxy, 2), real);
    compare(Commands.command(players, real, "play", proxy.dbusName).error.code, "not-found");

    const remaining = [proxy].filter(Media.isDirectPlayer);
    const active = Media.selectPlayer(remaining, real, proxy, 2);
    compare(active, null);
    compare(Commands.snapshot(remaining, active).players.length, 0);
  }

  function test_paused_before_idle_and_sticky_resume() {
    const idle = { playbackState: 0 };
    const paused = { playbackState: 2, canPlay: true, canControl: true };
    const another = { playbackState: 2, canPlay: true, canControl: true };
    compare(Media.selectPlayer([idle, paused], idle, null, 2), paused);
    verify(Media.selectPlayer([another, paused], paused, null, 2) === paused);
    compare(Media.selectPlayer([], paused, null, 2), null);
  }

  function test_matching_provider_can_supply_length_without_a_new_track() {
    const a = { isPlaying: true, trackTitle: "One", trackArtist: "A", canTogglePlaying: true };
    const b = Object.assign({}, a, {lengthSupported: true, length: 267});
    compare(Media.selectPlayer([a, b], a, b, 2), b);
    const first = Media.mergeTrack(null, { sourceId: "a", trackKey: "a1", title: "One", artist: "A" });
    const mirror = Media.mergeTrack(null, { sourceId: "b", trackKey: "b1", title: "One", artist: "A" });
    verify(Media.sameTrack(first, mirror));
    b.lengthSupported = false;
    const durationFor = player => player === b ? 267 : 0;
    compare(Media.selectPlayer([a, b], a, null, 2, durationFor), b);
    b.lengthSupported = true;
    b.canTogglePlaying = false;
    compare(Media.selectPlayer([a, b], a, b, 2), a);
    b.trackArtist = "B";
    compare(Media.selectPlayer([a, b], a, b, 2), b);
    compare(Media.selectPlayer([a, b], a, null, 2), a);
  }

  function test_artwork_palette() {
    function pixel(r, g, b, a) {
      return { width: 1, height: 1, data: [r, g, b, a] };
    }
    const fallback = Qt.rgba(0.65, 0.55, 0.95, 1);
    compare(Media.coverColor(pixel(100, 100, 100, 255), fallback), fallback);
    compare(Media.coverColor(pixel(255, 0, 0, 0), fallback), fallback);
    const warm = Media.coverColor(pixel(220, 65, 32, 255), fallback);
    const cool = Media.coverColor(pixel(32, 137, 220, 255), fallback);
    verify(warm.r > warm.g && warm.g > warm.b);
    verify(cool.b > cool.g && cool.g > cool.r);
  }
}
