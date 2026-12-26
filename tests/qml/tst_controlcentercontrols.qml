import QtQuick
import QtTest
import "../../src/modules/common" as Common
import "../../src/modules/control_center" as ControlCenter
import "../../src/modules/control_center/NotificationHistory.js" as History

TestCase {
  id: suite
  name: "ControlCenterControls"
  width: 500
  height: 650
  visible: true
  when: windowShown
  readonly property var colors: ({
      bgSolid: "#1a1b26",
      surfaceToast: "#d8191c2b",
      bgRaised: "#23283b",
      bgMuted: "#1c2030",
      bgHover: "#303650",
      border: "#424a68",
      borderMuted: "#343b55",
      borderSubtle: "#70424a68",
      surfaceRaised: "#b823283b",
      surfaceHover: "#bd303650",
      textPrimary: "#eef0f8",
      textSecondary: "#c7ccdc",
      textMuted: "#929cb2",
      textDisabled: "#69748b",
      textOnAccent: "#1a1b26",
      accent: "#a78bfa",
      accentHover: "#c4b5fd",
      info: "#67d4e8",
      special: "#d08cf3",
      caution: "#f3a66e",
      danger: "#f283a2",
      uiFontFamily: "sans-serif",
      groupRadius: 14,
      controlRadius: 6
    })
  property bool radioState: false
  property int clicks: 0
  Component {
    id: actionComponent
    Common.ShellButton {
      colors: suite.colors
      label: "Keep layout"
      active: true
      onClicked: suite.clicks++
    }
  }
  Component {
    id: iconComponent
    Common.ShellButton {
      colors: suite.colors
      glyph: "close"
      tooltip: "Close panel"
      width: 32
      height: 32
    }
  }
  Component {
    id: headerComponent
    Common.ShellTaskButton {
      colors: suite.colors
      title: "Display"
      navigation: true
      width: 396
      height: 34
    }
  }
  Component {
    id: switchComponent
    Common.ShellSwitch {
      colors: suite.colors
      checked: suite.radioState
      Accessible.name: "Wi-Fi radio"
      onClicked: suite.radioState = !suite.radioState
    }
  }
  Component {
    id: sliderComponent
    Common.ShellSlider {
      colors: suite.colors
      width: 240
      from: 0
      to: 1
      stepSize: .05
      value: .5
      Accessible.name: "Output level"
    }
  }
  Component {
    id: connectivityHeaderComponent
    ControlCenter.ConnectivityRow {
      colors: suite.colors
      width: 340
      height: 66
      title: "Wi-Fi"
      status: "Connected network"
      glyph: "wifi"
      active: suite.radioState
      toggleEnabled: true
      onDetailRequested: suite.clicks++
      onToggleRequested: suite.radioState = !suite.radioState
    }
  }
  Component {
    id: pendingSwitchComponent
    Common.ShellSwitch {
      colors: suite.colors
      checked: suite.radioState
      onClicked: suite.clicks++
    }
  }
  Component {
    id: arrangementComponent
    ControlCenter.DisplayArrangement {
      colors: suite.colors
      width: 396
      height: 188
      draft: ({})
      outputs: [
        {
          name: "Display one",
          mode: "1920x1080@60",
          scale: 1,
          position: "0x0",
          enabled: true
        },
        {
          name: "Display two",
          mode: "1920x1080@60",
          scale: 1,
          position: "1920x0",
          enabled: true
        }
      ]
      selectedName: "Display one"
      onSelected: name => selectedName = name
    }
  }
  Component {
    id: quickComponent
    ControlCenter.QuickControls {
      controller: mock
      audio: mock
      wifi: mock
      inbox: mock
      backlight: mock
      display: mock
      bluetooth: mock
      colors: suite.colors
      width: 396
      height: implicitHeight
    }
  }
  QtObject {
    id: mock
    property string page: "main"
    property bool enabled: true
    property bool toggleAvailable: true
    property bool bluetoothEnabled: true
    property bool bluetoothAvailable: true
    property bool bluetoothBusy: false
    property bool focusMode: false
    property bool dnd: false
    property bool brightnessSupported: true
    property bool brightnessWritable: true
    property bool displaysReady: true
    property real brightness: .75
    property bool brightnessBusy: false
    property string brightnessError: ""
    property bool deferBrightness: false
    property int pendingBrightnessPercent: 0
    property var sink: ({
        audio: {
          volume: .64,
          muted: false
        }
      })
    property var source: ({
        audio: {
          volume: .72,
          muted: false
        }
      })
    function summaryText() {
      return "Connected network";
    }
    function bluetoothSummaryText() {
      return "2 connected";
    }
    function toggle() {
      enabled = !enabled;
    }
    function toggleBluetooth() {
      bluetoothEnabled = !bluetoothEnabled;
    }
    function toggleDnd() {
      dnd = !dnd;
    }
    function setFocusMode(value) {
      focusMode = value;
    }
    function setBrightness(value) {
      pendingBrightnessPercent = Math.round(value * 100);
      if (deferBrightness)
        brightnessBusy = true;
      else
        brightness = value;
    }
    function setNodeVolume(node, value) {
      node.audio.volume = value;
    }
    function toggleNodeMute(node) {
      node.audio.muted = !node.audio.muted;
    }
  }
  function find(item, predicate) {
    if (predicate(item))
      return item;
    for (const child of item.children || []) {
      const found = find(child, predicate);
      if (found)
        return found;
    }
    return null;
  }
  function init() {
    radioState = false;
    clicks = 0;
    mock.page = "main";
    mock.dnd = false;
    mock.focusMode = false;
    mock.brightnessSupported = true;
    mock.brightness = .75;
    mock.brightnessBusy = false;
    mock.brightnessError = "";
    mock.deferBrightness = false;
    mock.pendingBrightnessPercent = 0;
  }
  Component {
    id: systemFooterComponent
    ControlCenter.SystemFooter {
      colors: suite.colors
      width: 340
    }
  }
  function test_systemFooter() {
    const time = new Date(2026, 2, 14, 19, 56);
    const activeSince = time.getTime() / 1000;
    const footer = createTemporaryObject(systemFooterComponent, suite, {
      info: { activeSince, nextBootDiffers: false }
    });
    const label = find(footer, item => item.text === "Active since " + Qt.formatDateTime(time, "MMM dd HH:mm"));
    verify(label);
    const hint = find(footer, item => item.text === "Next boot differs");
    verify(hint);
    verify(!hint.visible);
    footer.info = { activeSince, nextBootDiffers: true };
    tryCompare(hint, "visible", true);
    waitForRendering(footer);
    verify(!label.truncated);
    verify(label.x + label.width <= hint.x);
    footer.info = { activeSince, nextBootDiffers: null };
    verify(!hint.visible);
  }
  function test_tooltipFollowsShellTheme() {
    const button = createTemporaryObject(iconComponent, suite);
    const tip = Array.from(button.data).find(item => item.text === button.tooltip && item instanceof Common.ThemedToolTip);
    verify(tip, "shared button tooltip exists");
    compare(tip.background.color, colors.surfaceToast);
    compare(tip.background.border.color, colors.borderMuted);
    compare(tip.contentItem.color, colors.textPrimary);
    compare(tip.font.family, colors.uiFontFamily);
    mouseMove(button, button.width / 2, button.height / 2);
    tryCompare(tip, "visible", true, 1500);
    verify(tip.width > 0 && tip.height > 0);
    tip.colors = Object.assign({}, colors, {
      surfaceToast: "#4020283a",
      borderMuted: "#586080",
      textPrimary: "#ccddee"
    });
    compare(tip.background.color, "#4020283a");
    compare(tip.background.border.color, "#586080");
    compare(tip.contentItem.color, "#ccddee");
  }
  function test_nativeAction() {
    const b = createTemporaryObject(actionComponent, suite);
    verify(b);
    b.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Space);
    compare(clicks, 1);
    compare(b.Accessible.name, "Keep layout");
    verify(b.Accessible.role !== Accessible.NoRole);
    verify(b.visualFocus);
    b.enabled = false;
    tryCompare(b.background, "color", colors.bgMuted, 250);
    keyClick(Qt.Key_Space);
    compare(clicks, 1);
  }
  function test_connectivityHeaderNavigatesWithoutTogglingRadio() {
    const header = createTemporaryObject(connectivityHeaderComponent, suite);
    verify(header);
    mouseClick(header, 28, header.height / 2);
    compare(clicks, 1);
    compare(radioState, false);
    header.details.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Space);
    compare(clicks, 2);
    compare(radioState, false);
    const radio = find(header, x => x.Accessible?.name === "Wi-Fi radio");
    verify(radio);
    mouseClick(radio, radio.width / 2, radio.height / 2);
    verify(radioState);
    radio.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Return);
    verify(!radioState);
    compare(clicks, 2);
    header.toggleEnabled = false;
    mouseClick(header, 28, header.height / 2);
    compare(clicks, 3);
  }
  function test_iconAndHeaderCenters() {
    const icon = createTemporaryObject(iconComponent, suite);
    const glyph = find(icon, x => x.symbol === "close");
    verify(glyph);
    waitForRendering(icon);
    const center = glyph.mapToItem(icon, glyph.width / 2, glyph.height / 2);
    fuzzyCompare(center.x, icon.width / 2, .5);
    fuzzyCompare(center.y, icon.height / 2, .5);
    const header = createTemporaryObject(headerComponent, suite);
    waitForRendering(header);
    const title = find(header, x => x.text === "Display");
    const arrow = find(header, x => x.symbol === "right");
    verify(title && arrow);
    const titleCenter = title.mapToItem(header, title.width / 2, title.height / 2);
    const arrowCenter = arrow.mapToItem(header, arrow.width / 2, arrow.height / 2);
    fuzzyCompare(titleCenter.y, header.height / 2, .5);
    fuzzyCompare(arrowCenter.y, header.height / 2, .5);
  }
  function test_switchAuthoritativeState() {
    const b = createTemporaryObject(switchComponent, suite);
    verify(b);
    b.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Space);
    compare(radioState, true);
    compare(b.checked, true);
    radioState = false;
    compare(b.checked, false);
    compare(b.Accessible.name, "Wi-Fi radio");
    verify(b.Accessible.role !== Accessible.NoRole);
  }
  function test_switchWaitsForBackend_data() {
    return [
      { tag: "mouse-disable", initial: true, keyboard: false },
      { tag: "mouse-enable", initial: false, keyboard: false },
      { tag: "keyboard-disable", initial: true, keyboard: true },
      { tag: "keyboard-enable", initial: false, keyboard: true }
    ];
  }
  function test_switchWaitsForBackend(row) {
    radioState = row.initial;
    const b = createTemporaryObject(pendingSwitchComponent, suite);
    verify(b);
    const before = clicks;
    if (row.keyboard) {
      b.forceActiveFocus(Qt.TabFocusReason);
      keyClick(Qt.Key_Space);
    } else {
      mouseClick(b, b.width / 2, b.height / 2);
    }
    compare(clicks, before + 1);
    compare(radioState, row.initial);
    compare(b.checked, row.initial);
    wait(20);
    compare(b.checked, row.initial);
    radioState = !row.initial;
    compare(b.checked, !row.initial);
  }
  function test_keyboardSlider() {
    const b = createTemporaryObject(sliderComponent, suite);
    verify(b);
    b.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Right);
    verify(b.value > .5);
    compare(b.Accessible.name, "Output level");
  }
  function test_brightnessWaitsForObservedState_data() {
    return [
      { tag: "failed-unchanged", observed: .75, failed: true },
      { tag: "hardware-clamped", observed: .8, failed: false }
    ];
  }
  function test_brightnessWaitsForObservedState(row) {
    mock.deferBrightness = true;
    const quick = createTemporaryObject(quickComponent, suite);
    verify(quick);
    const slider = find(quick, x => x.Accessible?.name === "Brightness level");
    verify(slider);
    slider.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Right);
    verify(mock.brightnessBusy);
    compare(mock.brightness, .75, "a request must not become an observed level");
    verify(slider.value > .75, "the thumb may track a pending request");
    verify(find(quick, x => x.text === "75%"), "the numeric level remains observed");
    mock.brightness = row.observed;
    mock.brightnessError = row.failed ? "Could not change brightness" : "";
    mock.brightnessBusy = false;
    tryCompare(slider, "value", row.observed);
    if (row.failed)
      verify(find(quick, x => x.text === mock.brightnessError && x.visible), "failed changes have inline feedback");
  }
  function test_brightnessKeyboardRepeatsAccumulateWhilePending() {
    mock.deferBrightness = true;
    mock.brightness = .4;
    const quick = createTemporaryObject(quickComponent, suite);
    verify(quick);
    const slider = find(quick, x => x.Accessible?.name === "Brightness level");
    verify(slider);
    slider.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Right);
    keyClick(Qt.Key_Right);
    keyClick(Qt.Key_Right);
    compare(mock.brightness, .4);
    verify(mock.brightnessBusy);
    compare(mock.pendingBrightnessPercent, 70);
    fuzzyCompare(slider.value, .7, .001);
    mock.brightness = .7;
    mock.brightnessBusy = false;
    tryCompare(slider, "value", .7);
  }
  function test_quickGeometry_data() {
    return [
      {
        tag: "ordinary",
        compact: false
      },
      {
        tag: "short",
        compact: true
      }
    ];
  }
  function test_quickGeometry(row) {
    const quick = createTemporaryObject(quickComponent, suite, {
      compact: row.compact
    });
    verify(quick);
    waitForRendering(quick);
    verify(quick.height > 100);
    verify(quick.height < (row.compact ? 280 : 370), "Quick controls grew beyond their bounded region: " + quick.height);
    const wifi = find(quick, x => x.title === "Wi-Fi" && x.visible && x.navigation === true);
    verify(wifi);
    verify(wifi.width > 300 && wifi.width < quick.width, "Details and switch must have separate targets");
    quick.focusDetails("");
    verify(wifi.activeFocus);
    keyClick(Qt.Key_Tab);
    verify(find(quick, x => x.Accessible?.name === "Wi-Fi radio").activeFocus);
    quick.focusDetails("wifi");
    keyClick(Qt.Key_Space);
    compare(mock.page, "wifi");
    quick.focusDetails("bluetooth");
    const bluetooth = find(quick, x => x.title === "Bluetooth" && x.navigation === true);
    verify(bluetooth.activeFocus);
    keyClick(Qt.Key_Return);
    compare(mock.page, "bluetooth");
    quick.focusDetails("audio");
    keyClick(Qt.Key_Return);
    compare(mock.page, "audio");
    verify(find(quick, x => x.Accessible?.name === "Mute Input" && x.visible));
    const dnd = find(quick, x => x.Accessible?.name === "Do Not Disturb");
    verify(dnd);
    dnd.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Space);
    compare(mock.dnd, true);
    const focus = find(quick, x => x.Accessible?.name === "Focus");
    verify(focus);
    mouseClick(focus, 14, focus.height / 2);
    compare(mock.focusMode, true);
  }
  function test_displayNavigationWithoutBacklight() {
    mock.brightnessSupported = false;
    const quick = createTemporaryObject(quickComponent, suite);
    verify(quick);
    quick.focusDetails("display");
    keyClick(Qt.Key_Return);
    compare(mock.page, "display");
  }
  function test_displayKeyboardSelection() {
    const arrangement = createTemporaryObject(arrangementComponent, suite);
    verify(arrangement);
    waitForRendering(arrangement);
    const second = find(arrangement, x => x.output?.name === "Display two");
    verify(second);
    verify(second.activeFocusOnTab);
    compare(second.Accessible.checked, false);
    second.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Space);
    compare(arrangement.selectedName, "Display two");
    compare(second.Accessible.checked, true);
    compare(second.Accessible.name, "Display 2: Display two");
    const first = find(arrangement, x => x.output?.name === "Display one");
    first.forceActiveFocus(Qt.TabFocusReason);
    keyClick(Qt.Key_Return);
    compare(arrangement.selectedName, "Display one");
    compare(second.Accessible.checked, false);
  }
  function test_historyRetainsEveryExpandedItem() {
    const one = Array.from({
      length: 1000
    }, (_, i) => ({
          id: i
        }));
    const groups = [
      {
        key: "priority:chat",
        items: one
      },
      {
        key: "recent:mail",
        items: [
          {
            id: 1001
          },
          {
            id: 1002
          }
        ]
      }
    ];
    const collapsed = History.entries(groups, {});
    compare(collapsed.length, 2);
    compare(collapsed[0].item.id, 0);
    verify(collapsed[0].first && collapsed[0].last);
    compare(collapsed[1].group.key, "recent:mail");
    const expanded = History.entries(groups, {
      "priority:chat": true,
      "recent:mail": true
    });
    compare(expanded.length, 1002);
    compare(expanded[999].item.id, 999);
    compare(expanded[1001].item.id, 1002);
    verify(expanded[1000].first);
    verify(!expanded[1000].last);
    verify(!expanded[1001].first);
    verify(expanded[1001].last);
    compare(one.length, 1000);
  }
}
