"""Exercise the hardware commands without a system bus or writable devices."""
import json
import os
from pathlib import Path
import shutil
import signal
import socket
import subprocess
import tempfile
import threading
import time

cli = os.environ["DESKTOP_SHELL_EXECUTABLE"]


def stub(name, script):
    binary = root / name
    binary.write_text(f"#!{shutil.which('bash')}\nset -eu\n{script}\n")
    binary.chmod(0o700)


def run(*args, code=0, **options):
    p = subprocess.run([cli, *args], env=env, text=True, capture_output=True, timeout=5, **options)
    assert p.returncode == code, (args, p)
    return p.stdout.strip()


def monitors():
    while True:
        conn, _ = server.accept()
        with conn:
            assert conn.recv(128) == b"j/monitors"
            conn.sendall(json.dumps([{"name": focus, "focused": True}]).encode())


def props(**values):
    return {k: {"data": v} for k, v in values.items()}


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"], XDG_RUNTIME_DIR=tmp,
               DESKTOP_SHELL_SYS_ROOT=tmp, WAYLAND_DISPLAY="test", HYPRLAND_INSTANCE_SIGNATURE="test")
    light = "brightness"
    state = root / "desktop-shell"
    device = root / "class/backlight/lcd"
    device.mkdir(parents=True)
    (device / "max_brightness").write_text("1000\n")
    value = device / "brightness"
    value.write_text("501\n")
    # logind may mediate writes. Only an explicit change may test permission.
    value.chmod(0o444)
    stub("brightnessctl", 'touch "$XDG_RUNTIME_DIR/attempted"; exit 1')
    assert json.loads(run(light, "capabilities")) == dict(
        supported=True, backend="backlight", writable=True, percent=50)
    assert not (root / "attempted").exists()
    run(light, "set", "75", code=1)
    assert (root / "attempted").exists() and int(value.read_text()) == 501
    actual = value.rename(device / "actual_brightness")
    assert not json.loads(run(light, "capabilities"))["writable"]
    actual.rename(value)
    value.chmod(0o644)
    stub("brightnessctl", 'test "$4" = lcd; echo "$6" > "$XDG_RUNTIME_DIR/class/backlight/lcd/brightness"')
    assert json.loads(run(light, "capabilities")) == dict(
        supported=True, backend="backlight", writable=True, percent=50)
    run(light, "idle-dim")
    run(light, "idle-dim")
    assert int(value.read_text()) == 301
    run(light, "idle-restore")
    assert int(value.read_text()) == 501
    run(light, "up")
    assert int(value.read_text()) == 550
    run(light, "set", "101", code=2)
    run(light, "set", "3")
    run(light, "down")
    assert int(value.read_text()) == 0 and not (state / "brightness-value").exists()

    # Quickshell may destroy the watcher with SIGKILL while udev is quiet.
    stub("udevadm", 'echo "$$" > "$XDG_RUNTIME_DIR/pid"; exec sleep 15')
    for sig in (signal.SIGTERM, signal.SIGKILL):
        with subprocess.Popen([cli, "internal", light, "watch"], stdout=subprocess.PIPE, env=env) as proc:
            try:
                assert proc.stdout.readline() == b"0\n"
                for _ in range(100):
                    if (root / "pid").exists() and (root / "pid").stat().st_size:
                        break
                    time.sleep(.01)
                pid = int((root / "pid").read_text())
                (root / "pid").unlink()
            finally:
                proc.send_signal(sig)
            proc.wait(timeout=2)
        for _ in range(100):
            try:
                if Path(f"/proc/{pid}/stat").read_text().split()[2] == "Z":
                    break
            except FileNotFoundError:
                break
            time.sleep(.01)
        else:
            raise AssertionError("orphaned backlight monitor")

    device.rename(root / "detached")
    sock = root / "hypr/test/.socket.sock"
    sock.parent.mkdir(parents=True)
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(sock))
    server.listen()
    threading.Thread(target=monitors, daemon=True).start()
    stub("ddcutil", '''case "$1" in
      detect) printf 'Display 1\\n I2C bus: /dev/i2c-7\\n DRM connector: card0-DP-1\\nDisplay 2\\n I2C bus: /dev/i2c-9\\n DRM connector: card0-DP-2\\n' ;;
      --terse) echo "VCP 10 C $3 20" ;;
      *) exit 1 ;;
    esac''')
    focus = "DP-1"
    # Losing the backlight must not start a DDC monitor or even probe its bus.
    assert run("internal", light, "watch", code=3) == ""
    assert not (state / "brightness-target").exists()
    assert not (state / "brightness-value").exists()
    assert json.loads(run(light, "capabilities"))["valuePath"] == str(state / "brightness-value")
    assert run(light) == "35"
    focus = "DP-2"
    assert run(light) == "45" and int((state / "brightness-value").read_text()) == 45
    focus = "unknown"
    assert not json.loads(run(light, "capabilities"))["supported"]

    bt = "bluetooth"
    address = "00:11:22:33:44:55"
    radio = props(Powered=True, PowerState="off-enabling")
    headset = props(Address=address, Adapter="/radio", Connected=True)
    objects = {"/radio": {"org.bluez.Adapter1": radio},
               "/radio/headset": {"org.bluez.Device1": headset},
               "/other/device": {"org.bluez.Device1": props(Adapter="/other", Address=address, Connected=True)}}
    log = root / "actions"
    env.update(LOG=str(log), FAIL="", BUS=json.dumps({"data": [objects]}))
    stub("busctl", '''echo query >> "$LOG"
if [ "$(grep -c query "$LOG")" -ge 2 ]; then echo "${BUS/off-enabling/on}"; else echo "$BUS"; fi''')
    stub("rfkill", 'echo "$*" >> "$LOG"; if [ "$1" = --noheadings ]; then echo 1; fi')
    stub("bluetoothctl", 'echo "$*" >> "$LOG"; test "$1" != "$FAIL"')
    private = ["discoverable off", "pairable off"]
    run("internal", bt, "session-close")
    assert log.read_text().splitlines() == ["query", *private]
    run(bt, "off")
    assert log.read_text().splitlines()[-4:] == [*private, "--noheadings --output ID list bluetooth", "block bluetooth"]
    log.write_text("")
    run(bt, "on")
    assert log.read_text().splitlines()[1:] == ["unblock bluetooth", "query", "query", *private]
    assert run("internal", bt, "session", input="close\n") == "ready"
    assert log.read_text().splitlines()[-4:] == ["pairable on", "discoverable on", *private]
    env["FAIL"] = "discoverable"
    run("internal", bt, "session", input="", code=1)
    assert log.read_text().splitlines()[-2:] == private
    run(bt, "pair", address + "\n", code=2)
    for connected, fail, code in [(True, "connect", 0), (False, "connect", 3), (False, "trust", 4), (False, "pair", 1)]:
        headset["Connected"]["data"] = connected
        env.update(BUS=json.dumps({"data": [objects]}), FAIL=fail)
        run(bt, "pair", address, code=code)
    env["BUS"] = '{"data":[{}]}'
    log.write_text("")
    run("internal", bt, "session-close")
    assert log.read_text().splitlines() == ["query"]
