#!/usr/bin/env bash
set -euo pipefail
default_config="$1"
command_test_root="$(mktemp -d)"
trap 'rm -rf "$command_test_root"' EXIT
mkdir -p "$command_test_root/bin" "$command_test_root/runtime"
export XDG_RUNTIME_DIR="$command_test_root/runtime"
export HYPRLAND_INSTANCE_SIGNATURE=test
export WAYLAND_DISPLAY=wayland-test
export DESKTOP_SHELL_QML="$command_test_root/qml"
export COMMAND_TEST_CALLS="$command_test_root/calls"
printf '#!%s\n' "$(command -v bash)" >"$command_test_root/bin/quickshell"
cat >>"$command_test_root/bin/quickshell" <<'MOCK'
set -euo pipefail
printf '%s\n' "$5/$6" >>"$COMMAND_TEST_CALLS"
case "${COMMAND_TEST_FAILURE:-}" in
  down) exit 1 ;;
  timeout) exit 124 ;;
  ambiguous) echo "Connection lost"; exit 255 ;;
  cold)
    if [ ! -e "$COMMAND_TEST_CALLS.started" ]; then
      echo 'No running instances for "fixture"'
      exit 255
    fi
    ;;
  absent) echo 'No running instances for "fixture"'; exit 255 ;;
  malformed) printf 'Function not found.\n'; exit ;;
  multiple) printf '{}\n{}\n'; exit ;;
  scalar) printf 'true\n'; exit ;;
  missing) exit ;;
  error) printf '{"error":{"code":"unsupported","message":"Not supported"}}\n'; exit ;;
esac
case "$5/$6" in
  launcher/toggle | wallpaper/reload) exit 0 ;;
  wallpaper/preview) test "$7" = "$COMMAND_TEST_IMAGE" ;;
  audio/command) jq -nc --arg target "$8" --arg value "$9" '{accepted:true,target:$target,value:$value}' ;;
  wifi/command) jq -nc --arg ssid "$8" '{accepted:true,ssid:$ssid}' ;;
  media/command) jq -nc --arg player "$8" '{accepted:true,player:$player}' ;;
  notifications/toggleDnd) echo '{"dnd":true}' ;;
  desktopShell/identity) jq -nc --arg build "$DESKTOP_SHELL_EXECUTABLE" '{build:$build}' ;;
  *) exit 1 ;;
esac
MOCK
printf '#!%s\n' "$(command -v bash)" >"$command_test_root/bin/systemctl"
cat >>"$command_test_root/bin/systemctl" <<'MOCK'
printf '%s\n' "$2" >>"$COMMAND_TEST_CALLS"
if [ "$2" = start ]; then
  test "$1 $3" = "--user desktop-shell.service" || exit 1
  touch "$COMMAND_TEST_CALLS.started"
  exit 0
fi
test "$2" = show || exit 1
printf 'ActiveState=active\nMainPID=42\n'
MOCK
chmod +x "$command_test_root/bin/"*
export PATH="$command_test_root/bin:$PATH"
cli() { "$DESKTOP_SHELL_EXECUTABLE" "$@"; }
expect_exit() {
  local expected="$1" actual=0
  shift
  "$@" >"$command_test_root/stdout" 2>"$command_test_root/stderr" || actual="$?"
  if [ "$actual" -ne "$expected" ]; then
    printf 'expected exit %s, got %s: %s\n' "$expected" "$actual" "$*" >&2
    cat "$command_test_root/stderr" >&2
    exit 1
  fi
}
# Help and invalid inputs must not require a valid configuration or touch IPC.
export DESKTOP_SHELL_CONFIG="$command_test_root/broken.json"
printf '{' >"$DESKTOP_SHELL_CONFIG"
cli help | grep -F 'restart' >/dev/null
cli audio --help | grep -F 'Usage: desktop-shell audio' >/dev/null
cli help wifi | grep -F 'Usage: desktop-shell wifi' >/dev/null
cli help-all | grep -F 'Usage: desktop-shell debug' >/dev/null
expect_exit 1 cli start --foreground
grep -F 'invalid configuration' "$command_test_root/stderr" >/dev/null
expect_exit 2 cli help unknown
expect_exit 2 cli audio volume 151
expect_exit 2 cli audio volume -1
expect_exit 2 cli audio volume nan
expect_exit 2 cli audio mute maybe
expect_exit 2 cli audio default stream 43
expect_exit 2 cli wifi connect
expect_exit 2 cli media next one two
expect_exit 2 cli dnd on extra
expect_exit 2 cli center open extra
expect_exit 2 cli launcher toggle extra
expect_exit 2 cli display status extra
expect_exit 2 cli clipboard list extra
expect_exit 2 cli debug ipc list extra
expect_exit 2 cli audio devices-json
for topic in launcher clipboard cheatsheet alttab debug; do
  cli "$topic" | grep -F 'Usage:' >/dev/null
done
cli debug lock-preview | grep -F 'Usage:' >/dev/null
test ! -e "$COMMAND_TEST_CALLS"

