import QtQuick
import QtTest
import "../../src/modules/control_center" as ControlCenter

TestCase {
  id: suite
  name: "NotificationPopupStack"
  width: 400
  height: 600
  visible: true
  when: windowShown

  property var activated: []

  ListModel {
    id: source
  }
  ControlCenter.NotificationPopupModel {
    id: rows
    model: source
    outputName: "one"
  }
  ControlCenter.NotificationPopupStack {
    id: stack
    width: 386
    toasts: repeater
    Repeater {
      id: repeater
      model: rows
      delegate: ControlCenter.NotificationPopupStack.Card {
        stack: suite.popupStack
        property bool hasDefaultAction: true
        onActivateDefault: {
          if (!hasDefaultAction)
            return;
          closing = true;
          suite.activated = suite.activated.concat([popupId]);
        }
        height: 86
      }
    }
  }

  readonly property alias popupStack: stack

  function add(id, group = "app-" + id, output = "one") {
    source.insert(0, {popupId: id, outputName: output, groupKey: group});
  }

  function init() {
    mouseMove(suite, 395, 495);
    source.clear();
    stack.hoveredGroup = "";
    activated = [];
    wait(0);
  }

  function test_activationIsOldestFirstAndSkipsClosingCards() {
    add(1);
    add(2);
    add(3);
    stack.activateOldest();
    stack.activateOldest();
    stack.activateOldest();
    stack.activateOldest();
    compare(activated, [1, 2, 3]);
  }

  function test_activationIgnoresExpiredDismissedAndOtherOutput() {
    add(1);
    add(2);
    add(3);
    repeater.itemAt(2).closing = true; // Expiring or dismissed, still animating.
    add(4, "app-3", "two");
    compare(repeater.itemAt(0).count, 1);
    stack.activateOldest();
    compare(activated, [2]);
    source.clear(); // History entries are not in the popup model.
    stack.activateOldest();
    compare(activated, [2]);
  }

  function test_oldestWithoutDefaultActionDoesNotActivateNewerPopup() {
    add(1);
    add(2);
    repeater.itemAt(1).hasDefaultAction = false;
    stack.activateOldest();
    compare(activated, []);
  }

  function test_arrivalAnimatesExistingCardDown() {
    add(1);
    tryCompare(stack, "height", 86);
    const first = repeater.itemAt(0);
    compare(first.y, 0);
    add(2);
    wait(48);
    compare(repeater.itemAt(1), first);
    verify(first.y > 0 && first.y < 96, "arrival must move the existing card through intermediate positions: " + first.y);
    compare(first.width, 386);
    compare(first.height, 86);
    compare(first.scale, 1);
    compare(first.opacity, 1);
    tryCompare(first, "y", 96);
    tryCompare(stack, "height", 182);
  }

  function test_removalAnimatesSurvivorUp() {
    add(1);
    add(2);
    const survivor = repeater.itemAt(1);
    tryCompare(survivor, "y", 96);
    source.remove(0);
    wait(48);
    compare(repeater.itemAt(0), survivor);
    verify(survivor.y > 0 && survivor.y < 96, "removal must move the survivor through intermediate positions: " + survivor.y);
    compare(survivor.width, 386);
    compare(survivor.height, 86);
    compare(survivor.scale, 1);
    compare(survivor.opacity, 1);
    tryCompare(survivor, "y", 0);
  }

  function test_bottomRemovalDoesNotMoveOrResizeSurvivor() {
    add(1);
    add(2);
    const survivor = repeater.itemAt(0);
    tryCompare(stack, "height", 182);
    source.remove(1);
    for (let i = 0; i < 18; i++) {
      wait(16);
      compare(repeater.itemAt(0), survivor);
      compare(survivor.y, 0);
      compare(survivor.width, 386);
      compare(survivor.height, 86);
      compare(survivor.scale, 1);
      compare(survivor.opacity, 1);
    }
  }

  function test_rapidChangesContinueFromCurrentPosition() {
    add(1);
    waitForRendering(stack);
    const survivor = repeater.itemAt(0);
    add(2);
    wait(48);
    const before = survivor.y;
    verify(before > 0 && before < 96);
    add(3);
    compare(repeater.itemAt(2), survivor);
    fuzzyCompare(survivor.y, before, 1);
    wait(48);
    verify(survivor.y > before && survivor.y < 192);
    source.remove(0);
    tryCompare(survivor, "y", 96);
  }

  function test_hoverExpandsOnlyItsGroupAndKeepsCards() {
    add(1, "chat");
    add(2, "mail");
    add(3, "chat");
    const newest = repeater.itemAt(0);
    const other = repeater.itemAt(1);
    const folded = repeater.itemAt(2);
    tryCompare(stack, "height", 182);
    compare(newest.count, 2);
    verify(!folded.visible);

    mouseMove(stack, 32, 35);
    tryCompare(stack, "hoveredGroup", "chat");
    verify(newest.expanded && folded.expanded);
    verify(!other.expanded);
    tryCompare(folded, "y", 92);
    tryCompare(other, "y", 188);
    mouseMove(stack, 32, 89);
    wait(120);
    verify(folded.visible, "crossing a gap within the group must keep it open");
    mouseMove(stack, 32, 120);
    compare(stack.hoveredGroup, "chat");

    mouseMove(suite, 395, 495);
    tryCompare(stack, "hoveredGroup", "");
    verify(!folded.expanded && !folded.visible);
    compare(repeater.itemAt(2), folded);
    tryCompare(other, "y", 96);
  }

  function test_replacementPromotesFoldedCard() {
    add(1, "downloads");
    add(2, "downloads");
    const previous = repeater.itemAt(0);
    verify(!repeater.itemAt(1).shown);
    source.remove(1);
    add(1, "downloads");
    compare(repeater.itemAt(0).popupId, 1);
    verify(repeater.itemAt(0).shown);
    compare(repeater.itemAt(1), previous);
    verify(!previous.shown);
  }

  function test_activationUsesVisibleCards() {
    add(1, "chat");
    add(2, "mail");
    add(3, "chat");
    stack.activateOldest();
    compare(activated, [2]);

    mouseMove(stack, 32, 35);
    tryCompare(stack, "hoveredGroup", "chat");
    stack.activateOldest();
    compare(activated, [2, 1]);
  }
}
