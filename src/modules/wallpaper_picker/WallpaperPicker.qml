pragma ComponentBehavior: Bound
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "../common"
import "../config"

Scope {
  id: shell
  required property WallpaperBackground wallpaper
  property var taskHost: null
  function cancelTask() {
    if (applyPath.length > 0)
      close();
    else
      cancel();
    surfaceTransition.snapDismissed();
  }
  onOpenChanged: { if (!open && taskHost) taskHost.releaseTask(shell); }

  ScreenPlacement {
    id: placement
    configuration: ShellConfig
    onRemoved: {
      if (shell.applyPath.length > 0)
        shell.close();
      else
        shell.cancel();
    }
  }
  MotionTransition {
    id: surfaceTransition
    requested: shell.open
  }

  property string backend: Quickshell.env("DESKTOP_SHELL_BACKEND")
  readonly property string currentPath: wallpaper.savedPath
  property var allWallpapers: []
  property bool open: false
  property bool ready: false
  property bool closing: false
  property string applyPath: ""
  property string applyError: ""

  function itemAt(index) {
    if (index < 0 || index >= filteredModel.count)
      return null;
    return filteredModel.get(index);
  }

  function currentItem() {
    return itemAt(carousel.currentIndex);
  }

  function applyFilter() {
    var previous = currentItem();
    var previousPath = previous ? previous.path : shell.currentPath;
    var query = search.text.toLowerCase().trim();

    filteredModel.clear();

    for (var i = 0; i < allWallpapers.length; i++) {
      var item = allWallpapers[i];
      if (query.length === 0 || item.relativePath.toLowerCase().indexOf(query) !== -1)
        filteredModel.append(item);
    }

    var nextIndex = 0;
    for (var j = 0; j < filteredModel.count; j++) {
      if (filteredModel.get(j).path === previousPath) {
        nextIndex = j;
        break;
      }
    }

    carousel.currentIndex = filteredModel.count > 0 ? nextIndex : -1;
    Qt.callLater(shell.schedulePreview);
  }

  function schedulePreview() {
    if (!open || closing || !ready)
      return;

    // Start the first decode immediately. During a scroll, skip intermediate images.
    if (!previewDebounce.running) {
      if ((currentItem()?.path || currentPath) === wallpaper.requestedPath)
        return;
      previewCurrent();
    }
    previewDebounce.restart();
  }

  function previewCurrent() {
    const path = currentItem()?.path || currentPath;
    wallpaper.previewPath = path === currentPath ? "" : path;
  }

  function finishLoading() {
    ready = true;
    applyFilter();
    if (open)
      search.forceActiveFocus();
  }

  function commitCurrent() {
    if (closing)
      return;

    var item = currentItem();
    if (!item)
      return;

    closing = true;
    applyError = "";
    applyPath = item.path;
    previewDebounce.stop();
    applyTimeout.restart();
    wallpaper.previewPath = applyPath;
    finishPreview();
  }

  function finishPreview() {
    if (!applyPath || applyProc.running || wallpaper.requestedPath !== applyPath)
      return;
    if (wallpaper.failed) {
      failApply("Could not load wallpaper");
    } else if (wallpaper.ready) {
      applyTimeout.stop();
      applyProc.running = true;
    }
  }

  function failApply(message) {
    applyTimeout.stop();
    applyPath = "";
    closing = false;
    applyError = message;
    if (open)
      carousel.forceActiveFocus();
    else
      wallpaper.clearPreview();
  }

  function cancel() {
    if (closing)
      return;

    closing = true;
    previewDebounce.stop();
    wallpaper.clearPreview();
    close();
  }

  function openPicker(screen) {
    if (applyPath.length > 0 || !placement.capture(screen))
      return;
    if (taskHost)
      taskHost.requestTask(shell, placement.screen);
    if (open)
      return;
    closing = false;
    ready = false;
    applyError = "";
    search.text = "";
    filteredModel.clear();
    open = true;
    listProc.running = true;
  }

  function close() {
    open = false;
  }

  IpcHandler {
    target: "wallpaperPicker"
    function pick() { shell.openPicker(); }
    function close() { shell.cancel(); }
  }

  Process {
    id: listProc

    command: [shell.backend, "wallpaper", "list"]

    stdout: StdioCollector {
      onStreamFinished: {
        try {
          shell.allWallpapers = JSON.parse(text);
        } catch (error) {
          shell.allWallpapers = [];
          console.error("wallpaper-picker: failed to parse wallpaper list: " + error);
        }

        shell.finishLoading();
      }
    }
  }

  Timer {
    id: previewDebounce
    interval: 120
    onTriggered: shell.previewCurrent()
  }

  Connections {
    target: shell.wallpaper
    function onReadyChanged() { shell.finishPreview(); }
    function onFailedChanged() { shell.finishPreview(); }
  }

  Timer {
    id: applyTimeout
    interval: 8000
    onTriggered: shell.failApply("Wallpaper did not finish loading")
  }

  Process {
    id: applyProc
    property string errorOutput: ""
    command: [shell.backend, "wallpaper", "set", shell.applyPath]
    onStarted: errorOutput = ""
    stderr: StdioCollector { onStreamFinished: applyProc.errorOutput = text }
    onRunningChanged: {
      // FailedToStart has no exited signal. Normal exits clear applyPath first.
      if (!running && shell.applyPath.length > 0)
        shell.failApply("Could not start wallpaper command");
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode === 0 && exitStatus === 0) {
        shell.wallpaper.accept(shell.applyPath);
        shell.applyPath = "";
        shell.close();
      } else {
        shell.failApply(errorOutput.trim().replace(/^desktop-shell: /, "") || "Could not apply wallpaper");
      }
    }
  }

  ListModel {
    id: filteredModel
  }

  PanelWindow {
    screen: placement.screen
    id: panel

    visible: surfaceTransition.presented && placement.screen !== null
    color: "transparent"
    implicitHeight: launcher.height + 50

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell:wallpaperPicker"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: shell.open
      ? WlrKeyboardFocus.Exclusive
      : WlrKeyboardFocus.None

    anchors.left: true
    anchors.right: true
    anchors.bottom: true

    Rectangle {
      anchors.fill: parent
      opacity: surfaceTransition.progress
      gradient: Gradient {
        GradientStop { position: 0; color: "transparent" }
        GradientStop { position: 0.6; color: Qt.alpha(Theme.bgSolid, 0.76) }
        GradientStop { position: 1; color: Theme.surface }
      }
    }

    Item {
      id: launcher

      readonly property int searchHeight: 52
      readonly property int itemWidth: 268
      // Filtering changes the number of previews, not the position of the search field.
      readonly property int capacity: Math.min(shell.allWallpapers.length, 9,
        Math.max(1, Math.floor((panel.width - 48) / itemWidth)))
      readonly property int captionHeight: Math.max(50, (carousel.currentItem?.labelHeight ?? 0) + 16)
      readonly property int previewHeight: Math.round((Math.min(itemWidth, width - 16) - 12) * 9 / 16)

      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 18
      width: Math.min(panel.width - 32, Math.max(704, capacity * itemWidth + 16))
      height: previewHeight + captionHeight + feedback.height + searchHeight
      opacity: surfaceTransition.progress
      transform: Translate {
        y: (1 - surfaceTransition.progress) * 28
      }

      PathView {
        id: carousel

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: feedback.top
        width: Math.min(parent.width - 16, pathItemCount * launcher.itemWidth)
        height: launcher.previewHeight + launcher.captionHeight
        enabled: shell.applyPath.length === 0
        Keys.forwardTo: [search]
        clip: true

        model: filteredModel
        pathItemCount: Math.max(1, Math.min(count, launcher.capacity))
        cacheItemCount: 6
        snapMode: PathView.SnapToItem
        // Use the left center slot when an even number of tiles fits.
        preferredHighlightBegin: pathItemCount % 2 ? 0.5 : 0.5 - 0.5 / pathItemCount
        preferredHighlightEnd: preferredHighlightBegin
        // With two matches, move the outline rather than swapping the images.
        highlightRangeMode: count === 2 && pathItemCount === 2
          ? PathView.NoHighlightRange : PathView.StrictlyEnforceRange

        onCurrentIndexChanged: {
          shell.applyError = "";
          Qt.callLater(shell.schedulePreview);
        }
        WheelHandler {
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          onWheel: event => {
            if (event.angleDelta.y > 0)
              carousel.decrementCurrentIndex();
            else if (event.angleDelta.y < 0)
              carousel.incrementCurrentIndex();
            event.accepted = true;
          }
        }

        path: Path {
          startX: 0
          startY: carousel.height / 2
          PathLine { x: carousel.width; y: carousel.height / 2 }
        }

        delegate: Item {
          id: tile

          required property string path
          required property string relativePath
          required property int index

          readonly property bool selected: PathView.isCurrentItem
          readonly property real labelHeight: caption.implicitHeight
          Accessible.role: Accessible.ListItem
          Accessible.name: relativePath
          Accessible.selected: selected
          width: carousel.width / carousel.pathItemCount
          height: carousel.height
          visible: PathView.onPath

          ClippingRectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: caption.top
            width: parent.width - 12
            height: launcher.previewHeight
            radius: Theme.groupRadius
            color: Theme.surfaceMuted
            border.width: tile.selected ? 2 : 1
            border.color: tile.selected ? Theme.accent : pointer.containsMouse ? Theme.border : Theme.borderSubtle
            contentUnderBorder: true
            transformOrigin: Item.Bottom
            scale: tile.selected ? 1 : 0.88
            Behavior on scale {
              MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
            }

            Image {
              id: image
              anchors.fill: parent
              source: shell.wallpaper.imageUrl(tile.path)
              sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio))
              sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
              asynchronous: true
              fillMode: Image.PreserveAspectCrop
              smooth: !carousel.moving
            }

            ShellSymbol {
              anchors.centerIn: parent
              visible: image.status !== Image.Ready
              symbol: "image"
              tint: Theme.textMuted
              size: 32
            }
          }

          Text {
            id: caption
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            height: launcher.captionHeight
            width: parent.width - 20
            text: tile.relativePath
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            maximumLineCount: tile.selected ? 3 : 2
            elide: Text.ElideRight
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.bodySize
            font.weight: tile.selected ? Font.Medium : Font.Normal
            color: tile.selected ? Theme.textPrimary : Theme.textSecondary
          }

          MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              carousel.currentIndex = index;
              shell.commitCurrent();
            }
          }
        }
      }

      Text {
        id: feedback
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: launcher.searchHeight
        height: visible ? 38 : 0
        width: parent.width - 32
        visible: text.length > 0
        verticalAlignment: Text.AlignVCenter
        text: shell.applyError || (shell.applyPath ? "Applying wallpaper…"
          : shell.ready && !filteredModel.count ? "No wallpapers found" : "")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        color: shell.applyError ? Theme.danger : Theme.textPrimary
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.bodySize
      }

      ShellPanel {
        anchors.verticalCenter: search.verticalCenter
        width: parent.width
        height: search.height
        radius: Theme.groupRadius
        border.color: Theme.border
      }

      ShellSearch {
        id: search
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.right: hints.left
        anchors.rightMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: (launcher.searchHeight - height) / 2
        placeholderText: "Search wallpapers…"
        placeholderTextColor: Theme.textSecondary
        focus: true
        enabled: shell.applyPath.length === 0

        onTextChanged: {
          shell.applyError = "";
          shell.applyFilter();
        }

        Keys.onPressed: event => {
          if (activeFocus)
            return;
          if (event.key === Qt.Key_H) {
            carousel.decrementCurrentIndex();
            event.accepted = true;
          } else if (event.key === Qt.Key_L) {
            carousel.incrementCurrentIndex();
            event.accepted = true;
          } else if (event.text || event.key === Qt.Key_Backspace) {
            forceActiveFocus();
          }
        }
        Keys.onEscapePressed: shell.cancel()
        Keys.onReturnPressed: shell.commitCurrent()
        Keys.onEnterPressed: shell.commitCurrent()
        Keys.onLeftPressed: event => {
          event.accepted = !activeFocus || (cursorPosition === 0 && !selectedText);
          if (event.accepted) {
            carousel.decrementCurrentIndex();
            carousel.forceActiveFocus();
          }
        }
        Keys.onRightPressed: event => {
          event.accepted = !activeFocus || (cursorPosition === text.length && !selectedText);
          if (event.accepted) {
            carousel.incrementCurrentIndex();
            carousel.forceActiveFocus();
          }
        }
        Keys.onDownPressed: carousel.forceActiveFocus()
        Keys.onUpPressed: carousel.forceActiveFocus()
      }

      Row {
        id: hints
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: search.verticalCenter
        spacing: 24
        visible: !shell.applyPath && filteredModel.count > 0
        KeyHint { keys: "← →"; label: "Move"; visible: launcher.width >= 520; opacity: filteredModel.count > 1 ? 1 : 0 }
        KeyHint { keys: "Enter"; label: "Apply"; visible: launcher.width >= 380; primary: true }
      }
    }
  }
}
