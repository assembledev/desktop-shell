pragma ComponentBehavior: Bound
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1

import QtQuick
import QtQuick.Controls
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
      carousel.forceActiveFocus();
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

    Item {
      id: launcher

      readonly property int padding: 16
      readonly property int searchHeight: 44
      readonly property int wallpaperWidth: 280
      readonly property int itemWidth: Math.round(wallpaperWidth * 0.84 + padding)
      readonly property int maxWallpapers: 9
      readonly property int visibleItems: {
        var fit = Math.max(1, Math.floor((panel.width - 84) / itemWidth));
        var visible = Math.min(fit, maxWallpapers, filteredModel.count);
        if (visible === 2)
          return 1;
        if (visible > 1 && visible % 2 === 0)
          return visible - 1;
        return visible;
      }
      readonly property int contentWidth: Math.max(520, Math.min(panel.width - 56, Math.max(1, visibleItems) * itemWidth))

      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 18
      width: contentWidth
      // Reserve feedback space so applying never moves the carousel or layer surface.
      height: 250 + applyFeedback.implicitHeight + 8
      opacity: surfaceTransition.progress
      transform: Translate {
        y: (1 - surfaceTransition.progress) * 28
      }

      Keys.onPressed: event => {
        if (shell.applyPath.length > 0) {
          event.accepted = true;
          return;
        }
        if (event.key === Qt.Key_Escape) {
          shell.cancel();
          event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          shell.commitCurrent();
          event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
          carousel.decrementCurrentIndex();
          event.accepted = true;
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
          carousel.incrementCurrentIndex();
          event.accepted = true;
        } else if (event.key === Qt.Key_Backspace && search.activeFocus && search.text.length === 0) {
          carousel.forceActiveFocus();
          event.accepted = true;
        } else if (event.text.length > 0 && !event.text.match(/[\r\n\t]/)) {
          search.forceActiveFocus();
          search.insert(search.cursorPosition, event.text);
          event.accepted = true;
        }
      }

      PathView {
        id: carousel

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: applyFeedback.y
        enabled: shell.applyPath.length === 0
        focus: true
        clip: true

        model: filteredModel
        pathItemCount: launcher.visibleItems
        cacheItemCount: 6
        snapMode: PathView.SnapToItem
        preferredHighlightBegin: 0.5
        preferredHighlightEnd: 0.5
        highlightRangeMode: PathView.StrictlyEnforceRange

        onCurrentIndexChanged: Qt.callLater(shell.schedulePreview)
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
          startX: carousel.width * 0.08
          startY: carousel.height / 2 + 18

          PathAttribute { name: "tileScale"; value: 0.72 }
          PathAttribute { name: "tileZ"; value: 0 }
          PathAttribute { name: "shadeOpacity"; value: 0.28 }
          PathPercent { value: 0 }

          PathLine {
            x: carousel.width * 0.27
            y: carousel.height / 2 + 8
          }

          PathAttribute { name: "tileScale"; value: 0.84 }
          PathAttribute { name: "tileZ"; value: 2 }
          PathAttribute { name: "shadeOpacity"; value: 0.14 }
          PathPercent { value: 0.25 }

          PathLine {
            x: carousel.width / 2
            y: carousel.height / 2 - 4
          }

          PathAttribute { name: "tileScale"; value: 1.0 }
          PathAttribute { name: "tileZ"; value: 6 }
          PathAttribute { name: "shadeOpacity"; value: 0.0 }
          PathPercent { value: 0.5 }

          PathLine {
            x: carousel.width * 0.73
            y: carousel.height / 2 + 8
          }

          PathAttribute { name: "tileScale"; value: 0.84 }
          PathAttribute { name: "tileZ"; value: 2 }
          PathAttribute { name: "shadeOpacity"; value: 0.14 }
          PathPercent { value: 0.75 }

          PathLine {
            x: carousel.width * 0.92
            y: carousel.height / 2 + 18
          }

          PathAttribute { name: "tileScale"; value: 0.72 }
          PathAttribute { name: "tileZ"; value: 0 }
          PathAttribute { name: "shadeOpacity"; value: 0.28 }
          PathPercent { value: 1 }
        }

        delegate: Item {
          id: tile

          required property string path
          required property string name
          required property string relativePath
          required property int index

          width: launcher.itemWidth
          height: carousel.height
          z: PathView.tileZ ?? 0
          scale: PathView.onPath ? (PathView.tileScale ?? 0.72) : 0
          opacity: PathView.onPath ? 1 : 0

          Behavior on scale {
            MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
          }

          Behavior on opacity {
            MotionNumberAnimation { role: MotionNumberAnimation.Content }
          }

          ClippingRectangle {
            id: imageFrame

            anchors.horizontalCenter: parent.horizontalCenter
            y: 14
            width: launcher.wallpaperWidth
            height: Math.round(width / 16 * 9)
            radius: 10
            color: Theme.surfaceMuted
            border.width: tile.PathView.isCurrentItem ? 1 : 0
            border.color: Theme.borderSubtle
            contentUnderBorder: true

            Image {
              id: image
              anchors.fill: parent
              opacity: 1
              source: shell.wallpaper.imageUrl(tile.path)
              sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio))
              sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
              asynchronous: true
              fillMode: Image.PreserveAspectCrop
              smooth: !carousel.moving
            }

            Rectangle {
              anchors.fill: parent
              color: image.status === Image.Ready ? "transparent" : Theme.surfaceMuted
              radius: imageFrame.radius
            }

            Rectangle {
              anchors.fill: parent
              radius: imageFrame.radius
              color: Theme.bgSolid
              opacity: image.status === Image.Ready ? (tile.PathView.shadeOpacity ?? 0) : 0

              Behavior on opacity {
                MotionNumberAnimation { role: MotionNumberAnimation.Content }
              }
            }

            Text {
              anchors.centerIn: parent
              visible: image.status !== Image.Ready
              text: "󰋩"
              color: Theme.textMuted
              font.family: Theme.fontFamily
              font.pixelSize: 34
              font.bold: true
            }

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: 38
              opacity: tile.PathView.isCurrentItem ? 0.82 : 0.38
              gradient: Gradient {
                GradientStop {
                  position: 0
                  color: "transparent"
                }
                GradientStop {
                  position: 1
                  color: Theme.surface
                }
              }
            }
          }

          Rectangle {
            anchors.horizontalCenter: imageFrame.horizontalCenter
            anchors.top: imageFrame.bottom
            anchors.topMargin: 6
            width: tile.PathView.isCurrentItem ? Math.min(imageFrame.width - 24, 118) : 0
            height: 2
            radius: 1
            color: Theme.info
            opacity: tile.PathView.isCurrentItem ? 1 : 0

            Behavior on width {
              MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
            }
          }

          Caption {
            anchors.top: imageFrame.bottom
            anchors.topMargin: 10
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, tile.PathView.isCurrentItem ? parent.width - 16 : imageFrame.width - 18)
            text: tile.relativePath
            color: tile.PathView.isCurrentItem ? Theme.textPrimary : Theme.textSecondary
            font.weight: tile.PathView.isCurrentItem ? Font.Medium : Font.Normal
            elide: Text.ElideMiddle
          }

          MouseArea {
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

      Caption {
        id: applyFeedback
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, parent.width)
        anchors.bottom: searchWrapper.top
        anchors.bottomMargin: 8
        visible: shell.applyPath.length > 0 || shell.applyError.length > 0
        text: shell.applyError.length > 0 ? shell.applyError : "Applying wallpaper…"
        color: shell.applyError.length > 0 ? Theme.danger : Theme.textSecondary
        elide: Text.ElideRight
      }

      Rectangle {
        id: searchWrapper

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: launcher.searchHeight
        radius: 10
        color: Theme.surfaceToast
        border.width: 1
        border.color: Theme.borderSubtle

        Text {
          font.family: Theme.uiFontFamily
          id: prefix

          anchors.left: parent.left
          anchors.leftMargin: launcher.padding
          anchors.verticalCenter: parent.verticalCenter
          text: "wallpaper"
          color: Theme.info
          font.pointSize: 11
          font.weight: Font.Medium
        }

        TextInput {
          font.family: Theme.uiFontFamily
          id: search

          anchors.left: prefix.right
          anchors.leftMargin: 10
          anchors.right: parent.right
          anchors.rightMargin: launcher.padding
          anchors.verticalCenter: parent.verticalCenter
          color: Theme.textPrimary
          selectionColor: Theme.selectedBg
          selectedTextColor: Theme.textPrimary
          font.pointSize: 11
          clip: true
          focus: false
          enabled: shell.applyPath.length === 0

          onTextChanged: shell.applyFilter()

          Keys.onEscapePressed: shell.cancel()
          Keys.onReturnPressed: shell.commitCurrent()
          Keys.onEnterPressed: shell.commitCurrent()
          Keys.onLeftPressed: {
            if (cursorPosition === 0) {
              carousel.decrementCurrentIndex();
              carousel.forceActiveFocus();
            }
          }
          Keys.onRightPressed: {
            if (cursorPosition === text.length) {
              carousel.incrementCurrentIndex();
              carousel.forceActiveFocus();
            }
          }
          Keys.onDownPressed: carousel.forceActiveFocus()
          Keys.onUpPressed: carousel.forceActiveFocus()
        }
      }

      Caption {
        anchors.centerIn: carousel
        width: Math.min(implicitWidth, launcher.width)
        text: "No wallpapers found"
        font.pixelSize: 20
        font.weight: Font.Medium
        opacity: shell.ready && filteredModel.count === 0 ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
          MotionNumberAnimation { role: MotionNumberAnimation.Content }
        }
      }
    }
  }

  component Caption: Label {
    color: Theme.textPrimary
    font.family: Theme.uiFontFamily
    font.pixelSize: 13
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    leftPadding: 10
    rightPadding: 10
    topPadding: 4
    bottomPadding: 4
    elide: Text.ElideRight
    background: Rectangle {
      radius: Theme.controlRadius
      color: Theme.surfaceToast
      border.color: Theme.borderSubtle
      border.width: 1
    }
  }
}
