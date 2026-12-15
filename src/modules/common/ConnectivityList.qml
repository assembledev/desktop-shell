import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
  Layout.fillWidth: true
  Layout.fillHeight: true
  clip: true
  contentWidth: width
  contentHeight: contentItem.childrenRect.height
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ThemedScrollBar {}

  function reveal(item) {
    if (!item || !item.visible)
      return;
    const top = item.mapToItem(contentItem, 0, 0).y;
    const bottom = top + item.height;
    if (top < contentY)
      contentY = top;
    else if (bottom > contentY + height)
      contentY = Math.max(0, bottom - height);
  }
}
