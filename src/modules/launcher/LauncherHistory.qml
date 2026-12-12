import Quickshell
import Quickshell.Io
import "LauncherSearch.js" as LauncherSearch

FileView {
  id: root

  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME")
    || Quickshell.env("HOME") + "/.local/state"
  property var entries: ({})
  property var pending: ({})
  property bool initialized: false
  signal refreshed(bool initial)

  path: stateHome + "/desktop-shell/launcher-usage.json"
  preload: true
  watchChanges: true
  printErrors: false
  onFileChanged: reload()
  onLoaded: loadHistory(text())
  onLoadFailed: loadHistory("{}")

  function save() {
    setText(JSON.stringify(entries));
  }

  function loadHistory(raw) {
    const initial = !initialized;
    let history = ({});
    try {
      const parsed = JSON.parse(raw);
      history = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({});
    } catch (error) {
      console.error("launcher: failed to parse usage history: " + error);
    }
    entries = LauncherSearch.mergeUsageHistory(history, pending);
    initialized = true;
    if (Object.keys(pending).length > 0) {
      pending = ({});
      // Let FileView retire the reader before starting its atomic write.
      Qt.callLater(root.save);
    }
    refreshed(initial);
  }

  function recordLaunch(entryId) {
    const now = Math.floor(Date.now() / 1000);
    if (!initialized) {
      pending = LauncherSearch.recordUsage(pending, entryId, now);
      return;
    }
    entries = LauncherSearch.recordUsage(entries, entryId, now);
    save();
  }
}
