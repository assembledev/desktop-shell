"""Exercise Add device with Quickshell's native adapter on a private BlueZ bus."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

source = Path(__file__).resolve().parents[2]
if len(sys.argv) == 1:
    with tempfile.TemporaryDirectory(prefix="bluetooth-discovery-") as directory:
        root = Path(directory)
        for file in ("BluetoothModel.qml", "Backend.js"):
            shutil.copy(source / "src/modules/control_center" / file, root)
        shutil.copy(source / "tests/native/bluetooth-discovery.qml", root / "shell.qml")
        (root / "backend").write_text("#!" + shutil.which("bash") + """
set -eu
test "$*" = "internal bluetooth session"
echo ready
read -r request
test "$request" = close
echo closed >>"$XDG_RUNTIME_DIR/sessions"
""")
        (root / "backend").chmod(0o700)
        config = root / "dbus.conf"
        config.write_text("""<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
<policy context="default"><allow own="*"/><allow send_destination="*"/>
<allow receive_sender="*"/></policy></busconfig>""")
        sys.exit(subprocess.call(["dbus-run-session", "--config-file=" + str(config),
                                  "--", sys.executable, __file__, directory]))

root = Path(sys.argv[1])
os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = os.environ["DBUS_SESSION_BUS_ADDRESS"]
DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
name = dbus.service.BusName("org.bluez", bus)
path = "/org/bluez/hci0"
interface = "org.bluez.Adapter1"
values = {"Powered": True, "PowerState": "on", "Name": "Test", "Alias": "Test",
          "Address": "00:00:00:00:00:00", "Discoverable": False, "Pairable": False}
calls = []


class Inventory(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return {path: {interface: values}}


class Adapter(dbus.service.Object):
    @dbus.service.signal("org.freedesktop.DBus.Properties", signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, invalid):
        pass

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return values

    def update(self, discovering):
        calls.append(discovering)
        values["Discovering"] = discovering
        self.PropertiesChanged(interface, {"Discovering": discovering}, [])

    @dbus.service.method(interface)
    def StartDiscovery(self):
        if scenario == "cancel":
            GLib.timeout_add(200, lambda: self.update(True))
        else:
            self.update(True)

    @dbus.service.method(interface)
    def StopDiscovery(self):
        self.update(False)


inventory = Inventory(bus, "/")
adapter = Adapter(bus, path)
for scenario in ("start", "existing", "cancel"):
    calls.clear()
    values["Discovering"] = scenario == "existing"
    env = os.environ | {"QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": str(root),
                        "SCAN_SCENARIO": scenario}
    loop = GLib.MainLoop()
    with subprocess.Popen(["timeout", "6s", "quickshell", "--no-color", "--path",
                           str(root / "shell.qml")], env=env) as process:
        def check_exit():
            if process.poll() is None:
                return True
            loop.quit()
            return False

        GLib.timeout_add(50, check_exit)
        loop.run()
        assert process.returncode == 0, (scenario, calls)
    assert calls == ([] if scenario == "existing" else [True, False]), calls
assert (root / "sessions").read_text().splitlines() == ["closed"] * 3
print("PASS native Bluetooth: Add device starts and stops only its own discovery")