export DESKTOP_SHELL_CONFIG="$default_config"
cli audio volume 35 | jq -e '.accepted and .target == "output" and .value == "35"' >/dev/null
cli audio mute toggle input | jq -e '.accepted and .target == "input" and .value == "toggle"' >/dev/null
cli dnd toggle | jq -e '.dnd' >/dev/null
diff -u <(printf '%s\n' audio/command audio/command notifications/toggleDnd) "$COMMAND_TEST_CALLS"

# shellcheck disable=SC2016 # Literal SSID, not shell syntax.
ssid='space " quotes; $(touch impossible) ☃'
cli wifi connect "$ssid" | jq -e --arg ssid "$ssid" '.ssid == $ssid' >/dev/null
cli media pause org.mpris.MediaPlayer2.demo | jq -e '.player == "org.mpris.MediaPlayer2.demo"' >/dev/null
cli status --json | jq -e '.service == "active" and .ready and .matches' >/dev/null
for failure in down absent malformed multiple scalar missing; do
  COMMAND_TEST_FAILURE="$failure" expect_exit 3 cli media status
done
COMMAND_TEST_FAILURE=error expect_exit 1 cli wifi on
COMMAND_TEST_FAILURE=absent cli center close
COMMAND_TEST_FAILURE=down expect_exit 1 cli calendar close
test "$(grep -cFx start "$COMMAND_TEST_CALLS")" = 0

# Only an absent shell is safe to start and retry. Never poll with a toggle.
: >"$COMMAND_TEST_CALLS"
cli launcher toggle
for failure in down timeout ambiguous; do
  COMMAND_TEST_FAILURE="$failure" expect_exit 1 cli launcher toggle
done
diff -u <(printf '%s\n' launcher/toggle launcher/toggle launcher/toggle launcher/toggle) "$COMMAND_TEST_CALLS"
: >"$COMMAND_TEST_CALLS"
COMMAND_TEST_FAILURE=cold cli launcher toggle
diff -u <(printf '%s\n' launcher/toggle start launcher/toggle) "$COMMAND_TEST_CALLS"
: >"$COMMAND_TEST_CALLS"
COMMAND_TEST_FAILURE=absent expect_exit 1 cli launcher toggle
diff -u <(printf '%s\n' launcher/toggle start launcher/toggle) "$COMMAND_TEST_CALLS"

# Validate wallpaper requests before IPC, and never persist previews.
export COMMAND_TEST_IMAGE="$command_test_root/test image.png"
touch "$COMMAND_TEST_IMAGE"
: >"$COMMAND_TEST_CALLS"
expect_exit 1 cli wallpaper preview "$command_test_root/missing.png"
test ! -s "$COMMAND_TEST_CALLS"
previous="$(cli wallpaper current)"
cli wallpaper preview "$COMMAND_TEST_IMAGE"
test "$(cli wallpaper current)" = "$previous"
cli wallpaper set "$COMMAND_TEST_IMAGE"
cli wallpaper reload
diff -u <(printf '%s\n' wallpaper/preview wallpaper/reload) "$COMMAND_TEST_CALLS"

# Reading a provider must not initialize storage for unrelated features.
printf 'not a directory' >"$command_test_root/blocked"
jq --arg directory "$command_test_root/blocked/wallpapers" '
  .wallpaper.directory = $directory |
  .bar.networkControls = [{id:"fixture", statusCommand:["printf", "%s\\n", "{\"active\":true}"], toggleCommand:["true"]}]
' "$DESKTOP_SHELL_CONFIG" >"$command_test_root/provider.json"
DESKTOP_SHELL_CONFIG="$command_test_root/provider.json" cli network-control list |
  jq -e '. == [{id:"fixture",label:"fixture",operations:["status","toggle"]}]' >/dev/null
DESKTOP_SHELL_CONFIG="$command_test_root/provider.json" \
  XDG_STATE_HOME="$command_test_root/unused-state" \
  XDG_RUNTIME_DIR="$command_test_root/blocked" \
  cli network-control status fixture | jq -e '.active' >/dev/null
test ! -e "$command_test_root/unused-state"
# A first-run wallpaper folder can be absent; listing it is an empty result.
jq --arg directory "$command_test_root/missing/wallpapers" '.wallpaper.directory = $directory' \
  "$DESKTOP_SHELL_CONFIG" >"$command_test_root/empty-wallpapers.json"
DESKTOP_SHELL_CONFIG="$command_test_root/empty-wallpapers.json" \
  cli wallpaper list | jq -e '. == []' >/dev/null
test ! -e "$command_test_root/missing"
# Only raster candidates should reach the picker's thumbnail and preview loaders.
wallpapers="$command_test_root/wallpapers"
mkdir -p "$wallpapers/nested"
touch "$wallpapers/art.svg" "$wallpapers/nested/art.SVG" "$wallpapers/nested/art.svgz" \
  "$wallpapers/nested/landscape.JPG" "$wallpapers/portrait.png"
jq --arg directory "$wallpapers" '.wallpaper.directory = $directory' \
  "$DESKTOP_SHELL_CONFIG" >"$command_test_root/mixed-wallpapers.json"
DESKTOP_SHELL_CONFIG="$command_test_root/mixed-wallpapers.json" \
  cli wallpaper list | jq -e 'map(.relativePath) == ["nested/landscape.JPG", "portrait.png"]' >/dev/null
printf 'Public CLI command contracts passed\n'
