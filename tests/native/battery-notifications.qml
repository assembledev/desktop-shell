import QtQuick
import Quickshell
import "modules/common"
import "modules/control_center"

ShellRoot {
  id: suite
  NotificationModel {
    id: history
    preferencesDir: Quickshell.env("XDG_RUNTIME_DIR")
    outputName: "test"
    active: false
    onDndReadyChanged: if (dndReady) Qt.callLater(suite.run)
  }
  BatteryNotifications {
    id: warnings
    inbox: history
    data: history.dndReady ? {available:true, capacity:15, status:"Discharging"} : {available:false}
  }

  function verify(condition, message) {
    if (!condition) { console.error("FAIL battery notifications: " + message); Qt.exit(1); }
  }
  function sample(capacity, status = "Discharging", available = true) {
    warnings.data = {available, capacity, status};
  }
  function run() {
    verify(history.dnd && history.notifications.length === 1 && !history.popups.count, "startup bypassed DND");
    verify(!history.notificationPolicy(history.notifications[0].notification).sound, "startup sound bypassed DND");
    sample(50, "Charging");
    history.dnd = false;
    sample(60);
    verify(!history.notifications.length, "healthy battery warned");
    sample(30);
    const low = history.notifications[0].notification;
    verify(low.appName === "Battery" && low.summary === "Battery low" && low.urgency === 0, "missing low warning");
    verify(low.body.startsWith("30%") && !history.notificationPolicy(low).sound, "wrong capacity or sound");
    verify(!history.notificationPopupPersistent(low) && history.popups.count === 1, "low warning persistence");
    sample(29); sample(31); sample(30);
    verify(history.notifications.length === 1 && warnings.notificationId === low.id, "low warning repeated");
    sample(15);
    const critical = history.notifications[0].notification;
    verify(history.notifications.length === 1 && critical.id !== low.id && history.popupIndex(low.id) < 0, "critical did not replace low");
    verify(critical.summary === "Battery critically low" && critical.urgency === 2, "wrong critical warning");
    verify(history.notificationPolicy(critical).sound && history.notificationPopupPersistent(critical), "critical sound or persistence");
    history.dismissNotification(critical.id);
    sample(14); sample(16); sample(15);
    verify(!history.notifications.length && !history.popups.count, "dismissed warning repeated");
    sample(15, "Charging"); sample(8);
    verify(history.notifications.length === 1, "starting red did not warn");
    sample(0, "", false);
    verify(!history.notifications.length && !history.popups.count, "battery removal left stale warning");
    sample(25);
    history.clearNotifications();
    sample(100, "Full");
    history.undoClearNotifications();
    sample(0, "Unknown");
    verify(!history.notifications.length, "undo restored stale warning or unknown state warned");
    console.log("PASS battery notifications: DND, thresholds, persistence, dismissal, rearming, recovery and undo");
    Qt.quit();
  }
  Timer { interval: 5000; running: true; onTriggered: Qt.exit(1) }
}
