pragma Singleton

import QtQuick
import Quickshell
import "../launcher/LauncherSearch.js" as LauncherSearch

QtObject {
  readonly property var identities: LauncherSearch.applicationIdentityIndex(DesktopEntries.applications.values || [])

  function forWindow(window) {
    return LauncherSearch.applicationForWindow(identities, window);
  }
}
