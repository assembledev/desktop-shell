pragma ComponentBehavior: Bound
//@ pragma UseQApplication
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "modules/common"
import "modules/bar"
import "modules/calendar"
import "modules/cheatsheet"
import "modules/clipboard_history"
import "modules/control_center"
import "modules/launcher"
import "modules/lock"
import "modules/now_playing"
import "modules/network"
import "modules/tailscale"
import "modules/tailscale/TailscaleStatus.js" as TailscaleStatus
import "modules/wallpaper_picker"
import "modules/window_switcher"
import "modules/config"

ShellRoot {
  id: root
  ScreenPlacement { id: commandPlacement; configuration: ShellConfig }

  function barFor(screen) {
    return bars.instances.find(bar => bar.screen === screen) || null;
  }

  readonly property var popupInputWindows: {
    let windows = [];
    for (const bar of bars.instances)
      windows = windows.concat(bar.popupInputWindows);
    return windows;
  }

  property var activeTasks: ({})

  function activeTaskFor(screen) {
    return activeTasks[String(screen?.name || "")] || null;
  }

  function requestTask(task, screen) {
    const output = String(screen?.name || "");
    if (output.length === 0)
      return;
    const previous = activeTasks[output];
    if (previous === task)
      return;
    const next = Object.assign({}, activeTasks);
    for (const name of Object.keys(next)) {
      if (next[name] === task)
        delete next[name];
    }
    next[output] = task;
    activeTasks = next;
    // Unmap exclusive layers before the replacement grabs focus. A late
    // unmap can clear the new grab on an empty workspace.
    if (previous && previous !== task)
      previous.cancelTask();
  }

  function releaseTask(task) {
    const next = Object.assign({}, activeTasks);
    let changed = false;
    for (const output of Object.keys(next)) {
      if (next[output] === task) {
        delete next[output];
        changed = true;
      }
    }
    if (changed)
      activeTasks = next;
  }

  IpcHandler {
    target: "desktopShell"
    function ping(): bool { return true; }
    function identity(): string {
      return JSON.stringify({ version: Quickshell.env("DESKTOP_SHELL_VERSION"), build: Quickshell.env("DESKTOP_SHELL_BACKEND") });
    }
  }

  BarState {
    id: barState
    dnd: controlCenter.inbox.dnd
    notificationUnread: controlCenter.inbox.notifications.length > 0
    metricsVisible: bars.instances.some(bar => bar.metricsVisible)
    ramDetailsVisible: bars.instances.some(bar => bar.ramDetailsVisible)
    vramVisible: bars.instances.some(bar => bar.vramVisible)
    onPowerRequested: action => {
      const screen = commandPlacement.capture();
      root.barFor(screen)?.powerMenu.request(action, true);
    }
  }
  Variants {
    id: bars
    model: ShellConfig.barScreens
    Bar {
      id: bar
      required property var modelData
      screen: modelData
      sharedState: barState
      taskHost: root
      tailscaleDetailsOpen: tailscaleDetails.open && tailscaleDetails.screen === screen
      onTailscaleToggleRequested: trigger => tailscaleDetails.toggleDetails(screen, trigger)
      profileDetailsId: networkProfiles.open && networkProfiles.screen === screen ? networkProfiles.controlId : ""
      onProfilesToggleRequested: (controlId, trigger) => networkProfiles.toggleDetails(controlId, screen, trigger)
      networkDetailsOpen: networkDetails.open && networkDetails.screen === screen
      onCalendarToggleRequested: trigger => calendar.toggleCalendar(screen, trigger)
      onControlCenterToggleRequested: controlCenter.toggleOpen(false, screen)
      onNetworkToggleRequested: trigger => networkDetails.toggleDetails(screen, trigger)
    }
  }
  CalendarPopup {
    taskHost: root
    id: calendar
    barSurface: root.barFor(screen)?.surface || null
  }
  CheatSheet { id: cheatSheet; taskHost: root }
  ClipboardHistory { taskHost: root }
  ControlCenter {
    batteryState: barState.batteryState
    media: mediaWatcher
    taskHost: root
    id: controlCenter
    barHovered: bars.instances.some(bar => bar.hovered)
    barSurface: root.barFor(screen)?.surface || null
    onFocusBarVisibilityRequested: visible => barState.barOpen = visible
  }
  BatteryNotifications {
    inbox: controlCenter.inbox
    data: inbox.dndReady ? barState.batteryState.data : ({ available: false })
  }
  NetworkDetails {
    taskHost: root
    id: networkDetails
    model: barState.connection
    barSurface: root.barFor(screen)?.surface || null
    onWifiRequested: screen => controlCenter.openWifiPage(false, screen)
  }
  TailscaleDetails {
    taskHost: root
    id: tailscaleDetails
    model: barState.tailscale
    networkController: barState.network
    barSurface: root.barFor(screen)?.surface || null
    onNotificationRequested: message => controlCenter.inbox.post(message)
  }
  NetworkProfiles {
    taskHost: root
    id: networkProfiles
    controller: barState.network
    barSurface: root.barFor(screen)?.surface || null
  }
  Connections {
    target: barState.tailscale
    function onFilesReceived(files) {
      controlCenter.inbox.post(TailscaleStatus.receivedNotification(files,
        barState.network.tailscaleControl?.icon, batch => tailscaleDetails.saveReceived(batch)));
    }
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom")
        return;
      switch (event.data) {
      case "desktop-shell:cheatsheet:toggle": return cheatSheet.toggle();
      case "desktop-shell:wallpaper:open": return wallpaperPicker.openPicker();
      case "desktop-shell:media:toggle": return mediaWatcher.control("toggle");
      case "desktop-shell:media:previous": return mediaWatcher.control("previous");
      case "desktop-shell:media:next": return mediaWatcher.control("next");
      }
      const prefix = "desktop-shell:dismiss-shell-popup:";
      if (String(event.data || "").startsWith(prefix)) {
        const output = String(event.data).slice(prefix.length);
        root.activeTasks[output]?.cancelTask();
      }
    }
  }
  Connections {
    target: barState
    function onBarOpenChanged() { if (!barState.barOpen) { calendar.closeCalendar(); networkDetails.closeDetails(); tailscaleDetails.closeDetails(); networkProfiles.closeDetails(); } }
  }
  Launcher { taskHost: root }
  LockPreview {}
  MediaWatcher { id: mediaWatcher }
  NowPlaying {
    media: mediaWatcher
    taskHost: root
    dnd: controlCenter.inbox.dnd
  }
  WallpaperBackground { id: wallpaperBackground }
  WallpaperPicker { id: wallpaperPicker; taskHost: root; wallpaper: wallpaperBackground }
  WindowSwitcher { taskHost: root }
}
