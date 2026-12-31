"""Run in the development shell with sway on PATH; uses a private headless compositor."""

import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

src = Path(__file__).resolve().parents[2]
qs = shutil.which("quickshell")
assert qs, "quickshell is required"
sway = shutil.which("sway")
assert sway, "sway is required"
with tempfile.TemporaryDirectory(prefix="popup-headless-") as tmp:
    r = Path(tmp)
    for d in ("home", "runtime", "config", "cache", "state", "data"):
        (r / d).mkdir(mode=0o700)
    (r / "focus").write_text("1")
    (r / "dnd").write_text("1")
    (r / "current").write_text("first\n")
    backend = r / "backend"
    backend.write_text("#!" + shutil.which("bash") + """
if [[ "$1" == system || "$2" == system ]]; then
  echo "$*" >>"$XDG_RUNTIME_DIR/system-calls"
  echo '{"available":true,"activeSince":1000,"nextBootDiffers":false}'
fi
""")
    backend.chmod(0o700)
    env = {
        "PATH": os.environ["PATH"],
        "LANG": "C.UTF-8",
        "QT_QPA_PLATFORM": "wayland",
        "QT_QUICK_BACKEND": "software",
        "HOME": str(r / "home"),
        "XDG_RUNTIME_DIR": str(r / "runtime"),
        "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + str(r / "no-bus"),
        "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=" + str(r / "no-bus"),
        "DESKTOP_SHELL_BACKEND": str(backend),
        "DESKTOP_SHELL_PREFERENCES_DIR": tmp,
        "DESKTOP_SHELL_WALLPAPER_FILE": str(r / "current"),
        "DESKTOP_SHELL_THEME_JSON": os.environ["DESKTOP_SHELL_THEME_JSON"],
        "DESKTOP_SHELL_WORKSPACES_JSON": os.environ["DESKTOP_SHELL_WORKSPACES_JSON"],
        "WLR_BACKENDS": "headless",
        "WLR_HEADLESS_OUTPUTS": "2",
        "WLR_RENDERER": "pixman",
        "WLR_LIBINPUT_NO_DEVICES": "1",
        "XKB_DEFAULT_LAYOUT": "us",
    }
    env.update(
        {
            "XDG_" + n + "_HOME": str(r / n.lower())
            for n in ["CONFIG", "CACHE", "STATE", "DATA"]
        }
    )
    (r / "sway.conf").write_text(
        "output HEADLESS-1 resolution 1200x800 scale 1\n"
        "output HEADLESS-2 resolution 900x1600 scale 1.5\n"
        "xwayland disable\n"
    )
    with open(r / "compositor.log", "w") as log:
        compositor = subprocess.Popen(
            [sway, "--config", str(r / "sway.conf")],
            env=env,
            stdout=log,
            stderr=subprocess.STDOUT,
        )
        try:
            for _ in range(50):
                sockets = [
                    p for p in (r / "runtime").glob("wayland-*") if p.is_socket()
                ]
                if sockets:
                    break
                assert compositor.poll() is None, Path(log.name).read_text()
                time.sleep(0.1)
            assert sockets, "compositor startup timed out"
            env["WAYLAND_DISPLAY"] = sockets[0].name
            shutil.copytree(src / "src/modules", r / "modules")
            shutil.copy(src / "tests/native/network-popover-focus.qml", r / "shell.qml")
            p = subprocess.run(
                [qs, "--no-color", "--path", str(r / "shell.qml")],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            output = p.stdout + p.stderr
            assert p.returncode == 0 and "PASS network popover" in output, output
            print(
                "PASS native Wayland network pointer/keyboard opening and repeated toggle"
            )
            shell = (src / "src/shell.qml").read_text()
            insertion = """
  property int checkStep: -4
  FileView { id: selectionWriter; path: Quickshell.env("DESKTOP_SHELL_WALLPAPER_FILE") }
  function check(condition, message) {
    if (!condition) { console.error("FAIL placement smoke:", message); Qt.exit(1); }
  }
  Timer {
    running: true; repeat: true; interval: root.checkStep < 0 ? 800 : 200
    onTriggered: {
      if (root.checkStep === -4) {
        root.check(barState.dnd && !barState.barOpen, "saved preferences not applied");
        root.check(bars.instances.every(bar => !bar.surface.visible), "hidden bar still reserves space");
        root.check(WallpaperSelection.savedPath === "first", "missing saved wallpaper");
        selectionWriter.setText(" second ");
        controlCenter.inbox.setDnd(false);
        controlCenter.setFocusMode(false);
        root.checkStep++;
        return;
      }
      root.check(!barState.dnd, "bar did not follow DND");
      root.check(WallpaperSelection.savedPath === " second ", "saved wallpaper did not reload exactly");
      if (root.checkStep === -3) {
        root.check(!controlCenter.systemInfo, "system status read while hidden");
        barState.tailscale.filesReceived([{name: "fixture.txt", size: 1}]);
        root.check(controlCenter.inbox.popups.count === 1, "local notification not shown");
        controlCenter.openPanel(true, ShellConfig.screens[0]);
        root.checkStep++;
        return;
      }
      if (root.checkStep === -2) {
        root.check(controlCenter.systemInfo?.activeSince === 1000, "missing system status");
        const inbox = controlCenter.inbox;
        const message = inbox.notifications[0].notification;
        inbox.invokeNotificationAction(inbox.visibleNotificationActions(message)[0]);
        root.check(inbox.notifications.length === 1 && inbox.notifications[0].notification.summary === tailscaleDetails.error,
                   "stale Save did not replace the message with an error");
        inbox.dismissNotification(inbox.notifications[0].id);
        controlCenter.page = "bluetooth";
        root.checkStep++;
        return;
      }
      if (root.checkStep === -1) {
        controlCenter.page = "main";
        root.checkStep++;
        return;
      }
      if (root.checkStep === 0)
        controlCenter.open = false;
      const screenIndex = Math.floor(root.checkStep / 5);
      const step = root.checkStep % 5;
      const screen = ShellConfig.screens[screenIndex];
      const bar = root.barFor(screen);
      root.check(bar !== null, "missing bar");
      root.check(ShellConfig.screens.some(s => s.name === "HEADLESS-2" && s.width === 600 && s.height > s.width), "portrait fractional scaling missing");
      if (step === 0) {
        root.check(barState.metricsVisible, "visible landscape consumer did not enable shared RAM");
        root.check(bar.metricsVisible === !bar.portraitMode, "portrait bar enabled hidden resource metrics");
        root.check(bar.surface.popupTrigger("network") !== null, "missing network anchor");
        networkDetails.openDetails(screen, bar.surface.popupTrigger("network"));
      } else if (step === 1) {
        root.check(networkDetails.open, "network closed unexpectedly");
        const inbox = controlCenter.inbox;
        const other = ShellConfig.screens.find(s => s !== screen);
        root.check(inbox.popupBlocked(screen.name, {urgency: 1}), "active output allowed a competing toast");
        root.check(!inbox.popupBlocked(other.name, {urgency: 1}), "task suppressed another output");
        root.check(!inbox.popupBlocked(screen.name, {urgency: 2}), "task suppressed a critical alert");
        calendar.openCalendar(screen, bar.surface.popupTrigger("calendar"));
      } else if (step === 2) {
        root.check(calendar.open && !networkDetails.open, "task switch failed");
        bar.powerMenu.hibernateAvailable = false;
        bar.powerMenu.request("open", true);
        bar.powerMenu.hibernateAvailable = true;
      } else if (step === 3) {
        root.check(bar.powerMenu.open && !calendar.open, "power task failed");
        root.check(!bar.powerMenu.canHibernate, "power actions moved during the interaction");
        bar.powerMenu.request("close");
        bar.powerMenu.request("open", true);
        root.check(bar.powerMenu.canHibernate, "updated power capabilities missing on reopen");
        bar.powerMenu.request("close");
        calendar.openCalendar(screen);
      } else if (step === 4) {
        root.check(calendar.open && calendar.popupAnchor !== null, "fallback control anchor missing");
        barState.barOpen = false;
        root.check(!calendar.open, "concealed bar kept calendar open");
        root.check(!controlCenter.inbox.popupBlocked(screen.name, {urgency: 1}), "closed task still suppresses toasts");
        root.check(!barState.metricsVisible && !barState.vramVisible, "hidden bars kept resource collectors enabled");
        if (screenIndex + 1 === ShellConfig.screens.length) {
          root.check(ShellConfig.screens.length === 2, "missing mixed-scale output");
          console.log("PASS full shell placement smoke"); Qt.quit();
        } else barState.barOpen = true;
      }
      root.checkStep++;
    }
  }
"""
            shell = shell[: shell.rfind("}")] + insertion + "}\n"
            (r / "shell.qml").write_text(shell)
            p = subprocess.run(
                [qs, "--no-color", "--path", str(r / "shell.qml")],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            output = p.stdout + p.stderr
            assert p.returncode == 0 and "PASS full shell placement smoke" in output, (
                output
            )
            assert (r / "runtime/system-calls").read_text().splitlines() == ["system status"] * 2
            errors = [
                line
                for line in output.splitlines()
                if any(
                    s in line
                    for s in [
                        "TypeError",
                        "ReferenceError",
                        "Binding loop",
                        "Unable to assign",
                        "FAIL",
                    ]
                )
            ]
            assert not errors, "\n".join(errors)
            print(
                "PASS full shell native Wayland: local notification, overview snapshots, bar anchors, task switching, keyboard fallback"
            )
        finally:
            compositor.terminate()
            try:
                compositor.wait(timeout=3)
            except subprocess.TimeoutExpired:
                compositor.kill()
                compositor.wait()
