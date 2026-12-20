import Quickshell
import Quickshell.Io

FileView {
  readonly property bool enabled: Quickshell.env("DESKTOP_SHELL_BROWSER_TABS") === "1"
  property var snapshot: ({ connected: false, session: "", tabs: [] })

  path: enabled ? Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell/browser-tabs.json" : ""
  preload: true
  watchChanges: true
  onFileChanged: reload()
  onLoadFailed: clearSnapshot()
  onLoaded: {
    try {
      const state = JSON.parse(text());
      if (state?.version !== 1 || state?.connected !== true
          || typeof state.session !== "string" || !Array.isArray(state.tabs))
        throw new Error("invalid browser tab state");
      snapshot = state;
    } catch (error) {
      clearSnapshot();
      console.error("launcher: failed to parse browser tab state: " + error);
    }
  }

  function clearSnapshot() {
    snapshot = ({ connected: false, session: "", tabs: [] });
  }
}
