function finitePositive(value) {
  var number = Number(value || 0);
  return Number.isFinite(number) && number > 0 ? number : 0;
}

function trackDuration(player, previous = 0) {
  // Without length support Quickshell exposes the position as length.
  const length = player.lengthSupported ? finitePositive(player.length) : 0;
  return length || previous;
}

function normalized(value) {
  return String(value || "").trim();
}

function trackFingerprint(title, artist) {
  return normalized(title).toLocaleLowerCase()
    + "\u001f"
    + normalized(artist).toLocaleLowerCase();
}

function metadataKey(track) {
  return [track.title, track.artist, track.album, track.artwork, track.length, track.playerName].join("\u001f");
}

function mergeTrack(previous, raw) {
  var stable = previous && previous.trackKey === raw.trackKey ? previous : {};
  var title = normalized(raw.title) || stable.title || "";
  var artist = normalized(raw.artist) || stable.artist || "";
  var album = normalized(raw.album) || stable.album || "";
  var artwork = normalized(raw.artwork) || stable.artwork || "";
  var track = {
    sourceId: raw.sourceId,
    trackKey: raw.trackKey,
    title: title,
    artist: artist,
    album: album,
    artwork: artwork,
    length: finitePositive(raw.length),
    playerName: normalized(raw.playerName) || "Media",
    fingerprint: trackFingerprint(title, artist)
  };
  track.metadataKey = metadataKey(track);
  return track;
}

function formatTime(seconds) {
  if (!Number.isFinite(seconds) || seconds < 0)
    return "";
  const total = Math.floor(seconds);
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor(total / 60) % 60;
  const secs = String(total % 60).padStart(2, "0");
  return (hours > 0 ? hours + ":" + String(minutes).padStart(2, "0") : minutes) + ":" + secs;
}

function subtitle(track) {
  const title = normalized(track?.title);
  const artist = normalized(track?.artist);
  const album = normalized(track?.album);
  return [artist, album].filter((part, i, parts) => part && parts.indexOf(part) === i
    && part !== title && part !== track.playerName).join("  ·  ");
}

function key(player) {
  return player.dbusName + "\u001f" + player.uniqueId;
}

function sameTrack(previous, next) {
  if (!previous || !next)
    return false;
  return previous.sourceId === next.sourceId
    ? previous.trackKey === next.trackKey
    : previous.fingerprint === next.fingerprint;
}

// playerctld mirrors another player. When the last player exits its property
// reads fail, leaving Quickshell with the previous playback state and title.
function isDirectPlayer(player) {
  return player.dbusName !== "org.mpris.MediaPlayer2.playerctld";
}

function selectPlayer(players, current, preferred, paused, durationFor = trackDuration) {
  const playing = players.filter(p => p.isPlaying);
  if (!playing.length) {
    const resumable = players.filter(p => p.playbackState === paused);
    const candidates = resumable.length ? resumable : players;
    const available = candidates.filter(p => p.canControl && p.canPlay);
    const pool = available.length ? available : candidates;
    return pool.includes(current) ? current : pool[0] || null;
  }

  const lead = playing.includes(preferred) ? preferred : playing.includes(current) ? current : playing[0];
  if (!normalized(lead.trackTitle))
    return lead;
  // A browser and a proxy can publish the same session. Only compare
  // capabilities among matching tracks, never between unrelated players.
  const fingerprint = trackFingerprint(lead.trackTitle, lead.trackArtist);
  const matches = playing.filter(p => trackFingerprint(p.trackTitle, p.trackArtist) === fingerprint);
  let best = matches.includes(current) ? current : lead;
  for (const candidate of matches) {
    if (candidate.canTogglePlaying !== best.canTogglePlaying) {
      if (candidate.canTogglePlaying)
        best = candidate;
    } else if (durationFor(candidate) && !durationFor(best)) {
      best = candidate;
    }
  }
  return best;
}

// A small grid is enough to find a cover's strongest hue. Weight by chroma
// so a colorful detail can win against a large, nearly gray background.
function coverColor(image, fallback) {
  const pixels = image.data;
  const weight = Array(12).fill(0);
  const hue = Array(12).fill(0);
  for (let y = 0; y < 16; ++y) {
    for (let x = 0; x < 16; ++x) {
      const i = 4 * (Math.floor((y + 0.5) * image.height / 16) * image.width
                     + Math.floor((x + 0.5) * image.width / 16));
      const r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      const chroma = (Math.max(r, g, b) - Math.min(r, g, b)) / 255;
      if (pixels[i + 3] < 128 || chroma < 0.10)
        continue;
      const h = Qt.rgba(r / 255, g / 255, b / 255, 1).hsvHue;
      const bucket = Math.floor(h * 12) % 12;
      weight[bucket] += chroma;
      hue[bucket] += h * chroma;
    }
  }
  const peak = Math.max(...weight);
  return peak > 1 ? Qt.hsla(hue[weight.indexOf(peak)] / peak, 0.9, 0.75, 1) : fallback;
}
