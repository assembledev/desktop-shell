pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../common"
import "../config"

Flickable {
  id: root
  required property DisplayModel displays
  required property InputIntent inputIntent

  clip: true
  contentWidth: width
  contentHeight: displayContent.implicitHeight
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ThemedScrollBar {
    parent: root.parent
    visible: root.visible && size < 1
    anchors.top: root.top
    anchors.left: root.right
    anchors.leftMargin: 7
    anchors.bottom: root.bottom
  }

  ColumnLayout {
    id: displayContent
    width: root.width
    spacing: 12

    Rectangle {
      Layout.fillWidth: true
      implicitHeight: 68
      visible: root.displays.displayPendingToken.length > 0
      radius: Theme.controlRadius
      color: Qt.alpha(Theme.warning, 0.12)
      border.color: Qt.alpha(Theme.warning, 0.56)
      border.width: 1

      RowLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        ShellSymbol {
          symbol: "display"
          tint: Theme.warning
          size: 18
          Layout.preferredWidth: 24
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 2
          Text {
            Layout.fillWidth: true
            text: "Testing this layout"
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.bodySize
            font.weight: Font.Medium
          }
          Text {
            Layout.fillWidth: true
            text: "Reverting in " + root.displays.displayConfirmSeconds + " seconds"
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.captionSize
          }
        }

        ShellButton {
          colors: Theme
          label: "Revert"
          enabled: root.displays.displayOperation.length === 0
          onClicked: root.displays.revertDisplayLayout()
        }
        ShellButton {
          colors: Theme
          label: "Keep"
          active: true
          enabled: root.displays.displayOperation.length === 0
          onClicked: root.displays.keepDisplayLayout()
        }
      }
    }

    Text {
      Layout.fillWidth: true
      visible: root.displays.displayError.length > 0
      text: root.displays.displayError
      color: Theme.danger
      font.family: Theme.uiFontFamily
      font.pixelSize: Theme.captionSize
      wrapMode: Text.Wrap
    }

    Item {
      Layout.fillWidth: true
      implicitHeight: displayEditor.implicitHeight

      ColumnLayout {
        id: displayEditor
        width: parent.width
        spacing: 12
        opacity: root.displays.displayEditorLocked ? 0.34 : 1
        enabled: !root.displays.displayEditorLocked

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          PanelTitle { section: true; text: "Arrangement" }

          IconButton {
            glyph: "refresh"
            tooltip: "Refresh displays"
            onClicked: root.displays.refreshDisplays()
          }
        }

        Text {
          Layout.fillWidth: true
          visible: !root.displays.displaysReady
          text: "Detecting displays…"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
        }

        Text {
          Layout.fillWidth: true
          visible: root.displays.displaysReady && root.displays.displays.length === 0
          text: "No connected displays"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
        }

        DisplayArrangement {
          colors: Theme
          draft: root.displays.displayDraft
          Layout.fillWidth: true
          visible: root.displays.displays.length > 0
          outputs: root.displays.displays
          selectedName: root.displays.displaySelected
          onSelected: function (name) {
            root.displays.displaySelected = name;
          }
          onMoved: function (name, x, y) {
            root.displays.moveDisplayDraft(name, x, y);
          }
        }

        ControlSection {
          title: "Layout"
          visible: root.displays.displays.length > 1

          Rectangle {
            Layout.fillWidth: true
            implicitHeight: 36
            radius: Theme.controlRadius
            clip: true
            color: Theme.surfaceMuted
            border.color: Theme.borderSubtle
            border.width: 1

            RowLayout {
              anchors.fill: parent
              spacing: 0

              Repeater {
                model: [
                  {
                    id: "extend",
                    label: "Extend",
                    available: true
                  },
                  {
                    id: "duplicate",
                    label: "Duplicate",
                    available: root.displays.displays.length > 1
                  },
                  {
                    id: "internal",
                    label: "Internal",
                    available: root.displays.displays.some(function (output) {
                      return Boolean(output.internal);
                    })
                  },
                  {
                    id: "external",
                    label: "External",
                    available: root.displays.displays.some(function (output) {
                      return !output.internal;
                    })
                  }
                ]

                delegate: ShellButton {
                  colors: Theme
                  required property var modelData
                  Layout.fillWidth: true
                  Layout.fillHeight: true
                  enabled: Boolean(modelData.available)
                  label: modelData.label
                  active: root.displays.displayCurrentPreset === modelData.id
                  checkable: true
                  checked: active
                  Accessible.role: Accessible.RadioButton
                  onClicked: root.displays.applyDisplayPreset(modelData.id)
                }
              }
            }
          }
        }

        DisplayOutputInspector {
          Layout.fillWidth: true
          visible: root.displays.selectedDisplayOutput() !== null
          output: root.displays.selectedDisplayOutput()
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 8

          ShellButton {
            colors: Theme
            visible: root.displays.displayProfileAvailable
            label: "Reset layout"
            onClicked: root.displays.resetDisplayProfiles()
          }
          Item {
            Layout.fillWidth: true
          }

          ShellButton {
            colors: Theme
            label: "Test changes"
            active: true
            enabled: root.displays.displays.length > 0 && root.displays.displayHasChanges
            onClicked: root.displays.applyDisplayPreset("custom")
          }
        }
      }

      Rectangle {
        anchors.fill: parent
        visible: root.displays.displayEditorLocked
        z: 3
        color: "transparent"

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.ForbiddenCursor
        }
      }
    }
  }

  component DisplayOutputInspector: Item {
    id: displayInspector
    required property var output
    readonly property var modes: output?.availableModes && output.availableModes.length > 0 ? output.availableModes : ["preferred"]
    readonly property string selectedMode: String(root.displays.displayDraftValue(output?.name, "mode", output?.mode || "preferred"))
    readonly property real selectedScale: Number(root.displays.displayDraftValue(output?.name, "scale", output?.scale || 1))

    implicitHeight: displayInspectorContent.implicitHeight

    ColumnLayout {
      id: displayInspectorContent
      width: parent.width
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 52
        spacing: 9

        ShellSymbol {
          symbol: "display"
          tint: Theme.info
          size: 18
          Layout.preferredWidth: 24
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1

          Text {
            Layout.fillWidth: true
            text: root.displays.displayName(displayInspector.output)
            color: Theme.textPrimary
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.bodySize
            font.weight: Font.Medium
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            text: String(displayInspector.output?.name || "")
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.captionSize
          }
        }

        Text {
          visible: root.displays.displays.length > 1 && root.displays.displayPrimary === String(displayInspector.output?.name || "")
          text: "Primary"
          color: Theme.info
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.captionSize
          font.weight: Font.Medium
        }

        IconButton {
          visible: root.displays.displays.length > 1 && root.displays.displayPrimary !== String(displayInspector.output?.name || "")
          glyph: "star"
          tooltip: "Set as primary display"
          onClicked: root.displays.displayPrimary = String(displayInspector.output?.name || "")
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Theme.borderSubtle
        opacity: 0.72
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 52
        spacing: 10

        Text {
          text: "Mode"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.detailSize
          Layout.preferredWidth: 48
        }

        ComboBox {
          id: displayModeBox
          Accessible.name: "Display mode for " + String(displayInspector.output?.name || "")
          Layout.fillWidth: true
          model: displayInspector.modes
          currentIndex: {
            for (let i = 0; i < displayInspector.modes.length; i++) {
              if (String(displayInspector.modes[i]) === displayInspector.selectedMode)
                return i;
            }
            return 0;
          }
          onActivated: function (index) {
            root.displays.setDisplayDraftValue(String(displayInspector.output?.name || ""), "mode", String(displayInspector.modes[index]));
          }
          Keys.onPressed: event => {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === Qt.Key_Home || event.key === Qt.Key_End)
              root.inputIntent.claimKeyboard();
          }

          contentItem: Text {
            leftPadding: 10
            rightPadding: 28
            text: root.displays.displayModeLabel(displayModeBox.displayText)
            color: Theme.textSecondary
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.detailSize
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
          }
          indicator: ShellSymbol {
            symbol: "down"
            size: 16
            tint: Theme.textSecondary
            x: displayModeBox.width - width - 10
            y: (displayModeBox.height - height) / 2
          }
          background: Rectangle {
            implicitHeight: 36
            radius: Theme.controlRadius
            color: displayModeBox.hovered ? Theme.surfaceMutedHover : Theme.surfaceMuted
            border.color: displayModeBox.activeFocus ? Theme.accent : Theme.borderMuted
            border.width: 1
          }
          delegate: ItemDelegate {
            id: modeOption
            required property var modelData
            required property int index
            width: ListView.view.width
            implicitHeight: 36
            horizontalPadding: 10
            // Keep Qt's delegate hover from rewriting keyboard highlightedIndex.
            hoverEnabled: false
            contentItem: Text {
              text: root.displays.displayModeLabel(modelData)
              color: Theme.textSecondary
              font.family: Theme.uiFontFamily
              font.pixelSize: Theme.detailSize
              verticalAlignment: Text.AlignVCenter
            }
            background: PickerHighlight {
              selected: modeOption.index === displayModeBox.highlightedIndex && !root.inputIntent.pointerActive
              hovered: root.inputIntent.pointerActive && displayModeHover.hovered
            }
            HoverHandler {
              id: displayModeHover
              blocking: false
            }
          }
          popup: Popup {
            y: displayModeBox.height + 2
            width: displayModeBox.width
            implicitHeight: Math.min(230, contentItem.implicitHeight + padding * 2)
            padding: 6
            contentItem: ListView {
              clip: true
              implicitHeight: contentHeight
              model: displayModeBox.popup.visible ? displayModeBox.delegateModel : null
              currentIndex: displayModeBox.highlightedIndex
              Keys.onPressed: event => {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === Qt.Key_Home || event.key === Qt.Key_End)
                  root.inputIntent.claimKeyboard();
              }
              ScrollBar.vertical: ThemedScrollBar {}
            }
            background: ShellPanel {
              radius: Theme.groupRadius
              color: Theme.bgSolid
            }
          }
        }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Theme.borderSubtle
        opacity: 0.72
      }

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 48
        spacing: 8

        Text {
          text: "Scale"
          color: Theme.textMuted
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.detailSize
          Layout.preferredWidth: 48
        }

        ShellSlider {
          colors: Theme
          Accessible.name: "Display scale for " + String(displayInspector.output?.name || "")
          Layout.fillWidth: true
          from: 0.5
          to: 3
          stepSize: 0.25
          value: displayInspector.selectedScale
          accent: Theme.info
          onMoved: root.displays.setDisplayDraftValue(String(displayInspector.output?.name || ""), "scale", value)
        }

        Text {
          text: Math.round(displayInspector.selectedScale * 100) + "%"
          color: Theme.textSecondary
          font.family: Theme.uiFontFamily
          font.pixelSize: Theme.detailSize
          horizontalAlignment: Text.AlignRight
          Layout.preferredWidth: 38
        }
      }
    }
  }
}
