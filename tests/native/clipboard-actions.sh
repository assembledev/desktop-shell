#!/usr/bin/env bash
set -euo pipefail
source_root="$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
cp -R "$source_root/src/modules" "$test_root/modules"
cp "$source_root/tests/native/clipboard-actions.qml" "$test_root/shell.qml"
# Only the layer container needs Wayland; keep the production action/state logic.
python3 - "$test_root/modules/clipboard_history/ClipboardHistory.qml" <<'PYTHON'
from pathlib import Path
import sys
path = Path(sys.argv[1])
source = path.read_text()
start = source.index("  PanelWindow {\n")
end = source.index("    InputIntent {", start)
source = source[:start] + "  property alias testList: list\n  property alias testQuery: search.text\n  Window {\n    id: window\n    visible: true\n    width: 800\n    height: 700\n\n" + source[end:]
path.write_text(source)
PYTHON
printf '#!%s\n' "$(command -v bash)" >"$test_root/backend"
cat >>"$test_root/backend" <<'BACKEND'
set -eu
case "${2:-list-json}" in
  list-json)
    printf 'list\n' >>"$TEST_LIST_LOG"
    generation="$(wc -l <"$TEST_LIST_LOG")"
    printf '[{"entryId":"fixture","label":"Example","kind":"text","dimensions":"","image":false,"size":7,"generation":%s}]\n' "$generation"
    ;;
  delete)
    printf 'delete %s\n' "$3" >>"$TEST_ACTION_LOG"
    [ "$3" != failed ]
    ;;
  copy) printf 'copy %s\n' "$3" >>"$TEST_ACTION_LOG" ;;
  wipe)
    previous="$(cat "$TEST_ACTION_LOG")"
    printf 'wipe\n' >>"$TEST_ACTION_LOG"
    if [ -n "$previous" ]; then kill -KILL "$$"; fi
    ;;
esac
BACKEND
chmod +x "$test_root/backend"
ln -s backend "$test_root/desktop-shell-clipboard-list"
export PATH="$test_root:$PATH"
export DESKTOP_SHELL_BACKEND="$test_root/backend"
export TEST_DB_FILE="$test_root/history.db"
export DESKTOP_SHELL_CLIPBOARD_DB="$TEST_DB_FILE"
export TEST_ACTION_LOG="$test_root/actions"
export TEST_LIST_LOG="$test_root/lists"
: >"$TEST_ACTION_LOG"
: >"$TEST_LIST_LOG"
mkdir -m 700 "$test_root/runtime" "$test_root/data" "$test_root/user-data" "$test_root/home" "$test_root/config" "$test_root/state"
cat >"$test_root/dbus.conf" <<'CONF'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <policy context="default">
    <allow own="*"/>
    <allow send_destination="*"/>
    <allow receive_sender="*"/>
  </policy>
</busconfig>
CONF
env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u DESKTOP_SHELL_CONFIG \
  HOME="$test_root/home" XDG_CONFIG_HOME="$test_root/config" XDG_STATE_HOME="$test_root/state" \
  QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR="$test_root/runtime" \
  XDG_DATA_DIRS="$test_root/data" XDG_DATA_HOME="$test_root/user-data" \
  timeout --kill-after=1s 8s dbus-run-session --config-file="$test_root/dbus.conf" -- quickshell --no-color --path "$test_root/shell.qml"
if [ "$(cat "$TEST_ACTION_LOG")" != $'wipe\ndelete failed\ndelete good\nwipe\ndelete recovered' ]; then
  printf 'unexpected clipboard actions:\n' >&2
  cat "$TEST_ACTION_LOG" >&2
  exit 1
fi
