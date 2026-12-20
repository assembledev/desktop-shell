import QtQuick
import QtTest
import "../../src/modules/control_center" as ControlCenter

TestCase {
  id: suite
  name: "OsdModel"
  width: 300
  height: 100
  visible: true
  when: windowShown

  property var entries: []
  property string outputName: "one"
  ControlCenter.OsdModel {
    id: rows
    entries: suite.entries
    outputName: suite.outputName
  }

  Repeater {
    id: repeater
    model: rows
    delegate: Item {
      required property var modelData
      readonly property string kind: modelData.kind
      readonly property real level: modelData.osdLevel
    }
  }

  function entry(kind, level, output = "one") {
    return {
      kind: kind,
      osdLevel: level,
      displayText: Math.round(level * 100) + "%",
      outputName: output
    };
  }

  function init() {
    entries = [];
    outputName = "one";
  }

  function test_stepsKeepDelegateAndLevel_data() {
    return [
      {
        tag: "volume",
        kind: "volume"
      },
      {
        tag: "brightness",
        kind: "brightness"
      }
    ];
  }

  function test_stepsKeepDelegateAndLevel(data) {
    entries = [entry(data.kind, .6)];
    compare(repeater.count, 1);
    const row = repeater.itemAt(0);
    compare(row.level, .6);
    for (const level of [.65, .7, .75, .9, .4]) {
      entries = [entry(data.kind, level)];
      compare(repeater.itemAt(0), row, "each step must retain the animated row");
      compare(row.level, level);
    }
  }

  function test_otherRowsAndOutputsDoNotResetExistingRow() {
    entries = [entry("volume", .6)];
    const volume = repeater.itemAt(0);
    entries = [entry("volume", .6), entry("brightness", .7), entry("other", .2, "two")];
    compare(repeater.count, 2);
    compare(repeater.itemAt(0), volume);
    const brightness = repeater.itemAt(1);
    entries = [entry("volume", .6), entry("brightness", .7), entry("other", .4, "two")];
    compare(repeater.itemAt(0), volume);
    compare(repeater.itemAt(1), brightness);
    // Expiring the preceding row must preserve the surviving row.
    entries = [entry("brightness", .7), entry("other", .4, "two")];
    compare(repeater.count, 1);
    compare(repeater.itemAt(0), brightness);
    entries = [];
    compare(repeater.count, 0);
  }

  function test_outputMigrationAndScreenChange() {
    entries = [entry("volume", .6), entry("brightness", .7)];
    const brightness = repeater.itemAt(1);
    entries = [entry("volume", .65, "two"), entry("brightness", .7)];
    compare(repeater.count, 1);
    compare(repeater.itemAt(0), brightness);
    outputName = "two";
    compare(repeater.count, 1);
    compare(repeater.itemAt(0).kind, "volume");
    compare(repeater.itemAt(0).level, .65);
    outputName = "removed";
    compare(repeater.count, 0);
  }

  function test_reorderPreservesDelegates() {
    entries = [entry("volume", .6), entry("brightness", .7)];
    const volume = repeater.itemAt(0);
    const brightness = repeater.itemAt(1);
    entries = [entry("brightness", .75), entry("volume", .65)];
    compare(repeater.itemAt(0), brightness);
    compare(repeater.itemAt(1), volume);
  }
}
