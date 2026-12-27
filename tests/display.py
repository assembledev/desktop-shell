"""Exercise the display CLI with a private Hyprland socket and no real outputs."""

import json
import os
import shutil
import socket
import subprocess
import tempfile
import threading
from pathlib import Path

panel = dict(id=0, name="eDP-1", description="Laptop Panel ", focused=True,
             width=2880, height=1800, refreshRate=120, scale=2,
             availableModes=["2880x1800@120.00Hz", "1920x1080@60.00Hz"])
external = dict(id=1, name="DP-5", make="Acer", model="X34", serial="ABC",
                width=3440, height=1440, refreshRate=240, scale=1.25, transform=1, x=1440,
                availableModes=["3440x1440@240.00Hz", "1920x1080@60.00Hz"])
monitors = [panel, external]


def serve():
    while True:
        conn, _ = server.accept()
        with conn:
            request = conn.recv(8192).decode()
            if request == "j/monitors all":
                conn.sendall(json.dumps(monitors).encode())
                continue
            if (root / "reject").exists():
                conn.sendall(b"error: rejected")
                continue
            if request.startswith("/eval ") or request == "/reload":
                lua.write_text(request)
            else:
                assert request.startswith("/dispatch hl.dsp.focus(")
            conn.sendall(b"ok")


def display(*args, error=None):
    p = subprocess.run([env["DESKTOP_SHELL_EXECUTABLE"], "display", *args], env=env, text=True,
                       capture_output=True, timeout=5)
    if error is not None:
        assert p.returncode and error in p.stderr, (args, p)
    else:
        assert not p.returncode, (args, p.stderr)
    return json.loads(p.stdout) if p.stdout else None


def apply(preset="custom", error=None, **options):
    return display("apply", json.dumps(dict(preset=preset, **options)), error=error)


def transaction():
    return json.loads(pending.read_text())


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    env = dict(os.environ, XDG_RUNTIME_DIR=tmp, XDG_STATE_HOME=tmp, WAYLAND_DISPLAY="test",
               HYPRLAND_INSTANCE_SIGNATURE="test",
               PATH=tmp + ":" + os.environ["PATH"])
    pending = root / "desktop-shell/display-pending.json"
    profiles = root / "desktop-shell/displays/profiles.json"
    lua = root / "lua"
    timer = root / "timer"
    for name, body in {
        "systemd-run": 'test ! -e fail-arm || exit 1; printf "%s\\n" "$@" >timer',
        "systemctl": "exit 0",
    }.items():
        script = root / name
        script.write_text(f"#!{shutil.which('bash')}\ncd \"$XDG_RUNTIME_DIR\"\n{body}\n")
        script.chmod(0o700)
    server = socket.socket(socket.AF_UNIX)
    (root / "hypr/test").mkdir(parents=True)
    server.bind(str(root / "hypr/test/.socket.sock"))
    server.listen()
    threading.Thread(target=serve, daemon=True).start()

    status = display()
    assert [status[k] for k in ("activeCount", "internalCount", "externalCount")] == [2, 1, 1]
    assert not status["profileAvailable"] and status["pending"] is None and not profiles.exists()
    assert [o["identity"] for o in status["outputs"]] == ["description:Laptop Panel", "edid:Acer|X34|ABC"]
    profiles.parent.mkdir(parents=True)
    for bad in ["broken", '{"version":2,"profiles":[]}']:
        profiles.write_text(bad)
        for action in ["status", "restore"]:
            display(action, error="display profiles")
        assert profiles.read_text() == bad
    profiles.unlink()

    for change in [{"scale": False}, {"scale": 9}, {"position": "bad"}, {"mode": "800x600@60"}]:
        apply(changes={"eDP-1": change}, error="desktop-shell:")
    apply(changes={"DP-5": {"position": "0x0"}}, error="overlaps")
    (root / "fail-arm").touch()
    apply("extend", error="could not arm")
    assert not lua.exists() and not pending.exists()
    (root / "fail-arm").unlink()

    monitors = [dict(panel, disabled=True, width=0, height=0), dict(external, refreshRate=100)]
    token = apply("duplicate", primary="DP-5")["token"]
    left, right = transaction()["desired"]["outputs"]
    assert left["enabled"] and left["mirror"] == "DP-5" and left["mode"] == "2880x1800@120.00"
    assert right["mode"] == "3440x1440@100"
    display("rollback", token)
    assert not pending.exists() and "transform = 1" in lua.read_text()

    monitors = [panel, external]
    token = apply("internal", primary="DP-5")["token"]
    assert transaction()["desired"]["primary"] == "eDP-1"
    assert not transaction()["desired"]["outputs"][1]["enabled"]
    display("rollback", token)

    token = apply("duplicate", primary="eDP-1")["token"]
    assert display()["pending"]["token"] == token
    assert 'mirror = "eDP-1"' in lua.read_text()
    assert "--on-active=20s" in timer.read_text() and "--timer-property=AccuracySec=1s" in timer.read_text()
    assert timer.read_text().splitlines()[-3:] == ["display", "rollback", token]
    display("keep", token, error="did not take effect")
    assert pending.exists() and not profiles.exists()
    monitors = [panel, dict(external, mirrorOf=0, x=0)]
    profiles.write_text(bad)
    display("keep", token, error="display profiles")
    assert pending.exists() and profiles.read_text() == bad
    profiles.unlink()
    display("keep", token)
    assert not pending.exists() and display()["profileAvailable"]
    saved = profiles.read_text()
    assert json.loads(saved)["profiles"][0]["outputs"][1]["transform"] == 1

    token = apply(changes={"eDP-1": {"scale": 1.5}})["token"]
    assert transaction()["desired"]["outputs"][1]["mirror"] == "eDP-1"
    display("keep", token, error="did not take effect on eDP-1")
    for monitors in [[panel], [panel, external, dict(external, name="DP-7", serial="other")]]:
        display("keep", token, error="connected displays changed")
        assert profiles.read_text() == saved and pending.exists()
    monitors = [panel, external]
    pending.write_text(json.dumps(dict(transaction(), deadline=0)))
    display("keep", token, error="confirmation expired")
    display("rollback", "stale")
    (root / "reject").touch()
    display("rollback", token, error="rejected")
    (root / "reject").unlink()
    assert pending.exists() and profiles.read_text() == saved
    display("restore")
    assert not pending.exists()

    # A connector rename and an older profile without transform must both work.
    monitors = [panel, dict(external, name="DP-6", currentFormat="XBGR2101010")]
    data = json.loads(saved)
    del data["profiles"][0]["outputs"][1]["transform"]
    data["profiles"].append({"topology": "other", "outputs": [], "primaryIdentity": ""})
    profiles.write_text(json.dumps(data))
    display("restore")
    assert 'output = "DP-6"' in lua.read_text() and 'mirror = "eDP-1"' in lua.read_text()
    assert "transform = 1" in lua.read_text()
    assert lua.read_text().count("bitdepth = 10") == 1
    assert 'output = "DP-6", bitdepth = 10' in lua.read_text()
    display("reset")
    assert json.loads(profiles.read_text())["profiles"] == data["profiles"][1:]
    assert lua.read_text() == "/reload"

    # A connector rule must preserve live scanout, not store it in the layout.
    monitors = [dict(panel, currentFormat="XRGB2101010"), dict(external, currentFormat="XRGB8888")]
    token = apply("external")["token"]
    assert lua.read_text().count("bitdepth = 10") == 1
    assert 'output = "eDP-1", bitdepth = 10' in lua.read_text()
    display("rollback", token)
    assert lua.read_text().count("bitdepth = 10") == 1
