"""Send real Notify replacements to the shell model on a private session bus."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import dbus


if len(sys.argv) == 1:
    with tempfile.TemporaryDirectory(prefix="notification-replacements-") as tmp:
        root = Path(tmp)
        shutil.copytree(Path(__file__).resolve().parents[2] / "src/modules", root / "modules")
        (root / "shell.qml").write_text("""
import Quickshell
import Quickshell.Io
import "modules/control_center"

ShellRoot {
  NotificationModel {
    id: inbox
    active: false
    outputName: "one"
    preferencesDir: Quickshell.env("XDG_RUNTIME_DIR")
  }
  IpcHandler {
    target: "fixture"
    function undo(): void { inbox.undoClearNotifications(); }
    function focus(output: string): void { inbox.outputName = output; }
    function frontOutput(): string { return inbox.popups.get(0).outputName; }
    function state(): string {
      const popups = [];
      for (let i = 0; i < inbox.popups.count; i++)
        popups.push(inbox.popups.get(i).popupId);
      return JSON.stringify([inbox.notifications.map(n => n.id), inbox.clearedNotifications.map(n => n.id), popups]);
    }
  }
}
""")
        env = dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=tmp, XDG_DATA_HOME=tmp, XDG_DATA_DIRS=tmp,
                   QT_QPA_PLATFORM="offscreen", DESKTOP_SHELL_NOTIFICATION_SOUND="")
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE"):
            env.pop(key, None)
        sys.exit(subprocess.call(["dbus-run-session", "--", sys.executable, __file__, tmp], env=env))

shell = str(Path(sys.argv[1]) / "shell.qml")


def ipc(target, method, *args):
    return subprocess.check_output(["quickshell", "ipc", "--path", shell, "call", target, method, *args],
                                   text=True, timeout=2)


def check(history, cleared, popups):
    # The model coalesces summary and body changes on the next Qt event turn.
    deadline = time.monotonic() + 2
    while True:
        state = json.loads(ipc("fixture", "state"))
        if state == [history, cleared, popups]:
            return
        assert time.monotonic() < deadline, (state, [history, cleared, popups])
        time.sleep(0.02)


bus = dbus.SessionBus()
name = "org.freedesktop.Notifications"
process = subprocess.Popen(["quickshell", "--no-color", "--path", shell])
try:
    deadline = time.monotonic() + 4
    while not bus.name_has_owner(name):
        assert process.poll() is None and time.monotonic() < deadline, "notification server did not start"
        time.sleep(0.02)
    server = dbus.Interface(bus.get_object(name, "/org/freedesktop/Notifications"), name)

    def notify(summary, previous=0):
        return int(server.Notify("Downloads", previous, "", summary, "", [], {}, 0))

    first = notify("Downloading")
    second = notify("Queued")
    check([second, first], [], [second, first])
    ipc("fixture", "focus", "two")
    assert notify("Almost done", first) == first
    check([first, second], [], [first, second])
    assert ipc("fixture", "frontOutput").strip() == "one"
    ipc("notifications", "clear")
    check([], [first, second], [])
    assert notify("Complete", first) == first
    check([first], [second], [first])
    ipc("fixture", "undo")
    check([first, second], [], [first])

    ipc("notifications", "setDnd", "true")
    check([first, second], [], [])
    assert notify("Saved", first) == first
    check([first, second], [], [])
    ipc("notifications", "setDnd", "false")
    check([first, second], [], [])
    print("PASS notification replacement order, original output, Clear all, Undo and DND")
finally:
    process.terminate()
    process.wait(timeout=3)
