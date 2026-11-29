import QtQuick
import "../common"

Item {
  id: stack

  required property Repeater toasts
  readonly property alias hovered: pointer.hovered
  property string hoveredGroup: ""

  readonly property var groups: {
    const byKey = Object.create(null);
    for (let i = 0; i < toasts.count; i++) {
      const card = toasts.itemAt(i);
      if (!card)
        continue;
      if (!byKey[card.groupKey])
        byKey[card.groupKey] = [];
      byKey[card.groupKey].push(card);
    }
    return byKey;
  }

  // Keep the output's repeater flat so folding cards preserves their timers,
  // action state and identity. Each group takes the position of its newest card.
  readonly property var layout: {
    const positions = {};
    const heights = Object.create(null);
    const cardSpacing = 6;
    const groupSpacing = 10;
    let y = 0;
    for (const key of Object.keys(groups)) {
      if (y > 0)
        y += groupSpacing;
      const top = y;
      let cardY = top;
      for (const card of groups[key]) {
        positions[card.popupId] = cardY;
        cardY += card.height + cardSpacing;
        if (card.shown)
          y = cardY - cardSpacing;
      }
      heights[key] = y - top;
    }
    return {positions: positions, heights: heights, height: y};
  }

  implicitHeight: layout.height

  function groupAt(y) {
    for (const key of Object.keys(groups)) {
      const top = groups[key][0].y;
      if (y >= top && y < top + layout.heights[key])
        return key;
    }
    return "";
  }

  readonly property string pointedGroup: hovered ? groupAt(pointer.point.position.y) : ""
  // Opening a group changes the geometry used to find it under the pointer.
  onPointedGroupChanged: Qt.callLater(stack.updateHover)

  function updateHover() {
    if (pointedGroup.length > 0) {
      collapse.stop();
      hoveredGroup = pointedGroup;
    } else if (hoveredGroup.length > 0) {
      collapse.restart();
    }
  }

  HoverHandler {
    id: pointer
    blocking: false
  }

  Timer {
    id: collapse
    interval: 100
    onTriggered: stack.hoveredGroup = ""
  }

  function activateOldest() {
    // Rows are newest first. Folded and closing cards are not actionable.
    for (let i = toasts.count - 1; i >= 0; i--) {
      const toast = toasts.itemAt(i);
      if (toast?.shown && !toast.closing) {
        toast.activateDefault();
        return;
      }
    }
  }

  component Card: Item {
    id: card
    required property NotificationPopupStack stack
    required property int popupId
    required property string groupKey
    readonly property var group: stack.groups[groupKey] || []
    readonly property bool front: group[0] === card
    readonly property bool expanded: stack.hoveredGroup === groupKey
    readonly property bool shown: front || expanded
    readonly property int count: group.length
    property bool closing: false
    signal activateDefault()

    width: stack.width
    y: stack.layout.positions[popupId] ?? 0
    z: front ? 1 : 0
    visible: shown

    Behavior on y {
      MotionNumberAnimation { role: MotionNumberAnimation.FocusTravel }
    }
  }
}
