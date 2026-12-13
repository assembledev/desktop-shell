import QtQuick
import QtTest
import "../../src/modules/now_playing/MediaState.js" as Media
import "../../src/modules/now_playing/MediaCommands.js" as Commands

TestCase {
  name: "MediaState"

  function test_duration_arrives_late_and_resets_at_track_boundary() {
    const raw = { sourceId: "a", trackKey: "a1", title: "One", length: 10, lengthSupported: false };
    const initial = Media.mergeTrack(null, raw);
    compare(initial.length, 0);
    raw.lengthSupported = true;
    raw.length = 267;
    const updated = Media.mergeTrack(initial, raw);
    compare(updated.length, 267);
    verify(Media.sameTrack(initial, updated));
    raw.lengthSupported = false;
    compare(Media.mergeTrack(updated, raw).length, 267);
    raw.trackKey = "a2";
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
