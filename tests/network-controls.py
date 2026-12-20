"""Network controls and Taildrop through the public CLI and a local test socket."""
import json
import os
import shutil
import socketserver
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler
from pathlib import Path

cli = os.environ["DESKTOP_SHELL_EXECUTABLE"]
requests = []
peer = dict(ID="pc", DNSName="desk.example.", Online=True, Active=True,
            TailscaleIPs=["100.64.0.2"], TaildropTarget=1, CurAddr="192.0.2.1:42")
status = dict(BackendState="Running", Peer={
    "a": peer, "b": dict(ID="phone", HostName="android", Online=False),
    "c": dict(ID="shared", ShareeNode=True, TaildropTarget=1),
})
name = "../odd name #.txt"
files = [{"Name": name, "Size": 4}]
download = "files/..%2Fodd%20name%20%23.txt"
responses = {"status": status, "files/": files, download: b"data", "files/?waitsec=0": None,
             "ping?ip=100.64.0.2&type=disco": dict(LatencySeconds=0.012, DERPRegionID=5)}


class LocalAPI(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def request_api(self):
        path = self.path.removeprefix("/localapi/v0/")
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        requests.append((self.command, path, body))
        reply = responses.get(path, 404)
        if self.command == "PUT":
            peer["TaildropTarget"] = 0  # Permission changes mid-batch.
            reply = b""
        if isinstance(reply, int):
            self.send_error(reply)
            return
        if not isinstance(reply, bytes):
            reply = json.dumps(reply).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(reply) + self.server.short))
        self.end_headers()
        self.wfile.write(reply)

    do_GET = do_POST = do_PUT = do_DELETE = request_api


def run(*args, code=0):
    proc = subprocess.run([cli, *args], env=env, capture_output=True, timeout=5)
    assert proc.returncode == code, (args, proc.returncode, proc.stderr)
    return proc.stdout


def configure(*providers):
    config.write_text(json.dumps({"bar": {"networkControls": providers},
                                  "integrations": {"tailscaleCommand": str(root / "test cli")}}))


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    config = root / "config.json"
    sock = str(root / "socket")
    env = dict(os.environ, PATH=work + ":" + os.environ["PATH"], SERVICE="active",
               DESKTOP_SHELL_CONFIG=str(config), DESKTOP_SHELL_TAILSCALE_SOCKET=sock)
    for program, script in [("systemctl", 'echo "$SERVICE"; test "$SERVICE" = active'),
                            ("test cli", 'echo "$@"')]:
        (root / program).write_text(f"#!{shutil.which('bash')}\n{script}\n")
        (root / program).chmod(0o700)

    control = "network-control"
    literal = 'first\nsecond; $(false)'
    custom = dict(id="tailscale", statusCommand=["printf", "<%s>", literal, "", "last"],
                  toggleCommand=["true"], selectCommand=["printf", "<%s>", "prefix"])
    configure(custom)
    assert run(control, "status", "tailscale").decode() == f"<{literal}><><last>"
    marker = root / "unexpected"
    bad = dict(custom, statusCommand=["touch", str(marker)])
    configure(bad)
    assert json.loads(run(control, "list")) == [
        dict(id="tailscale", label="tailscale", operations=["status", "toggle", "select"])]
    for changes in (dict(toggleCommand=[]), dict(selectCommand=["a", None]),
                    dict(unit="demo.service"), dict(toggleCommand=["a", "\0"])):
        configure(dict(bad, **changes))
        run(control, "status", "tailscale", code=2)
    configure(bad, bad)
    run(control, "status", "tailscale", code=2)
    assert not marker.exists()
    profile = {"id": "home", "label": "Home"}
    for profiles in [[profile], [], [profile, profile], [profile, {"id": "x", "label": ""}]]:
        configure(dict(custom, statusCommand=["printf", "%s", json.dumps({"profiles": profiles})]))
        output = run(control, "select", "tailscale", "home", code=0 if profiles == [profile] else 2)
        assert output == (b"<prefix><home>" if profiles == [profile] else b"")

    configure(dict(id="vpn", unit="vpn.service", startCommand=["echo", "start"],
                   stopCommand=["echo", "stop"], retryCommand=["echo", "retry"]))
    for state, command in [("active", b"stop\n"), ("failed", b"retry\n"), ("inactive", b"start\n"),
                           ("activating", b""), ("deactivating", b"")]:
        env["SERVICE"] = state
        badge = json.loads(run(control, "status", "vpn"))
        assert badge["active"] == (state == "active") and badge["login"] == (state == "failed")
        assert run(control, "toggle", "vpn", code=0 if command else 1) == command

    api = socketserver.UnixStreamServer(sock, LocalAPI)
    api.short = False
    threading.Thread(target=api.serve_forever, daemon=True).start()
    ts = "tailscale"
    configure({"id": ts})
    env["SERVICE"] = "active"
    data = json.loads(run("internal", ts, "control-status"))
    assert requests == [("GET", "status", b"")] and data["control"]["active"]
    pc, phone = data["peers"]["peers"]
    assert pc["name"] == "desk" and pc["connection"] == "direct" and pc["canSend"]
    assert phone["connection"] == "offline"
    assert json.loads(run(ts, "ping", "pc"))["milliseconds"] == 12
    assert json.loads(run(ts, "ping", "phone"))["state"] == "offline"
    run(ts, "ping", "shared", code=1)
    assert run(control, "toggle", ts) == b"down\n"
    status["BackendState"] = "NeedsLogin"
    assert json.loads(run(control, "status", ts))["login"]
    assert run(control, "toggle", ts) == b"up\n"
    for state in ("InUseOtherUser", "Starting", "FutureState"):
        status["BackendState"] = state
        run(control, "toggle", ts, code=1)
    status["BackendState"] = "Running"
    api.short = True
    assert json.loads(run("internal", ts, "control-status", code=1))["control"] is None
    env["SERVICE"] = "inactive"
    assert json.loads(run("internal", ts, "control-status"))["control"]["tooltip"] == "Tailscale is stopped"
    run(control, "toggle", ts, code=1)  # No privileged helper.
    api.short = False

    assert json.loads(run(ts, "status"))["files"] == [{"name": name, "size": 4}]
    assert json.loads(run("internal", ts, "inbox", "0")) is None
    saved = root / "line\nname #"
    saved.write_bytes(b"old")
    files[0]["Size"] = 9
    run(ts, "receive", name, saved, code=1)
    assert saved.read_bytes() == b"old" and not list(root.glob(".taildrop.*"))
    assert not any(method == "DELETE" for method, *_ in requests)
    files[0]["Size"] = 4
    assert json.loads(run(ts, "receive", name, saved))["inboxRemoved"]
    assert saved.read_bytes() == b"data" and requests[-1] == ("DELETE", download, b"")
    assert json.loads(run("internal", ts, "file-info", saved))[0]["size"] == 4
    result = run(ts, "send", "pc", saved, saved, code=1)
    assert json.loads(result) == {"sent": True, "path": str(saved)}
    assert [r for r in requests if r[0] == "PUT"] == [("PUT", "file-put/pc/line%0Aname%20%23", b"data")]
    api.shutdown()
    api.server_close()
