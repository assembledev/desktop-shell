.pragma library

function command(backend, args, timeoutSeconds = 6) {
  return ["timeout", "--kill-after=1s", String(timeoutSeconds) + "s", backend].concat(args);
}

function parseJson(text, fallback) {
  try {
    return JSON.parse(text);
  } catch (error) {
    console.error("control-center: JSON parse failed: " + error);
    return fallback;
  }
}
