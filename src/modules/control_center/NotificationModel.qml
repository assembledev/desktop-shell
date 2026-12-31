import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import "../config"

Scope {
  id: root

  readonly property string notificationSound: Quickshell.env("DESKTOP_SHELL_NOTIFICATION_SOUND")
  required property bool active
  required property string outputName
  required property string preferencesDir
  readonly property alias popups: notificationPopupModel
  property var activeTasks: ({})

  function popupBlocked(output, notification) {
    return Boolean(activeTasks[output]) && !notificationIsCritical(notification);
  }

  onActiveTasksChanged: retireBlockedPopups()
  onDndChanged: if (dnd) retireBlockedPopups()

  // Hiding a popup must not dismiss its history entry or replay it later.
  function retireBlockedPopups() {
    for (let i = notificationPopupModel.count - 1; i >= 0; i--) {
      const popup = popupData(notificationPopupModel.get(i).popupId);
      if (!notificationPolicy(popup.notification, popup.outputName).popup)
        hidePopup(popup.id);
    }
  }

  onActiveChanged: if (active) notificationTimelineNow = Date.now()
  function pruneOutputs(names) {
    for (let i = notificationPopupModel.count - 1; i >= 0; i--) {
      const id = notificationPopupModel.get(i).popupId;
      if (names.indexOf(popupData(id).outputName) < 0)
        hidePopup(id);
    }
  }

  property bool dnd: false
  property bool dndReady: false
  // The D-Bus server allocates unsigned IDs. Local records share the same
  // history, popup and dismissal paths without colliding with those IDs.
  property int nextLocalId: -1
  property var notifications: []
  readonly property var historyGroups: active ? notificationGroups() : []
  property var clearedNotifications: []
  property var expandedNotificationGroups: ({})
  property var notificationReplyDrafts: ({})
  property double notificationTimelineNow: Date.now()
  property var notificationPopupById: ({})
  readonly property int popupTimeout: 6500
  readonly property int clearUndoTimeout: 6000
  readonly property int notificationPopupDefaultWidth: 386
  readonly property int notificationPopupMaxWidth: 560
  readonly property int notificationActionMinWidth: 112
  readonly property int notificationActionSpacing: 6
  function itemNotification(item) {
    return item?.notification || null;
  }

  function setNotificationReplyDraft(id, text) {
    if (id === undefined || id === null || (notificationReplyDrafts[id] ?? "") === text)
      return;
    const drafts = Object.assign({}, notificationReplyDrafts);
    if (text.length > 0)
      drafts[id] = text;
    else
      delete drafts[id];
    notificationReplyDrafts = drafts;
  }

  function notificationAppName(notification) {
    return String(notification?.appName || "Application");
  }

  function notificationIsResident(notification) {
    return Boolean(notification?.resident) || hintBoolean(notification, "resident", false);
  }

  function notificationPopupPersistent(notification) {
    return notificationIsResident(notification) || Number(notification?.expireTimeout ?? -1) === 0 || Boolean(notification?.hasInlineReply);
  }

  function notificationPopupDuration(notification) {
    const requested = Number(notification?.expireTimeout ?? -1);
    return requested > 0 ? Math.max(1000, requested) : popupTimeout;
  }

  function notificationIsCritical(notification) {
    const urgency = notification?.urgency;
    if (typeof urgency === "number")
      return urgency >= 2;

    const hint = hintValue(notification, "urgency");
    if (typeof hint === "number")
      return hint >= 2;

    const normalized = String(urgency ?? hint ?? "").trim().toLowerCase();
    return normalized === "critical" || normalized === "2";
  }

  function relativeNotificationTime(timestamp) {
    const now = notificationTimelineNow;
    const elapsed = Math.max(0, now - Number(timestamp || now));
    const seconds = Math.floor(elapsed / 1000);
    const minutes = Math.floor(elapsed / 60000);
    if (seconds < 60)
      return seconds + "s";
    if (minutes < 60)
      return minutes + "m";

    const hours = Math.floor(minutes / 60);
    if (hours < 24)
      return hours + "h";

    const days = Math.floor(hours / 24);
    if (days < 7)
      return days + "d";

    return Qt.formatDateTime(new Date(Number(timestamp)), "MMM d");
  }

  function notificationGroupKey(notification, priority = notificationIsCritical(notification) || notificationPopupPersistent(notification)) {
    return (priority ? "priority:" : "recent:") + notificationAppName(notification).toLowerCase();
  }

  function notificationGroups() {
    const groupsByKey = Object.create(null);
    const priority = [];
    const recent = [];
    for (const item of notifications) {
      const notification = itemNotification(item);
      const needsAttention = notificationIsCritical(notification) || notificationPopupPersistent(notification);
      const key = notificationGroupKey(notification, needsAttention);
      let group = groupsByKey[key];
      if (!group) {
        group = {key, items: []};
        groupsByKey[key] = group;
        (needsAttention ? priority : recent).push(group);
      }
      group.items.push(item);
    }
    return priority.concat(recent);
  }

  function notificationGroupExpanded(key) {
    return Boolean(expandedNotificationGroups[String(key)]);
  }

  function toggleNotificationGroup(key) {
    const next = Object.assign({}, expandedNotificationGroups);
    const normalized = String(key);
    next[normalized] = !next[normalized];
    expandedNotificationGroups = next;
  }

  function visibleNotificationActions(notification) {
    return (notification?.actions || []).filter(function (action) {
      return action?.invoke && action.identifier !== "default" && actionLabel(action).length > 0;
    });
  }

  function defaultNotificationAction(notification) {
    // The card itself is the target, so the default action needs no button label.
    return (notification?.actions || []).find(function (action) {
      return action?.identifier === "default" && action.invoke;
    }) || null;
  }

  function actionLabel(action) {
    return String(action?.text || "").trim();
  }

  function iconSource(icon) {
    const value = String(icon || "").trim();
    if (value.length === 0)
      return "";
    if (value.startsWith("/") || value.startsWith("file:") || value.startsWith("image:") || value.startsWith("qrc:"))
      return value;
    return Quickshell.iconPath(value, true);
  }

  function notificationVisualSource(notification) {
    const image = String(notification?.image || "").trim();
    if (image.length > 0) {
      // Quickshell converts a themed freedesktop image-path hint into an
      // unchecked image://icon URL before exposing Notification.image. Resolve
      // that original Theme name through the checked public API so a missing
      // icon becomes our normal fallback instead of a missing-texture image.
      let hintedImage = hintValue(notification, "image-path");
      if (hintedImage === undefined || hintedImage === null || hintedImage === "")
        hintedImage = hintValue(notification, "image_path");
      hintedImage = String(hintedImage || "").trim();

      if (hintedImage.length > 0 && image === Quickshell.iconPath(hintedImage))
        return Quickshell.iconPath(hintedImage, true);

      return image;
    }
    return iconSource(notification?.appIcon || "");
  }

  function notificationActionIconSource(notification, action) {
    if (!notification?.hasActionIcons)
      return "";
    return iconSource(action?.identifier || "");
  }

  function notificationActionsWidth(actions, notification) {
    let width = 0;
    for (const action of actions) {
      const iconWidth = notificationActionIconSource(notification, action).length > 0 ? 23 : 0;
      const labelWidth = Math.ceil(notificationActionFont.advanceWidth(actionLabel(action)));
      width += Math.max(notificationActionMinWidth, labelWidth + 20 + iconWidth) + notificationActionSpacing;
    }
    return Math.max(0, width - notificationActionSpacing);
  }

  function notificationPopupWidth(outputName) {
    let width = notificationPopupDefaultWidth;
    for (let i = 0; i < notificationPopupModel.count; i++) {
      const popup = popupData(notificationPopupModel.get(i).popupId);
      if (popup.outputName !== outputName)
        continue;
      const notification = itemNotification(popup);
      const contentWidth = notificationActionsWidth(visibleNotificationActions(notification), notification) + 26;
      width = Math.max(width, Math.min(notificationPopupMaxWidth, contentWidth));
    }
    return width;
  }

  function invokeNotificationAction(action) {
    if (action?.invoke)
      action.invoke();
  }

  function invokeDefaultNotificationAction(notification) {
    invokeNotificationAction(defaultNotificationAction(notification));
  }

  function hintValue(notification, name) {
    const hints = notification?.hints || {};
    return hints[name];
  }

  function hintBoolean(notification, name, fallback) {
    const value = hintValue(notification, name);
    if (value === undefined || value === null)
      return fallback;
    if (typeof value === "boolean")
      return value;
    if (typeof value === "number")
      return value !== 0;

    const normalized = String(value).trim().toLowerCase();
    if (["1", "true", "yes", "on"].includes(normalized))
      return true;
    if (["0", "false", "no", "off"].includes(normalized))
      return false;

    return fallback;
  }

  function escapeNotificationText(value) {
    return String(value || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\"/g, "&quot;").replace(/'/g, "&#39;");
  }

  function safeNotificationLink(value) {
    const link = String(value || "").trim();
    const match = link.match(/^([a-z][a-z0-9+.-]*):/i);
    if (!match)
      return "";

    const scheme = match[1].toLowerCase();
    return ["file", "http", "https", "mailto"].includes(scheme) ? link : "";
  }

  function sanitizeNotificationBody(body) {
    return String(body || "").replace(/<[^>]*>/g, function (tag) {
      const normalized = tag.trim().toLowerCase();
      const simpleTag = normalized.match(/^<\s*(\/?)\s*(b|i|u)\s*>$/);
      if (simpleTag)
        return "<" + simpleTag[1] + simpleTag[2] + ">";
      if (/^<\s*br\s*\/?\s*>$/.test(normalized))
        return "<br>";
      if (/^<\s*\/\s*a\s*>$/.test(normalized))
        return "</a>";

      const anchor = tag.match(/^<\s*a\b[^>]*\bhref\s*=\s*(["'])(.*?)\1[^>]*>$/i);
      if (anchor) {
        const link = safeNotificationLink(anchor[2]);
        return link.length > 0 ? "<a href=\"" + escapeNotificationText(link) + "\">" : "";
      }

      const image = tag.match(/^<\s*img\b[^>]*\balt\s*=\s*(["'])(.*?)\1[^>]*>$/i);
      if (image)
        return escapeNotificationText(image[2]);
      if (/^<\s*img\b/i.test(normalized))
        return "";

      return escapeNotificationText(tag);
    }).replace(/\r\n?|\n/g, "<br>");
  }

  function openNotificationLink(value) {
    const link = safeNotificationLink(value);
    if (link.length > 0)
      Qt.openUrlExternally(link);
  }

  function notificationProgress(notification) {
    let rawValue = hintValue(notification, "value");
    if (rawValue === undefined || rawValue === null || rawValue === "")
      rawValue = hintValue(notification, "has-percentage");
    if (rawValue === undefined || rawValue === null || rawValue === "")
      return {
        visible: false,
        value: 0,
        text: ""
      };

    const value = Number(rawValue);
    let maximum = Number(hintValue(notification, "value-max"));
    if (!isFinite(maximum) || maximum <= 0)
      maximum = 100;
    if (!isFinite(value) || value < 0)
      return {
        visible: false,
        value: 0,
        text: ""
      };

    const fraction = Math.max(0, Math.min(1, value / maximum));
    return {
      visible: true,
      value: fraction,
      text: Math.round(fraction * 100) + "%"
    };
  }

  function notificationPolicy(notification, output = outputName) {
    const popup = hintBoolean(notification, "x-desktop-shell-popup", true);
    const bypassDnd = hintBoolean(notification, "x-desktop-shell-bypass-dnd", false);
    const suppressSound = hintBoolean(notification, "suppress-sound", false);
    // Blueman marks only its routine connect/disconnect notifications as
    // transient. Keep those visible, but do not turn device state changes into
    // audible alerts; authentication and error notifications remain audible.
    const silentBluetoothConnection = String(notification?.appName || "").trim().toLowerCase() === "blueman" && Boolean(notification?.transient);
    const allowedByDnd = !dnd || bypassDnd;

    return {
      popup: popup && allowedByDnd && !popupBlocked(output, notification),
      sound: !suppressSound && !silentBluetoothConnection && allowedByDnd
    };
  }

  function post(message) {
    const id = nextLocalId--;
    const notification = Object.assign({ urgency: 1 }, message, { id });
    if (message.actions) {
      notification.actions = message.actions.map(action => ({
        identifier: action.identifier,
        text: action.text,
        invoke: () => {
          if (!notifications.some(item => item.id === id))
            return;
          dismissNotification(id);
          action.invoke();
        }
      }));
    }
    publish(notification);
    return id;
  }

  function publish(notification) {
    const policy = notificationPolicy(notification);
    const item = { id: Number(notification.id), notification, time: Date.now() };
    if (!notification.transient)
      notifications = [item].concat(notifications);
    if (policy.sound && notificationSound)
      Quickshell.execDetached(["pw-play", notificationSound]);
    if (policy.popup)
      addPopup(item);
    else if (notification.transient)
      notification.expire();
  }

  function removeClearedNotification(id) {
    const index = clearedNotifications.findIndex(item => item.id === id);
    if (index < 0)
      return false;
    const remaining = clearedNotifications.slice();
    remaining.splice(index, 1);
    clearedNotifications = remaining;
    if (!remaining.length)
      clearUndoTimer.stop();
    return true;
  }

  function removeNotification(id, dismissOriginal) {
    setNotificationReplyDraft(id, "");
    const popupItem = popupData(id);
    const index = notifications.findIndex(function (n) {
      return n.id === id;
    });
    if (index < 0) {
      removeClearedNotification(id);
      if (popupIndex(id) >= 0)
        hidePopup(id, false);
      if (dismissOriginal && popupItem?.notification)
        popupItem.notification.dismiss?.();
      return;
    }

    const item = notifications[index];
    const next = notifications.slice();
    next.splice(index, 1);
    notifications = next;
    hidePopup(id, false);

    if (dismissOriginal && item?.notification)
      item.notification.dismiss?.();
  }

  function dismissNotification(id) {
    removeNotification(id, true);
  }

  function clearNotifications() {
    const current = notifications.slice();
    if (current.length === 0)
      return;

    if (clearedNotifications.length > 0)
      finalizeClearNotifications();

    notifications = [];
    clearedNotifications = current;
    expandedNotificationGroups = ({});
    while (notificationPopupModel.count > 0)
      hidePopup(notificationPopupModel.get(0).popupId);
    clearUndoTimer.restart();
  }

  function undoClearNotifications() {
    if (clearedNotifications.length === 0)
      return;

    clearUndoTimer.stop();
    const restored = clearedNotifications.slice();
    clearedNotifications = [];
    notifications = restored.concat(notifications).sort(function (a, b) {
      return Number(b?.time || 0) - Number(a?.time || 0);
    });
  }

  function finalizeClearNotifications() {
    clearUndoTimer.stop();
    const current = clearedNotifications.slice();
    clearedNotifications = [];

    for (const item of current) {
      setNotificationReplyDraft(item.id, "");
      if (item.notification)
        item.notification.dismiss?.();
    }
  }

  function popupIndex(id) {
    for (let i = 0; i < notificationPopupModel.count; i++) {
      if (notificationPopupModel.get(i).popupId === id)
        return i;
    }
    return -1;
  }

  function setPopupData(item) {
    const next = Object.assign({}, notificationPopupById);
    next[String(item.id)] = item;
    notificationPopupById = next;
  }

  function removePopupData(id) {
    const next = Object.assign({}, notificationPopupById);
    delete next[String(id)];
    notificationPopupById = next;
  }

  function popupData(id) {
    return notificationPopupById[String(id)] || {};
  }

  function addPopup(item, output = outputName) {
    const existing = popupIndex(item.id);
    if (existing === 0)
      return; // The front card already observes the message and restarts its timer.
    if (existing > 0)
      notificationPopupModel.remove(existing);

    const popup = Object.assign({popupTime: Date.now(), outputName: output, pausedMs: 0}, item);
    setPopupData(popup);
    notificationPopupModel.insert(0, {
      popupId: popup.id,
      outputName: popup.outputName
    });

    while (notificationPopupModel.count > 4) {
      let staleIndex = -1;
      for (let i = notificationPopupModel.count - 1; i >= 0; i--) {
        const candidate = popupData(notificationPopupModel.get(i).popupId);
        if (!notificationPopupPersistent(itemNotification(candidate))) {
          staleIndex = i;
          break;
        }
      }

      if (staleIndex < 0)
        break;

      const staleId = notificationPopupModel.get(staleIndex).popupId;
      hidePopup(staleId);
    }
  }

  function hidePopup(id, expireTransient) {
    const popup = popupData(id);
    const index = popupIndex(id);
    if (index >= 0)
      notificationPopupModel.remove(index);
    removePopupData(id);

    if (expireTransient !== false && popup?.notification?.transient)
      popup.notification.expire();
  }

  function patchPopup(id, patch) {
    const current = popupData(id);
    if (current.id !== undefined)
      setPopupData(Object.assign({}, current, patch));
  }

  function setDnd(enabled) {
    dnd = enabled;
    dndFile.setText(dnd ? "1" : "0");
  }

  function toggleDnd() {
    setDnd(!dnd);
  }

  Timer {
    interval: 1000
    running: root.active && root.notifications.length > 0
    repeat: true
    onTriggered: root.notificationTimelineNow = Date.now()
  }

  Timer {
    id: clearUndoTimer
    interval: root.clearUndoTimeout
    repeat: false
    onTriggered: root.finalizeClearNotifications()
  }

  ListModel {
    id: notificationPopupModel
  }

  FontMetrics {
    id: notificationActionFont
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.captionSize
  }

  IpcHandler {
    target: "notifications"
    function status(): string {
      return JSON.stringify({ dnd: root.dnd, count: root.notifications.length });
    }
    function toggleDnd(): string {
      root.toggleDnd();
      return status();
    }
    function setDnd(enabled: bool): string {
      root.setDnd(enabled);
      return status();
    }
    function list(): string {
      return JSON.stringify(root.notifications.map(function(item) {
        return { id: String(item.id), app: String(item.notification?.appName || ""),
                 summary: String(item.notification?.summary || ""), body: String(item.notification?.body || ""),
                 time: Number(item.time || 0) };
      }));
    }
    function dismiss(id: string): string {
      const item = root.notifications.find(item => String(item.id) === id);
      if (!item)
        return JSON.stringify({ error: { code: "not-found", message: "Notification is not available" } });
      root.dismissNotification(item.id);
      return status();
    }
    function clear(): string {
      root.clearNotifications();
      return status();
    }
  }

  FileView {
    id: dndFile
    path: preferencesDir + "/dnd"
    preload: true
    watchChanges: true
    onFileChanged: reload()
    printErrors: false
    onLoaded: {
      root.dnd = text().trim() === "1";
      root.dndReady = true;
    }
    onLoadFailed: {
      root.dnd = false;
      root.dndReady = true;
    }
  }

  NotificationServer {
    extraHints: ["sound"]
    actionIconsSupported: true
    actionsSupported: true
    bodyHyperlinksSupported: true
    bodyImagesSupported: false
    bodyMarkupSupported: true
    bodySupported: true
    imageSupported: true
    inlineReplySupported: true
    keepOnReload: false
    persistenceSupported: true

    onNotification: function (notification) {
      notification.tracked = true;
      const notificationId = Number(notification.id);
      // Replacements update the tracked object without another onNotification.
      // Coalesce summary and body changes from the same Notify call.
      let closed = false;
      let summary = notification.summary;
      let body = notification.body;
      function refreshMessage() {
        if (closed || (summary === notification.summary && body === notification.body))
          return;
        summary = notification.summary;
        body = notification.body;
        // A replacement during Undo is new content. The old clear operation
        // must neither restore it twice nor dismiss it when the timer expires.
        const remaining = notifications.filter(entry => entry.id !== notificationId);
        if (remaining.length === notifications.length && !root.removeClearedNotification(notificationId))
          return;
        const updated = { id: notificationId, notification: notification, time: Date.now() };
        notifications = [updated].concat(remaining);
        // Promote the updated card on its original output, even if focus moved.
        const popup = root.popupData(notificationId);
        const output = popup.outputName ?? root.outputName;
        if (root.notificationPolicy(notification, output).popup)
          root.addPopup(updated, output);
        else if (popup.id !== undefined)
          root.hidePopup(notificationId);
      }
      function scheduleRefresh() {
        Qt.callLater(refreshMessage);
      }
      notification.summaryChanged.connect(scheduleRefresh);
      notification.bodyChanged.connect(scheduleRefresh);
      notification.closed.connect(function () {
        closed = true;
        root.removeNotification(notificationId, false);
      });

      root.publish(notification);
    }
  }
}
