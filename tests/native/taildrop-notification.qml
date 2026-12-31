import QtQuick
import Quickshell
import "modules/control_center"
import "modules/tailscale/TailscaleStatus.js" as Status

ShellRoot {
  id: suite
  property int saved: 0

  NotificationModel {
    id: history
    preferencesDir: Quickshell.env("XDG_RUNTIME_DIR")
    outputName: "test"
    active: false
    onDndReadyChanged: if (dndReady) Qt.callLater(suite.run)
  }
  function verify(condition, message) {
    if (!condition) { console.error("FAIL taildrop notification: " + message); Qt.exit(1); }
  }
  function save(files) {
    verify(files.length === 2 && files[0].name === "<file>&.txt" && files[1].name === "notes.md", "wrong batch");
    saved++;
  }
  function run() {
    const files = [{name:"<file>&.txt",size:1},{name:"notes.md",size:2}];
    const id = history.post(Status.receivedNotification(files, "", suite.save));
    files.push({name:"later.txt",size:3});
    const message = history.popupData(id).notification;
    verify(id < 0 && message.appName === "Tailscale" && message.summary === "2 files received", "wrong metadata");
    verify(message.body === "&lt;file&gt;&amp;.txt<br/>notes.md", "unsafe or altered filenames");
    verify(message.urgency === 1 && history.notifications.length === 1, "not retained at normal urgency");
    const action = history.visibleNotificationActions(message)[0];
    verify(action.identifier === "save" && action.text === "Save", "missing action");
    history.setDnd(true);
    verify(!history.popups.count && history.notifications.length === 1, "DND did not retire the visible popup");
    history.setDnd(false);
    verify(!history.popups.count, "disabling DND replayed an old popup");
    history.clearNotifications();
    history.undoClearNotifications();
    history.invokeNotificationAction(action);
    history.invokeNotificationAction(action);
    verify(saved === 1 && !history.notifications.length, "Save must be single-use, even from history");

    history.dnd = true;
    for (let i = 0; i < 5; i++)
      history.post(Status.receivedNotification(files, "", suite.save));
    verify(history.notifications.length === 5 && !history.popups.count, "DND history");
    const stale = history.notifications[0].notification.actions[0];
    const critical = history.post({appName: "Tailscale", urgency: 2});
    const recent = history.post({appName: "Notes"});
    verify(!history.historyGroups.length, "grouped hidden history");
    history.active = true;
    const groups = history.historyGroups;
    verify(groups.length === 3 && groups[0].items[0].id === critical && groups[1].items[0].id === recent,
           "expected priority first, then newest app");
    verify(groups[2].items.length === 5 && groups[2].items[0].id === history.notifications[2].id,
           "normal messages should stay together, newest first");
    history.active = false;
    verify(!history.historyGroups.length && history.notifications.length === 7, "closing lost history or retained groups");
    history.clearNotifications();
    history.finalizeClearNotifications();
    history.invokeNotificationAction(stale);
    verify(saved === 1 && !history.clearedNotifications.length, "cleared Save was still active");
    console.log("PASS taildrop notifications: literal names, DND, undo, single-use batch Save and final dismissal");
    Qt.quit();
  }
  Timer { interval: 5000; running: true; onTriggered: Qt.exit(1) }
}
