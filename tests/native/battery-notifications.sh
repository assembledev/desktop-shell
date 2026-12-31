#!/usr/bin/env bash
set -euo pipefail
source_root="$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd)"
command -v dbus-run-session >/dev/null
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
cp -R "$source_root/src/modules" "$test_root/modules"
cp "$source_root/tests/native/battery-notifications.qml" "$test_root/shell.qml"
mkdir -m 700 "$test_root/runtime" "$test_root/data" "$test_root/user-data"
# Keep host portals and notifications outside this isolated test bus.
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
printf 1 >"$test_root/runtime/dnd"
env -u WAYLAND_DISPLAY -u DISPLAY -u DESKTOP_SHELL_NOTIFICATION_SOUND \
  QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR="$test_root/runtime" \
  XDG_DATA_DIRS="$test_root/data" XDG_DATA_HOME="$test_root/user-data" \
  timeout --kill-after=1s 8s dbus-run-session --config-file="$test_root/dbus.conf" -- quickshell --no-color --path "$test_root/shell.qml"
