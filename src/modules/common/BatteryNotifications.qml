import QtQuick
import Quickshell
import "BatteryStatus.js" as BatteryStatus

Scope {
  id: root

  required property var inbox
  property var data: ({ available: false })
  property int announcedLevel: 0
  property int notificationId: 0

  function dismissCurrent() {
    if (notificationId !== 0)
      inbox.dismissNotification(notificationId);
    notificationId = 0;
  }

  function update() {
    if (!data.available || BatteryStatus.externallyPowered(data)) {
      announcedLevel = 0;
      dismissCurrent();
      return;
    }
    if (data.status !== "Discharging")
      return;

    const severity = BatteryStatus.severity(data);
    const level = severity === "critical" ? 2 : severity === "low" ? 1 : 0;
    // Latch each level until charging, so threshold jitter cannot repeat alerts.
    if (level <= announcedLevel)
      return;

    announcedLevel = level;
    dismissCurrent();
    const critical = level === 2;
    notificationId = inbox.post({
      appName: "Battery",
      appIcon: critical ? "battery-caution" : "battery-low",
      urgency: critical ? 2 : 0,
      expireTimeout: critical ? 0 : -1,
      resident: critical,
      hints: { "suppress-sound": !critical },
      summary: critical ? "Battery critically low" : "Battery low",
      body: BatteryStatus.capacity(data) + "% remaining. Connect a charger."
    });
  }

  onDataChanged: update()
  Component.onCompleted: update()
}
