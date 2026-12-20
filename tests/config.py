"""Check the environment delivered to Quickshell through the public CLI."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

cli = os.environ["DESKTOP_SHELL_EXECUTABLE"]
default = Path(sys.argv[1])


def run(*args, fail=False):
    p = subprocess.run([cli, *args], env=env, cwd=root, text=True, capture_output=True, timeout=5)
    if fail:
        assert p.returncode and not p.stdout, (args, p)
        return p.stderr
    assert not p.returncode, (args, p.stderr)
    return p.stdout.strip()


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    config = root / "desktop-shell/config.json"
    config.parent.mkdir()
    env = dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=tmp, XDG_CONFIG_HOME=tmp, XDG_STATE_HOME=tmp,
               DESKTOP_SHELL_DEFAULT_CONFIG=str(default), DESKTOP_SHELL_QML=tmp,
               HYPRLAND_INSTANCE_SIGNATURE="test", WAYLAND_DISPLAY="test", PATH=tmp + ":" + os.environ["PATH"])
    env.pop("DESKTOP_SHELL_CONFIG", None)
    for name, script in {
        "cliphist": 'print("db-path\\tcache/cliphist/db")',
        "quickshell": '''import os, json
print(json.dumps({k.removeprefix("DESKTOP_SHELL_"): v for k,v in os.environ.items() if k.startswith("DESKTOP_SHELL_")}))''',
    }.items():
        (root / name).write_text(f"#!{sys.executable}\n{script}\n")
        (root / name).chmod(0o700)

    assert run("config", "path") == str(default)
    config.write_text("{}")
    assert run("config") == str(config)
    defaults = json.loads(default.read_text())
    config.write_text(json.dumps({"bar": {"compact": None, "workspaceIcons": None}, "browserTabs": {"enable": None}}))
    values = json.loads(run("start", "--foreground"))
    assert values["CLIPBOARD_DB"] == str(root / "cache/cliphist/db")
    assert (root / "cache/cliphist").is_dir()
    assert json.loads(values["WORKSPACES_JSON"]) == defaults["workspaces"]["items"]
    assert json.loads(values["THEME_JSON"]) == defaults["theme"]
    assert values["DEFAULT_WALLPAPER"] == str(root / "Wallpapers/wallpaper.jpg")
    assert [values[k] for k in ("BAR_COMPACT", "BAR_SHOW_VRAM", "BAR_WORKSPACE_ICONS", "BROWSER_TABS")] == ["0","1","1","0"]

    literal = 'quotes " $(false) \\ tabs\tand\nnewlines\n'
    config.write_text(json.dumps(dict(output=literal, browserTabs=dict(displayName=literal, enable=True),
        bar=dict(compact=True, showVram=False, workspaceIcons=False), theme=dict(textPrimary="#abcdef"),
        integrations=dict(recordingStateFile="capture/state"))))
    values = json.loads(run("internal", "lock-run"))
    assert values["OUTPUT"] == values["BROWSER_NAME"] == literal
    assert values["RECORDING_STATE"] == str(root / "capture/state")
    assert json.loads(values["THEME_JSON"]) == defaults["theme"] | {"textPrimary": "#abcdef"}
    assert [values[k] for k in ("BAR_COMPACT", "BAR_SHOW_VRAM", "BAR_WORKSPACE_ICONS", "BROWSER_TABS")] == ["1","0","0","1"]

    for field in ("bar.compact", "bar.showVram", "bar.workspaceIcons", "browserTabs.enable"):
        section, key = field.split(".")
        for value in ("false", 1, [], {}):
            config.write_text(json.dumps({section: {key: value}}))
            assert field in run("config", "show", fail=True)
    for raw in ("{", "[]", "null", "", '{"bar":[]}', '{"wallpaper":false}', '{"output":"a\\u0000b"}'):
        config.write_text(raw)
        run("start", "--foreground", fail=True)
