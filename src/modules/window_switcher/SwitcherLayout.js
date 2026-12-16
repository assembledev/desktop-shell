.pragma library

function savedLayouts(text) {
  const layouts = Object.create(null);
  for (const line of String(text || "").split("\n")) {
    const match = /^([1-9]\d*) (dwindle|scrolling|monocle)$/.exec(line);
    if (match && Number(match[1]) <= 2147483647)
      layouts[match[1]] = match[2];
  }
  return layouts;
}

function workspaceRows(items, capacity = Infinity) {
  const rows = new Map();
  for (const item of items) {
    if (!rows.has(item.y))
      rows.set(item.y, []);
    rows.get(item.y).push(item);
  }
  const arranged = [];
  for (const y of Array.from(rows.keys()).sort((a, b) => a - b)) {
    const row = rows.get(y).sort((a, b) => a.x - b.x);
    for (let index = 0; index < row.length; index += capacity)
      arranged.push(row.slice(index, index + capacity));
  }
  return arranged;
}

function monitorSize(monitor) {
  const scale = Math.max(0.1, Number(monitor?.scale || 1));
  const rotated = Number(monitor?.transform || 0) % 2 !== 0;
  const width = Math.max(1, Number(monitor?.width || 1920) / scale);
  const height = Math.max(1, Number(monitor?.height || 1080) / scale);
  return { width: rotated ? height : width, height: rotated ? width : height };
}

function windowRect(win) {
  const x = Number(win?.at?.[0] || 0);
  const y = Number(win?.at?.[1] || 0);
  const width = Math.max(1, Number(win?.size?.[0] || 1));
  const height = Math.max(1, Number(win?.size?.[1] || 1));
  return {
    left: x, right: x + width, top: y, bottom: y + height,
    centerX: x + width / 2, centerY: y + height / 2
  };
}

function tapeBounds(windows, monitor, width) {
  const origin = Number(monitor?.x || 0);
  const columns = new Map();
  for (const win of windows) {
    if (win.floating)
      continue;
    const rect = windowRect(win);
    const left = rect.left - origin;
    const right = rect.right - origin;
    columns.set(left, Math.max(right, columns.get(left) ?? right));
  }
  const spans = Array.from(columns, ([left, right]) => ({ left, right }));
  const left = Math.min(0, ...spans.map(span => span.left));
  const right = Math.max(width, ...spans.map(span => span.right));
  return { left, width: right - left, spans };
}

function previewLayout(mode, frameWidth, frameHeight, monitor, windows) {
  const tiles = Object.create(null);
  if (windows.length === 1 && !windows[0].floating) {
    tiles[windows[0].address] = { x: 0, y: 0, width: frameWidth, height: frameHeight };
    return { tiles, extent: frameWidth, viewportX: 0, screenWidth: frameWidth, spans: [] };
  }

  const size = monitorSize(monitor);
  const scale = Math.min(frameWidth / size.width, frameHeight / size.height);
  const origin = { x: Number(monitor?.x || 0), y: Number(monitor?.y || 0) };
  const screenWidth = size.width * scale;
  const screenHeight = size.height * scale;
  const tape = mode === "scrolling" ? tapeBounds(windows, monitor, size.width) : null;
  const screenX = Math.max(0, (frameWidth - (tape?.width || size.width) * scale) / 2);
  const screenY = Math.max(0, (frameHeight - screenHeight) / 2);
  const viewportX = screenX - (tape?.left || 0) * scale;
  let extent = Math.max(frameWidth, (tape?.width || size.width) * scale);

  if (mode === "monocle" && windows.length > 1) {
    const margin = 8;
    const gap = 8;
    const width = (frameWidth - 2 * margin - gap) / 2;
    const height = Math.min(frameHeight - 2 * margin, width * 0.78 + 22);
    extent = 2 * margin + windows.length * (width + gap) - gap;
    windows.forEach((win, index) => {
      tiles[win.address] = { x: margin + index * (width + gap), y: (frameHeight - height) / 2, width, height };
    });
  } else {
    for (const win of windows) {
      const rect = windowRect(win);
      tiles[win.address] = {
        x: viewportX + (rect.left - origin.x) * scale,
        y: screenY + (rect.top - origin.y) * scale,
        width: (rect.right - rect.left) * scale,
        height: (rect.bottom - rect.top) * scale
      };
    }
  }

  return {
    tiles, extent, viewportX: mode === "monocle" ? 0 : viewportX, screenWidth,
    spans: tape ? tape.spans.map(span => ({
      x: viewportX + span.left * scale, width: (span.right - span.left) * scale
    })) : []
  };
}

function revealOffset(start, length, offset, viewport, extent) {
  let target = offset;
  if (length >= viewport)
    target = start + (length - viewport) / 2;
  else if (start < offset)
    target = start;
  else if (start + length > offset + viewport)
    target = start + length - viewport;
  return Math.max(0, Math.min(extent - viewport, target));
}
