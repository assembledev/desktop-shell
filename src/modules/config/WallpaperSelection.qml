pragma Singleton

import Quickshell
import Quickshell.Io

FileView {
  readonly property string defaultPath: Quickshell.env("DESKTOP_SHELL_DEFAULT_WALLPAPER")
  property string savedPath: defaultPath

  path: Quickshell.env("DESKTOP_SHELL_WALLPAPER_FILE")
  preload: true
  watchChanges: true
  printErrors: false
  onLoaded: savedPath = text().replace(/\n$/, "") || defaultPath
  onLoadFailed: savedPath = defaultPath
  onFileChanged: reload()
}
