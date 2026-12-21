.pragma library

// SVG paths use a 24x24 viewBox.
var paths = {
  "add": "M5 12h14M12 5v14",
  "more": "M5 12h.2M12 12h.2M19 12h.2",
  "search": "M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0 M15 15l6 6",
  "document": "M5 3h9l5 5v13H5Z M14 3v6h5 M8 13h8 M8 17h6",
  "inbox": "M3 13l4-9h10l4 9v6a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-6ZM3 13h5l2 3h4l2-3h5",
  "send": "M21 3L3 10l8 3 3 8zM21 3 11 13",
  "link": "M10 14l4-4 M8 16l-1 1a4 4 0 0 1-6-6l5-5a4 4 0 0 1 6 0 M16 8l1-1a4 4 0 0 1 6 6l-5 5a4 4 0 0 1-6 0",
  "image": "M3 3h18v18H3Z M3 16l6-6 5 5 3-3 4 4 M18 7a1 1 0 1 1-2 0 1 1 0 0 1 2 0",
  "hibernate": "M3 7h8l-8 12h8M14 4h7l-7 9h7",
  "arrow-right": "M4 12h16 M13 5l7 7-7 7",
  "power": "M12 2v10M18.36 6.64a9 9 0 1 1-12.72 0",
  "bell": "M6 9a6 6 0 0 1 12 0v7l2 2H4l2-2zM10 21h4",
  "speaker": "M3 9h4l5-4v14l-5-4H3zM15 8c2 2 2 6 0 8M18 5c4 4 4 10 0 14",
  "close": "M6 6l12 12M18 6L6 18",
  "bluetooth": "M7 7l10 10-5 4V3l5 4L7 17",
  "refresh": "M20 8a8 8 0 1 0 .5 7M20 3v5h-5",
  "headphones": "M4 14v-3a8 8 0 0 1 16 0v3M4 12H3v8h4v-8H4M20 12h1v8h-4v-8h3",
  "calendar": "M5 5h14a1 1 0 0 1 1 1v14H4V6a1 1 0 0 1 1-1zM8 3v4M16 3v4M4 10h16M8 14h.01M12 14h.01M16 14h.01M8 17h.01M12 17h.01",
  "up": "M5 15.5l7-7 7 7",
  "control": "M4 7h16M4 17h16M8 4v6M16 14v6",
  "mic-off": "M9 7V5a3 3 0 0 1 6 0v7M6 11v1a6 6 0 0 0 10 4M18 11v1M12 18v4M9 22h6M3 3l18 18",
  "moon": "M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z",
  "down": "M5 8.5l7 7 7-7",
  "check": "M5 12l4 4L19 6",
  "wifi": "M3 8.5C8.2 4.2 15.8 4.2 21 8.5M6.5 12C9.7 9.3 14.3 9.3 17.5 12M10 15.5C11.1 14.6 12.9 14.6 14 15.5M12 19h.01",
  "wifi-medium": "M6.5 12C9.7 9.3 14.3 9.3 17.5 12M10 15.5C11.1 14.6 12.9 14.6 14 15.5M12 19h.01",
  "wifi-weak": "M10 15.5C11.1 14.6 12.9 14.6 14 15.5M12 19h.01",
  "wifi-minimal": "M12 19h.01",
  "network-off": "M3 3l18 18M8 6.1c4.4-1 9.2-.2 13 2.4M3 8.5l1.3-1M6.5 12c1.2-1 2.5-1.6 3.8-1.9M15 10.5l2.5 1.5M10 15.5c1.1-.9 2.9-.9 4 0M12 19h.01",
  "ethernet": "M5 3h14v12h-4v6H9v-6H5ZM8 3v5M12 3v5M16 3v5M9 15h6",
  "copy": "M8 8h13v13H8ZM16 8V3H3v13h5",
  "stack": "M4 4h16v9H4zM5 16.5h14M7 20h10",
  "back": "M15.5 5l-7 7 7 7",
  "keyboard": "M3 6h18v12H3zM6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12h.01M10 12h.01M14 12h.01M18 12h.01M7 15h10",
  "sun": "M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5L19 19M5 19l1.5-1.5M17.5 6.5L19 5",
  "mic": "M9 5a3 3 0 0 1 6 0v7a3 3 0 0 1-6 0zM6 11v1a6 6 0 0 0 12 0v-1M12 18v4M9 22h6",
  "mouse": "M7 8a5 5 0 0 1 10 0v8a5 5 0 0 1-10 0zM12 3v7",
  "mute": "M3 9h4l5-4v14l-5-4H3zM16 9l5 6M21 9l-5 6",
  "right": "M8.5 5l7 7-7 7",
  "focus": "M8 3H3v5M16 3h5v5M3 16v5h5M21 16v5h-5M8 12h8M12 8v8",
  "lock": "M7 10V7a5 5 0 0 1 10 0v3M5 10h14v11H5zM12 14v3",
  "display": "M4 4h16a1 1 0 0 1 1 1v12H3V5a1 1 0 0 1 1-1zM12 17v4M8 21h8",
  "warning": "M12 3L22 21H2Z M12 9v5 M12 17h.01",
  "trash": "M3 6h18 M9 6V3h6v3 M5 6l1 15h12l1-15 M10 10v7 M14 10v7",
  "eye": "M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6S2 12 2 12 M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0",
  "eye-off": "M3 3l18 18 M9.5 6.3A12.4 12.4 0 0 1 12 6c6.5 0 10 6 10 6a18 18 0 0 1-3.1 3.7 M6 7.5A19 19 0 0 0 2 12s3.5 6 10 6a13 13 0 0 0 4.4-.7",
  "star": "M12 3l2.8 5.7 6.2.9-4.5 4.4 1.1 6.2-5.6-3-5.6 3L7.5 14 3 9.6l6.2-.9Z",
  "phone": "M7 2h10v20H7Z M10 18h4",
  "game": "M7 7h10c3 0 4 2 5 8 .3 2-1.5 4-3 2l-3-3H8l-3 3c-1.5 2-3.3 0-3-2 1-6 2-8 5-8Z M6 10v4 M4 12h4 M16 11h.01 M19 13h.01",
  "media-paused": "M6 5h1.7v14H6zM16 5h1.7v14H16z",
  "media-play": "M6 4l13 8-13 8Z",
  "media-previous": "M5 5v14M19 5L8 12l11 7Z",
  "media-next": "M19 5v14M5 5l11 7-11 7Z",
  "music": "M9 18V5l12-2v13 M9 18c0 2-6 3-6 0s6-2 6 0 M21 16c0 2-6 3-6 0s6-2 6 0"
};

function path(symbol) { return paths[symbol] || paths.control; }

// Partial signal glyphs retain the full silhouette at reduced contrast.
function backgroundPath(symbol) {
  return symbol === "wifi-medium" || symbol === "wifi-weak" || symbol === "wifi-minimal" ? paths.wifi : "";
}
