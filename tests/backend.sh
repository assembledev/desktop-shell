#!/usr/bin/env bash

set -euo pipefail

source_root="${1:?source root is required}"
default_config="${2:?default config is required}"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT

export HOME="$test_root/home"
export XDG_CONFIG_HOME="$test_root/config"
export XDG_STATE_HOME="$test_root/state"
export XDG_RUNTIME_DIR="$test_root/runtime"
export HYPRLAND_INSTANCE_SIGNATURE=test WAYLAND_DISPLAY=wayland-test
export DESKTOP_SHELL_DEFAULT_CONFIG="$default_config"
export DESKTOP_SHELL_SYS_ROOT="$test_root/sys"
export DESKTOP_SHELL_PROC_ROOT="$test_root/proc"
export DESKTOP_SHELL_EXECUTABLE=desktop-shell
export DESKTOP_SHELL_QML="$source_root/src"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$DESKTOP_SHELL_SYS_ROOT/class/backlight" "$DESKTOP_SHELL_PROC_ROOT"
mkdir -p "$XDG_STATE_HOME/desktop-shell/preferences"
printf '1\n' >"$XDG_STATE_HOME/desktop-shell/preferences/dnd"
printf '1\n' >"$XDG_STATE_HOME/desktop-shell/preferences/focus"

provider_config="$test_root/provider-config.json"
jq \
  '.bar.networkControls = [{
    id: "demo",
    label: "Demo",
    icon: "",
    statusCommand: ["printf", "%s\\n", "{\"text\":\"Demo\",\"active\":true}"],
    toggleCommand: ["true"]
  }] |
  .launcher.profiles = {"test-profile": {
    label: "Test profile",
    icon: "applications-other",
    applications: [{id: "org.example.Demo.desktop", workspace: 2}]
  }} |
  .launcher.autoStartProfile = "test-profile"' \
  "$default_config" >"$provider_config"
export DESKTOP_SHELL_CONFIG="$provider_config"

# shellcheck source=../src/backend/lib/common.sh
source "$source_root/src/backend/lib/common.sh"
# shellcheck source=../src/backend/lib/network.sh
source "$source_root/src/backend/lib/network.sh"
# shellcheck source=../src/backend/lib/brightness.sh
source "$source_root/src/backend/lib/brightness.sh"
# shellcheck source=../src/backend/lib/bluetooth.sh
source "$source_root/src/backend/lib/bluetooth.sh"
# shellcheck source=../src/backend/lib/display.sh
source "$source_root/src/backend/lib/display.sh"

test "$(cat "$XDG_STATE_HOME/desktop-shell/preferences/dnd")" = 1
test "$(cat "$XDG_STATE_HOME/desktop-shell/preferences/focus")" = 1
write_preference focus 0
test "$(cat "$XDG_STATE_HOME/desktop-shell/preferences/focus")" = 0

# A rejected selection or a transient preview must leave the saved path alone.
(
  # shellcheck source=../src/backend/lib/wallpaper.sh
  source "$source_root/src/backend/lib/wallpaper.sh"
  wallpaper_calls="$test_root/wallpaper-calls"
  current_wallpaper_file="$test_root/current-wallpaper"
  login_wallpaper_sync=
  wallpaper_image="$test_root/image.jpg"
  desktop_shell_ipc_call() { printf '%s\n' "$@" >>"$wallpaper_calls"; }
  touch "$wallpaper_image"
  printf 'previous\n' >"$current_wallpaper_file"
  if (apply_wallpaper "$test_root/missing.jpg") 2>/dev/null; then
    printf 'missing wallpaper must fail\n' >&2
    exit 1
  fi
  preview_wallpaper "$wallpaper_image"
  test "$(cat "$current_wallpaper_file")" = previous
  test "$(cat "$wallpaper_calls")" = "$(printf '%s\n' wallpaper preview "$wallpaper_image")"
  apply_wallpaper "$wallpaper_image"
  test "$(cat "$current_wallpaper_file")" = "$wallpaper_image"
  reload_wallpaper
  test "$(tail -n 2 "$wallpaper_calls")" = $'wallpaper\nreload'

  # A failed or stalled optional greeter sync cannot undo a saved wallpaper or
  # turn the session selection into a failed command.
  login_wallpaper_sync="$test_root/wallpaper-sync"
  export wallpaper_sync_mode wallpaper_sync_finished="$test_root/sync-finished"
  printf '#!%s\n' "$(command -v bash)" >"$login_wallpaper_sync"
  cat >>"$login_wallpaper_sync" <<'SH'
if [ "$wallpaper_sync_mode" = slow ]; then
  sleep 30
  touch "$wallpaper_sync_finished"
else
  exit 1
fi
SH
  chmod +x "$login_wallpaper_sync"
  for wallpaper_sync_mode in failed slow; do
    apply_wallpaper "$wallpaper_image"
    test "$(cat "$current_wallpaper_file")" = "$wallpaper_image"
  done
  test ! -e "$wallpaper_sync_finished"
)

network_control_command demo status | jq -e '.text == "Demo" and .active == true' >/dev/null

# Provider commands are argv, including empty and multiline arguments.
argv_config="$test_root/argv-config.json"
jq '.bar.networkControls[0].statusCommand = ["printf", "<%s>", "first\nsecond", "", "last"]' \
  "$provider_config" >"$argv_config"
test "$(desktop_shell_config="$argv_config" network_control_command demo status)" = $'<first\nsecond><><last>'
# Invalid commands must fail before invoking even a valid prefix.
jq --arg path "$test_root/unexpected-command" \
  '.bar.networkControls[0].statusCommand = ["touch", $path, null]' \
  "$provider_config" >"$argv_config"
if desktop_shell_config="$argv_config" network_control_command demo status 2>/dev/null; then
  printf 'invalid provider argv must fail\n' >&2
  exit 1
fi
test ! -e "$test_root/unexpected-command"
network_control_command demo toggle

brightness_capabilities_json | jq -e '.supported == false and .backend == ""' >/dev/null

backlight="$DESKTOP_SHELL_SYS_ROOT/class/backlight/test-backlight"
mkdir -p "$backlight"
printf '50\n' >"$backlight/brightness"
printf '100\n' >"$backlight/max_brightness"
brightness_capabilities_json | jq -e '.supported and .backend == "backlight" and .writable and .percent == 50' >/dev/null
test "$(brightness_get)" = 50
(
  brightnessctl() { printf '%s\n' "$6" >"$backlight/brightness"; }
  brightness_set up
  test "$(brightness_get)" = 55
  brightness_set set 3
  brightness_set down
  test "$(brightness_get)" = 0
  test ! -e "$brightness_value_file"
  brightness_set set 50
)

# Both normal cancellation and owner destruction must stop a quiet monitor.
# Quickshell sends SIGKILL when it destroys a running Process during reload.
for signal in TERM KILL; do
  (
    monitor_dir="$test_root/backlight-monitor-$signal"
    mkdir -p "$monitor_dir/bin"
    mkfifo "$monitor_dir/feed"
    exec {monitor_feed}<>"$monitor_dir/feed"
    export DESKTOP_SHELL_TEST_MONITOR_DIR="$monitor_dir"
    printf '#!%s\n' "$(command -v bash)" >"$monitor_dir/bin/udevadm"
    cat >>"$monitor_dir/bin/udevadm" <<'MONITOR'
printf '%s\n' "$$" >"$DESKTOP_SHELL_TEST_MONITOR_DIR/pid"
trap 'exit 0' HUP INT TERM
while IFS= read -r _; do :; done <"$DESKTOP_SHELL_TEST_MONITOR_DIR/feed"
MONITOR
    chmod +x "$monitor_dir/bin/udevadm"
    watcher_pid=
    monitor_pid=
    stop_monitor_fixture() {
      trap - EXIT
      [ -z "$watcher_pid" ] || kill "$watcher_pid" 2>/dev/null || true
      [ -z "$monitor_pid" ] || kill "$monitor_pid" 2>/dev/null || true
      [ -z "$watcher_pid" ] || wait "$watcher_pid" 2>/dev/null || true
      exec {monitor_feed}>&-
    }
    trap stop_monitor_fixture EXIT
    PATH="$monitor_dir/bin:$PATH" bash -euo pipefail -c '
    source "$1/src/backend/lib/brightness.sh"
    brightness_get() { printf "50\n"; }
    brightness_watch_backlight
  ' bash "$source_root" >"$monitor_dir/output" &
    watcher_pid=$!
    for ((attempt = 0; attempt < 200; attempt++)); do
      [ ! -s "$monitor_dir/pid" ] || break
      sleep 0.01
    done
    test -s "$monitor_dir/pid"
    read -r monitor_pid <"$monitor_dir/pid"
    kill -"$signal" "$watcher_pid"
    wait "$watcher_pid" 2>/dev/null || true
    watcher_pid=
    for ((attempt = 0; attempt < 200; attempt++)); do
      if ! kill -0 "$monitor_pid" 2>/dev/null; then break; fi
      read -r _ _ monitor_state _ <"/proc/$monitor_pid/stat" || break
      [ "$monitor_state" != Z ] || break
      sleep 0.01
    done
    if kill -0 "$monitor_pid" 2>/dev/null && [ "${monitor_state:-}" != Z ]; then
      printf '%s stopped watcher left its monitor running\n' "$signal" >&2
      exit 1
    fi
    monitor_pid=
  )
done

# Cached DDC targets follow focus without rescanning an unchanged output.
(
  function [() {
    if [[ "$#" = 3 && "$1" = -c && "$2" = /dev/i2c-* ]]; then
      return 0
    fi
    command [ "$@"
  }
  brightness_ddc_detect_records() {
    printf 'scan\n' >>"$test_root/ddc-scans"
    printf '7\tcard0-DP-1\n9\tcard0-DP-2\n'
  }
  brightness_focused_output() { printf '%s\n' "$focused_output"; }
  focused_output=DP-1
  test "$(brightness_ddc_target_bus)" = 7
  focused_output=DP-2
  test "$(brightness_ddc_target_bus)" = 9
  test "$(brightness_ddc_target_bus)" = 9
  test "$(wc -l <"$test_root/ddc-scans")" -eq 2
  rm -f "$brightness_target_cache"
)

# DDC publishes its initial read before the UI starts watching the cache file.
(
  brightness_device_dir() { return 1; }
  brightness_ddc_target_bus() { printf '999\n'; }
  brightness_target_values() { printf 'ddc\t999\t40\t100\n'; }
  brightness_capabilities_json | jq -e --arg path "$brightness_value_file" \
    '.backend == "ddc" and .valuePath == $path' >/dev/null
  test "$(brightness_get)" = 40
  test "$(cat "$brightness_value_file")" = 40
)

test_bin="$test_root/bin"
hyprctl_args="$test_root/hyprctl-args"
hyprctl_eval="$test_root/hyprctl-eval"
monitors_json="$test_root/monitors.json"
mkdir -p "$test_bin"
printf '#!%s\nexit 1\n' "$(command -v bash)" >"$test_bin/quickshell"
printf '#!%s\nprintf \"%%s\\n\" \"$@\" >\"$DESKTOP_SHELL_TEST_HYPRCTL_ARGS\"\n' \
  "$(command -v bash)" >"$test_bin/hyprctl"
chmod +x "$test_bin/quickshell" "$test_bin/hyprctl"
export DESKTOP_SHELL_TEST_HYPRCTL_ARGS="$hyprctl_args"
export DESKTOP_SHELL_TEST_HYPRCTL_EVAL="$hyprctl_eval"
export DESKTOP_SHELL_TEST_MONITORS_JSON="$monitors_json"

# Help must not need configuration or backend initialization.
export DESKTOP_SHELL_TEST_REAL_JQ="$(command -v jq)"
export DESKTOP_SHELL_TEST_JQ_CALLS="$test_root/jq-calls"
printf '%s\n' \
  "#!$(command -v bash)" \
  'printf "call\n" >>"$DESKTOP_SHELL_TEST_JQ_CALLS"' \
  'exec "$DESKTOP_SHELL_TEST_REAL_JQ" "$@"' >"$test_bin/jq"
chmod +x "$test_bin/jq"
: >"$DESKTOP_SHELL_TEST_JQ_CALLS"
PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" help >/dev/null
jq_calls="$(wc -l <"$DESKTOP_SHELL_TEST_JQ_CALLS")"
if [ "$jq_calls" -ne 0 ]; then
  printf 'help invoked jq %s times; expected zero\n' "$jq_calls" >&2
  exit 1
fi
rm "$test_bin/jq"

# Config strings remain literal, including whitespace and shell syntax.
config_fixture="$test_root/config-fixture.json"
export DESKTOP_SHELL_TEST_LITERAL=$'quotes " \' `false` $(false) \\ tabs\tand\nnewlines\n'
jq --arg literal "$DESKTOP_SHELL_TEST_LITERAL" \
  '.output = $literal | .browserTabs.displayName = $literal |
   .integrations.recordingStateFile = "capture/state" | .bar.showVram = false |
   .lock.keyboardLayoutIndex = 0' \
  "$provider_config" >"$config_fixture"
DESKTOP_SHELL_CONFIG="$config_fixture" bash -eu -s -- "$source_root" <<'EOF'
source "$1/src/backend/lib/common.sh"
test "$DESKTOP_SHELL_OUTPUT" = "$DESKTOP_SHELL_TEST_LITERAL"
test "$DESKTOP_SHELL_BROWSER_NAME" = "$DESKTOP_SHELL_TEST_LITERAL"
test "$DESKTOP_SHELL_RECORDING_STATE" = "$XDG_RUNTIME_DIR/capture/state"
test "$DESKTOP_SHELL_BAR_SHOW_VRAM" = 0
test "$DESKTOP_SHELL_LOCK_KEYBOARD_INDEX" = 0
bash -eu -c 'test "$DESKTOP_SHELL_OUTPUT" = "$DESKTOP_SHELL_TEST_LITERAL"'
EOF

printf '{}\n' >"$config_fixture"
DESKTOP_SHELL_CONFIG="$config_fixture" bash -eu -s -- "$source_root" <<'EOF'
source "$1/src/backend/lib/common.sh"
jq -e --argjson items "$DESKTOP_SHELL_WORKSPACES_JSON" '.workspaces.items == $items' "$DESKTOP_SHELL_DEFAULT_CONFIG" >/dev/null
test "$DESKTOP_SHELL_KEYBOARD_LABELS_JSON" = '["EN"]'
jq -e --argjson theme "$DESKTOP_SHELL_THEME_JSON" '.theme == $theme' "$DESKTOP_SHELL_DEFAULT_CONFIG" >/dev/null
test "$DESKTOP_SHELL_BAR_COMPACT" = 0
test "$DESKTOP_SHELL_BAR_SHOW_VRAM" = 1
test "$DESKTOP_SHELL_OUTPUT" = ""
test "$DESKTOP_SHELL_LOCK_KEYBOARD_INDEX" = ""
test "$wallpaper_dir" = "$HOME/Wallpapers"
test "$default_wallpaper" = "$HOME/Wallpapers/wallpaper.jpg"
EOF

for invalid_json in '{' '[]' 'null' '' '{"output":"a\u0000b"}'; do
  printf '%s' "$invalid_json" >"$config_fixture"
  if DESKTOP_SHELL_CONFIG="$config_fixture" \
    bash "$source_root/src/backend/desktop-shell.sh" config show >/dev/null 2>&1; then
    printf 'backend must reject invalid configuration\n' >&2
    exit 1
  fi
done

# Service inspection and recovery must survive invalid config without setting
# up wallpaper, persistent state, or runtime device backends.
lifecycle_calls="$test_root/lifecycle-calls"
export DESKTOP_SHELL_TEST_LIFECYCLE_CALLS="$lifecycle_calls"
printf '#!%s\n' "$(command -v bash)" >"$test_bin/systemctl"
cat >>"$test_bin/systemctl" <<'SH'
printf '%s\n' "$*" >>"$DESKTOP_SHELL_TEST_LIFECYCLE_CALLS"
if [ "$DESKTOP_SHELL_TEST_SERVICE_INACTIVE" = 1 ]; then
  case "$*" in
    "--user --quiet is-active desktop-shell.service") exit 3 ;;
    "--user is-active desktop-shell.service")
      printf 'inactive\n'
      exit 3
      ;;
  esac
fi
SH
printf '#!%s\n' "$(command -v bash)" >"$test_bin/journalctl"
cat >>"$test_bin/journalctl" <<'SH'
printf '%s\n' "$*" >>"$DESKTOP_SHELL_TEST_LIFECYCLE_CALLS"
SH
chmod +x "$test_bin/systemctl" "$test_bin/journalctl"
lifecycle_cli() {
  HOME="$test_root/lifecycle-home" \
    XDG_CONFIG_HOME="$test_root/lifecycle-config" \
    XDG_STATE_HOME="$test_root/lifecycle-state" \
    XDG_RUNTIME_DIR="$test_root/lifecycle-runtime" \
    DESKTOP_SHELL_CONFIG="$config_fixture" \
    PATH="$test_bin:$PATH" \
    bash "$source_root/src/backend/desktop-shell.sh" "$@"
}
printf '#!%s\n' "$(command -v bash)" >"$test_bin/quickshell"
cat >>"$test_bin/quickshell" <<'SH'
case "$*" in
  *'call desktopShell ping')
    [ "${DESKTOP_SHELL_TEST_IPC_FAIL:-0}" = 0 ] || exit 1
    if [ "${DESKTOP_SHELL_TEST_IPC_HANG:-0}" = 1 ]; then sleep 10; fi
    printf '%s\n' "${DESKTOP_SHELL_TEST_PING:-true}"
    ;;
  *'call launcher browserStatus')
    if [ -n "${DESKTOP_SHELL_TEST_BROWSER_VIEW:-}" ]; then
      printf '%s\n' "$DESKTOP_SHELL_TEST_BROWSER_VIEW"
    else
      printf '%s\n' '{"ready":true,"enabled":false}'
    fi
    ;;
  *) exit 1 ;;
esac
SH
chmod +x "$test_bin/quickshell"
printf '{\n' >"$config_fixture"
lifecycle_cli status | grep -Fx 'desktop-shell.service: active' >/dev/null
for action in start stop restart logs; do lifecycle_cli "$action"; done
if lifecycle_cli doctor >"$test_root/doctor-output" 2>&1; then
  printf 'doctor must fail for invalid configuration\n' >&2
  exit 1
fi
grep -F 'config: invalid' "$test_root/doctor-output" >/dev/null
grep -Fx 'hyprland: reachable' "$test_root/doctor-output" >/dev/null
grep -Fx 'service: active' "$test_root/doctor-output" >/dev/null
printf '{"bar":{"compact":"false"}}\n' >"$config_fixture"
if lifecycle_cli doctor >"$test_root/doctor-output" 2>&1; then
  printf 'doctor must reject non-boolean configuration values\n' >&2
  exit 1
fi
grep -F 'config: invalid' "$test_root/doctor-output" >/dev/null
printf '{}\n' >"$config_fixture"
lifecycle_cli doctor >"$test_root/doctor-output"
grep -F 'config: ok' "$test_root/doctor-output" >/dev/null
grep -Fx 'shell-ipc: ready' "$test_root/doctor-output" >/dev/null
for failure in service ipc malformed-ping timeout; do
  export DESKTOP_SHELL_TEST_SERVICE_INACTIVE=0 DESKTOP_SHELL_TEST_IPC_FAIL=0 DESKTOP_SHELL_TEST_PING=true DESKTOP_SHELL_TEST_IPC_HANG=0
  case "$failure" in
    service) export DESKTOP_SHELL_TEST_SERVICE_INACTIVE=1 ;;
    ipc) export DESKTOP_SHELL_TEST_IPC_FAIL=1 ;;
    malformed-ping) export DESKTOP_SHELL_TEST_PING=not-json ;;
    timeout) export DESKTOP_SHELL_TEST_IPC_HANG=1 ;;
  esac
  if lifecycle_cli doctor >"$test_root/doctor-output"; then
    printf 'doctor must fail for %s\n' "$failure" >&2
    exit 1
  fi
done
unset DESKTOP_SHELL_TEST_IPC_FAIL DESKTOP_SHELL_TEST_PING DESKTOP_SHELL_TEST_IPC_HANG
export DESKTOP_SHELL_TEST_SERVICE_INACTIVE=0
inactive_status=0
DESKTOP_SHELL_TEST_SERVICE_INACTIVE=1 lifecycle_cli status >"$test_root/lifecycle-status" || inactive_status="$?"
test "$inactive_status" = 3
grep -Fx 'desktop-shell.service: inactive' "$test_root/lifecycle-status" >/dev/null
grep -Fx -- '--user start desktop-shell.service' "$lifecycle_calls" >/dev/null
grep -Fx -- '--user stop desktop-shell.service' "$lifecycle_calls" >/dev/null
grep -Fx -- '--user restart desktop-shell.service' "$lifecycle_calls" >/dev/null
grep -Fx -- '--user-unit desktop-shell.service --no-pager -n 200' "$lifecycle_calls" >/dev/null
test ! -e "$test_root/lifecycle-home"
test ! -e "$test_root/lifecycle-state"
test ! -e "$test_root/lifecycle-runtime"
# Browser diagnostics compare host, disk and launcher without displaying tab data.
printf '{"browserTabs":{"enable":true}}\n' >"$config_fixture"
printf '#!%s\n' "$(command -v bash)" >"$test_bin/browser-status"
cat >>"$test_bin/browser-status" <<'SH'
test "$1" = status
printf '%s\n' "$DESKTOP_SHELL_TEST_BROWSER_HOST"
SH
chmod +x "$test_bin/browser-status"
export DESKTOP_SHELL_BROWSER_BRIDGE="$test_bin/browser-status"
export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":true,"enabled":true,"connected":false}'
export DESKTOP_SHELL_TEST_BROWSER_HOST='{"connected":false,"snapshotPresent":false}'
lifecycle_cli doctor >"$test_root/doctor-output"
grep -F 'browser-tabs: disconnected' "$test_root/doctor-output" >/dev/null
test ! -e "$test_root/lifecycle-runtime"
for failure in stale unloaded malformed config-mismatch initial-snapshot; do
  export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":true,"enabled":true,"connected":false}'
  export DESKTOP_SHELL_TEST_BROWSER_HOST='{"connected":false,"snapshotPresent":false}'
  case "$failure" in
    initial-snapshot) export DESKTOP_SHELL_TEST_BROWSER_HOST='{"connected":true,"generatedAt":0}' ;;
    stale) export DESKTOP_SHELL_TEST_BROWSER_HOST='{"connected":false,"snapshotPresent":true}' ;;
    unloaded) export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":false,"enabled":true}' ;;
    malformed) export DESKTOP_SHELL_TEST_BROWSER_HOST='invalid-json' ;;
    config-mismatch) export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":true,"enabled":false}' ;;
  esac
  if lifecycle_cli doctor >"$test_root/doctor-output"; then
    printf 'doctor must fail for browser %s\n' "$failure" >&2
    exit 1
  fi
done
mkdir -p "$test_root/lifecycle-runtime/desktop-shell"
browser_snapshot="$test_root/lifecycle-runtime/desktop-shell/browser-tabs.json"
printf '%s\n' '{"version":1,"connected":true,"session":"test","generatedAt":123,"tabs":[{"title":"private-test-title"}]}' >"$browser_snapshot"
export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":true,"enabled":true,"connected":true,"session":"test","generatedAt":123}'
export DESKTOP_SHELL_TEST_BROWSER_HOST='{"ok":true,"version":1,"connected":true,"session":"test","generatedAt":123}'
lifecycle_cli doctor >"$test_root/doctor-output"
grep -F 'browser-tabs: ready' "$test_root/doctor-output" >/dev/null
! grep -F 'private-test-title' "$test_root/doctor-output"
for failure in missing invalid outdated-view; do
  case "$failure" in
    missing) mv "$browser_snapshot" "$browser_snapshot.saved" ;;
    invalid) printf '{' >"$browser_snapshot" ;;
    outdated-view)
      mv "$browser_snapshot.saved" "$browser_snapshot"
      export DESKTOP_SHELL_TEST_BROWSER_VIEW='{"ready":true,"enabled":true,"connected":true,"session":"old","generatedAt":123}'
      ;;
  esac
  if lifecycle_cli doctor >"$test_root/doctor-output"; then
    printf 'doctor must fail for browser %s\n' "$failure" >&2
    exit 1
  fi
done
unset DESKTOP_SHELL_TEST_BROWSER_VIEW DESKTOP_SHELL_TEST_BROWSER_HOST DESKTOP_SHELL_BROWSER_BRIDGE
printf '{}\n' >"$config_fixture"
rm "$test_bin/systemctl" "$test_bin/journalctl"

fast_ipc_args="$test_root/fast-ipc-args"
invalid_config="$test_root/invalid-config.json"
printf '{\n' >"$invalid_config"
printf '#!%s\nprintf "%%s\\n" "$@" >"$DESKTOP_SHELL_TEST_FAST_IPC_ARGS"\n' \
  "$(command -v bash)" >"$test_bin/quickshell"
chmod +x "$test_bin/quickshell"
DESKTOP_SHELL_TEST_FAST_IPC_ARGS="$fast_ipc_args" \
  DESKTOP_SHELL_CONFIG="$invalid_config" \
  DESKTOP_SHELL_DEFAULT_CONFIG="$invalid_config" \
  PATH="$test_bin:$PATH" \
  bash "$source_root/src/backend/desktop-shell.sh" launcher open
mapfile -t captured_fast_ipc_args <"$fast_ipc_args"
test "${captured_fast_ipc_args[0]}" = ipc
test "${captured_fast_ipc_args[3]}" = call
test "${captured_fast_ipc_args[4]}" = launcher
test "${captured_fast_ipc_args[5]}" = open

DESKTOP_SHELL_TEST_FAST_IPC_ARGS="$fast_ipc_args" \
  DESKTOP_SHELL_CONFIG="$invalid_config" \
  DESKTOP_SHELL_DEFAULT_CONFIG="$invalid_config" \
  PATH="$test_bin:$PATH" \
  bash "$source_root/src/backend/desktop-shell.sh" clipboard refresh
mapfile -t captured_fast_ipc_args <"$fast_ipc_args"
test "${captured_fast_ipc_args[0]}" = ipc
test "${captured_fast_ipc_args[3]}" = call
test "${captured_fast_ipc_args[4]}" = clipboardHistory
test "${captured_fast_ipc_args[5]}" = refresh

# Malformed arity is rejected before config loading or IPC dispatch.
rm -f "$fast_ipc_args"
for route in 'open extra' 'launcher toggle extra' 'ipc list extra' 'clipboard list-json extra' 'display status-json extra'; do
  read -ra args <<<"$route"
  for rejected_config in "$config_fixture" "$invalid_config"; do
    status=0
    DESKTOP_SHELL_TEST_FAST_IPC_ARGS="$fast_ipc_args" \
      DESKTOP_SHELL_CONFIG="$rejected_config" PATH="$test_bin:$PATH" \
      bash "$source_root/src/backend/desktop-shell.sh" "${args[@]}" >/dev/null 2>&1 || status="$?"
    test "$status" = 2
  done
done
test ! -e "$fast_ipc_args"

clipboard_list="$test_root/clipboard-list"
export DESKTOP_SHELL_TEST_CLIPBOARD_LIST="$clipboard_list"
printf '%s\n' \
  $'101\tText with <markup> and a tab\tinside' \
  $'102\t[[ binary data 12 KiB png 640x480 ]]' \
  'record-without-an-id' >"$clipboard_list"
printf '#!%s\n' "$(command -v bash)" >"$test_bin/cliphist"
cat >>"$test_bin/cliphist" <<'CLIPHIST'
case "$1" in
  list)
    case "${DESKTOP_SHELL_TEST_CLIPBOARD_LIST_STATUS:-}" in
      empty) printf 'opening db: please store something first\n' >&2; exit 1 ;;
      busy) printf 'opening db: timeout\n' >&2; exit 1 ;;
      *) cat "$DESKTOP_SHELL_TEST_CLIPBOARD_LIST" ;;
    esac
    ;;
  decode)
    [ "$#" -eq 2 ] && [ "$2" = 101 ] || exit 1
    printf 'clipboard fixture'
    ;;
  delete) cat >"$DESKTOP_SHELL_TEST_CLIPBOARD_DELETE" ;;
esac
CLIPHIST
printf '#!%s\n' "$(command -v bash)" >"$test_bin/wl-copy"
cat >>"$test_bin/wl-copy" <<'COPY'
cat >"$DESKTOP_SHELL_TEST_COPY_OUTPUT"
sleep 0.05
touch "$DESKTOP_SHELL_TEST_COPY_DONE"
exit "${DESKTOP_SHELL_TEST_COPY_STATUS:-0}"
COPY
printf '%s\n' \
  "#!$(command -v bash)" \
  'test "${19:-}" = "png:-[0]" || exit 1' \
  'cat' >"$test_bin/magick"
chmod +x "$test_bin/cliphist" "$test_bin/wl-copy" "$test_bin/magick"
clipboard_cli() {
  DESKTOP_SHELL_CONFIG="$invalid_config" DESKTOP_SHELL_DEFAULT_CONFIG="$invalid_config" \
    PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" clipboard "$@"
}
clipboard_cli list-json | jq -e '
  . == [
    {entryId:"101",label:"Text with <markup> and a tab\tinside",kind:"text",dimensions:"",size:"",image:false},
    {entryId:"102",label:"[[ binary data 12 KiB png 640x480 ]]",kind:"png",dimensions:"640x480",size:"12 KiB",image:true}
  ]
' >/dev/null
test "$(DESKTOP_SHELL_TEST_CLIPBOARD_LIST_STATUS=empty clipboard_cli list-json)" = '[]'
if DESKTOP_SHELL_TEST_CLIPBOARD_LIST_STATUS=busy clipboard_cli list-json 2>/dev/null; then
  printf 'clipboard list must report database errors\n' >&2
  exit 1
fi

export DESKTOP_SHELL_TEST_COPY_OUTPUT="$test_root/copied"
export DESKTOP_SHELL_TEST_COPY_DONE="$test_root/copy-done"
export DESKTOP_SHELL_TEST_CLIPBOARD_DELETE="$test_root/deleted"
clipboard_cli copy 101
test "$(cat "$DESKTOP_SHELL_TEST_COPY_OUTPUT")" = 'clipboard fixture'
test -f "$DESKTOP_SHELL_TEST_COPY_DONE"
test "$(clipboard_cli preview 101 png | base64 -d)" = 'clipboard fixture'
clipboard_cli delete 102
test "$(cat "$DESKTOP_SHELL_TEST_CLIPBOARD_DELETE")" = 102
rm "$DESKTOP_SHELL_TEST_COPY_DONE"
if clipboard_cli copy 999; then
  printf 'clipboard copy must propagate decode failure\n' >&2
  exit 1
fi
test ! -e "$DESKTOP_SHELL_TEST_COPY_DONE"
if DESKTOP_SHELL_TEST_COPY_STATUS=1 clipboard_cli copy 101; then
  printf 'clipboard copy must propagate writer failure\n' >&2
  exit 1
fi
test -z "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'desktop-shell-copy.*' -print)"

profile_ipc_args="$test_root/profile-ipc-args"
printf '#!%s\nif [ "${6:-}" = profileReady ]; then printf "true\\n"; else printf "%%s\\n" "$@" >"$DESKTOP_SHELL_TEST_PROFILE_IPC_ARGS"; fi\n' \
  "$(command -v bash)" >"$test_bin/quickshell"
chmod +x "$test_bin/quickshell"
DESKTOP_SHELL_TEST_PROFILE_IPC_ARGS="$profile_ipc_args" \
  PATH="$test_bin:$PATH" \
  bash "$source_root/src/backend/desktop-shell.sh" profile apply test-profile
mapfile -t captured_profile_ipc_args <"$profile_ipc_args"
test "${captured_profile_ipc_args[0]}" = ipc
test "${captured_profile_ipc_args[3]}" = call
test "${captured_profile_ipc_args[4]}" = launcher
test "${captured_profile_ipc_args[5]}" = applyProfile
test "${captured_profile_ipc_args[6]}" = test-profile
bash "$source_root/src/backend/desktop-shell.sh" profile list-json |
  jq -e '.["test-profile"] == {
    "label":"Test profile",
    "icon":"applications-other",
    "applications":[{"id":"org.example.Demo.desktop","workspace":2}]
  }' >/dev/null
if PATH="$test_bin:$PATH" \
  bash "$source_root/src/backend/desktop-shell.sh" profile apply missing >/dev/null 2>&1; then
  exit 1
fi

printf '#!%s\nprintf "%%s\\n" "$@" >"$DESKTOP_SHELL_TEST_HYPRCTL_ARGS"\n' \
  "$(command -v bash)" >"$test_bin/hyprctl"
chmod +x "$test_bin/hyprctl"

printf '#!%s\nprintf "true\\n"\n' "$(command -v bash)" >"$test_bin/quickshell"
chmod +x "$test_bin/quickshell"
DESKTOP_SHELL_CONFIG="$invalid_config" \
  DESKTOP_SHELL_DEFAULT_CONFIG="$invalid_config" \
  PATH="$test_bin:$PATH" \
  bash "$source_root/src/backend/desktop-shell.sh" wait-ready

fast_brightness="$({
  DESKTOP_SHELL_CONFIG="$invalid_config" \
    DESKTOP_SHELL_DEFAULT_CONFIG="$invalid_config" \
    bash "$source_root/src/backend/desktop-shell.sh" brightness get
})"
test "$fast_brightness" = 50

printf '#!%s\nexit 1\n' "$(command -v bash)" >"$test_bin/quickshell"
chmod +x "$test_bin/quickshell"

# Adapter polling parses one response, preserving aliases and absent adapters.
bluetoothctl() {
  test "$1" = show || return 1
  printf '%s\n' 'Controller AA:BB:CC:DD:EE:FF Test [default]' \
    $'\tPowered: yes' $'\tDiscoverable: no' $'\tPairable: yes' \
    $'\tDiscovering: no' $'\tAlias: Desk: "Radio"' $'\tAlias: Ignore duplicate'
}
bluetooth_status_json | jq -e '. == {
  available: true, enabled: true, discoverable: false, pairable: true,
  discovering: false, controller: "AA:BB:CC:DD:EE:FF", alias: "Desk: \"Radio\""
}' >/dev/null
bluetoothctl() {
  printf 'No default controller available\n'
  return 1
}
bluetooth_status_json | jq -e '. == {
  available: false, enabled: false, discoverable: false, pairable: false,
  discovering: false, controller: "", alias: ""
}' >/dev/null
unset -f bluetoothctl

# Parse each complete device response once, retaining aliases, missing values,
# decimal/hex measurements, ordering, and discovery-list deduplication.
bluetoothctl() {
  case "$1 ${2:-}" in
    devices*)
      printf '%s\n' 'Device AA:BB:CC:DD:EE:01 One' 'Device AA:BB:CC:DD:EE:02 Two' 'Device AA:BB:CC:DD:EE:03 Three' 'Device AA:BB:CC:DD:EE:04 Gone'
      ;;
    'info AA:BB:CC:DD:EE:01')
      printf '%s\n' 'Device AA:BB:CC:DD:EE:01' $'\tAlias: Headset: "Office"' $'\tName: Ignored' $'\tIcon: audio-headset' $'\tPaired: yes' $'\tTrusted: yes' $'\tConnected: yes' $'\tRSSI: 0xffffffc4 (-60)' $'\tBattery Percentage: 0x4b (75)'
      ;;
    'info AA:BB:CC:DD:EE:02')
      printf '%s\n' $'\tName: Keyboard' $'\tPaired: yes' $'\tRSSI: -110'
      ;;
    'info AA:BB:CC:DD:EE:03')
      printf '%s\n' $'\tConnected: no' $'\tRSSI: -30' $'\tBattery Percentage: 90'
      ;;
    *) return 0 ;;
  esac
}
bluetooth_devices_json | jq -e '
  length == 3 and
  .[0] == {address: "AA:BB:CC:DD:EE:01", name: "Headset: \"Office\"", icon: "audio-headset", paired: true, trusted: true, connected: true, rssi: -60, signal: 80, battery: 75} and
  .[1].name == "Keyboard" and .[1].signal == 0 and .[1].battery == null and
  .[2].name == "AA:BB:CC:DD:EE:03" and .[2].signal == 100 and .[2].battery == 90
' >/dev/null
unset -f bluetoothctl

bluetoothctl_args="$test_root/bluetoothctl-args"
printf '#!%s\nprintf \"%%s\\n\" \"$*\" >>\"$DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS\"\n' \
  "$(command -v bash)" >"$test_bin/bluetoothctl"
chmod +x "$test_bin/bluetoothctl"
export DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS="$bluetoothctl_args"
PATH="$test_bin:$PATH" bluetooth_private_mode
mapfile -t captured_bluetoothctl_args <"$bluetoothctl_args"
test "${captured_bluetoothctl_args[0]}" = "discoverable off"
test "${captured_bluetoothctl_args[1]}" = "pairable off"

bluetooth_power_args="$test_root/bluetooth-power-args"
export DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS="$bluetooth_power_args"
{
  printf '#!%s\n' "$(command -v bash)"
  cat <<'EOF'
printf 'rfkill %s\n' "$*" >>"$DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS"
if [ "$1" = --noheadings ]; then
  printf '1\n'
fi
EOF
} >"$test_bin/rfkill"
chmod +x "$test_bin/rfkill"
# Unblocking may already have started BlueZ's asynchronous power-on.
# A second power request while off-enabling fails with org.bluez.Error.Busy.
cat >>"$test_bin/bluetoothctl" <<'EOF'
case "$*" in
  show)
    state="$POWER_STATE"
    if [ "$state" = off-enabling ] && [ "$(grep -c '^show$' "$DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS")" -gt 1 ]; then
      state=on
    fi
    printf '\tPowerState: %s\n' "$state"
    ;;
  'power on')
    if [ "$POWER_STATE" = off-enabling ]; then
      echo org.bluez.Error.Busy >&2
      exit 1
    fi
    ;;
esac
EOF
PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth off
POWER_STATE=off-enabling PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth on
diff -u <(printf '%s\n' \
  'discoverable off' 'pairable off' 'rfkill --noheadings --output ID list bluetooth' 'rfkill block bluetooth' \
  'rfkill --noheadings --output ID list bluetooth' 'rfkill unblock bluetooth' 'show' 'show' 'discoverable off' 'pairable off') \
  "$bluetooth_power_args"

# An unblocked adapter with automatic power-on disabled still needs a request.
: >"$bluetooth_power_args"
POWER_STATE=off PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth on
diff -u <(printf '%s\n' 'rfkill --noheadings --output ID list bluetooth' 'rfkill unblock bluetooth' \
  'show' 'power on' 'discoverable off' 'pairable off') "$bluetooth_power_args"

printf '#!%s\nexit 0\n' "$(command -v bash)" >"$test_bin/rfkill"
: >"$bluetooth_power_args"
PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth off
diff -u <(printf '%s\n' 'discoverable off' 'pairable off' 'power off') "$bluetooth_power_args"
export DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS="$bluetoothctl_args"

: >"$bluetoothctl_args"
test "$(printf 'close\n' | PATH="$test_bin:$PATH" bluetooth_pairing_session)" = ready
mapfile -t captured_bluetoothctl_args <"$bluetoothctl_args"
test "${captured_bluetoothctl_args[0]}" = "pairable on"
test "${captured_bluetoothctl_args[1]}" = "discoverable on"
test "${captured_bluetoothctl_args[2]}" = "discoverable off"
test "${captured_bluetoothctl_args[3]}" = "pairable off"

# Pair may already have connected the device. Preserve partial success when
# the follow-up connection or trust operation fails.
printf '#!%s\n' "$(command -v bash)" >"$test_bin/bluetoothctl"
cat >>"$test_bin/bluetoothctl" <<'SH'
printf '%s\n' "$*" >>"$DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS"
if [ "$1" = info ]; then printf '  Connected: %s\n' "$CONNECTED"; fi
if [ "$1" = "$FAIL_STAGE" ]; then exit 1; fi
SH
address=00:11:22:33:44:55
check_pair() {
  local result=0
  : >"$bluetoothctl_args"
  CONNECTED="$1" FAIL_STAGE="$2" PATH="$test_bin:$PATH" \
    bash "$source_root/src/backend/desktop-shell.sh" bluetooth pair "$address" || result=$?
  test "$result" = "$3"
  test "$(awk '{print $1}' "$bluetoothctl_args" | paste -sd ' ')" = "$4"
}
check_pair yes connect 0 "pair trust info"
check_pair no none 0 "pair trust info connect"
check_pair no connect 3 "pair trust info connect"
check_pair no trust 4 "pair trust"
check_pair no pair 1 "pair"

printf '#!%s\nprintf "%%s\\n" "$@"\n' "$(command -v bash)" >"$test_bin/nmcli"
chmod +x "$test_bin/nmcli"
diff -u <(printf '%s\n' --wait 4 device wifi rescan ifname wlan0) \
  <(PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" network rescan wlan0)

# Cleanup must attempt both operations even under the command router's set -e.
: >"$bluetoothctl_args"
printf '#!%s\nprintf "%%s\\n" "$*" >>"$DESKTOP_SHELL_TEST_BLUETOOTHCTL_ARGS"\n[[ "$*" != "discoverable off" ]]\n' \
  "$(command -v bash)" >"$test_bin/bluetoothctl"
if printf 'close\n' | PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth session >/dev/null 2>&1; then
  exit 1
fi
test "$(tail -n 2 "$bluetoothctl_args")" = $'discoverable off\npairable off'

printf '#!%s\ntest "$1" = show || exit 1\nprintf "Powered: no\\n"\n' \
  "$(command -v bash)" >"$test_bin/bluetoothctl"
PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" bluetooth session-close

printf '#!%s\nprintf "Failed to set discoverable off: org.bluez.Error.Busy\\n"\nexit 1\n' \
  "$(command -v bash)" >"$test_bin/bluetoothctl"
if bluetooth_error="$(PATH="$test_bin:$PATH" bluetooth_set_adapter_property discoverable off 2>&1)"; then
  printf 'Rejected Bluetooth property change unexpectedly succeeded\n' >&2
  exit 1
fi
[[ "$bluetooth_error" == *org.bluez.Error.Busy* ]]

PATH="$test_bin:$PATH" bash "$source_root/src/backend/desktop-shell.sh" direction l
mapfile -t captured_hyprctl_args <"$hyprctl_args"
test "${captured_hyprctl_args[0]}" = dispatch
test "${captured_hyprctl_args[1]}" = 'hl.dsp.focus({ direction = "l" })'

printf '%s\n' \
  "#!$(command -v bash)" \
  'printf "%s\n" "$@" >"$DESKTOP_SHELL_TEST_HYPRCTL_ARGS"' \
  'case "${1:-}" in' \
  '  monitors) cat "$DESKTOP_SHELL_TEST_MONITORS_JSON" ;;' \
  '  eval) printf "%s\n" "${2:-}" >"$DESKTOP_SHELL_TEST_HYPRCTL_EVAL"; printf "ok\n" ;;' \
  '  reload) printf "reload\n" >"$DESKTOP_SHELL_TEST_HYPRCTL_EVAL" ;;' \
  'esac' >"$test_bin/hyprctl"
chmod +x "$test_bin/hyprctl"

jq -n '
  [
    {
      id: 0,
      name: "eDP-1",
      description: "Laptop Panel",
      make: "Panel Corp",
      model: "Internal",
      serial: "",
      width: 2880,
      height: 1800,
      refreshRate: 120,
      x: 0,
      y: 0,
      scale: 2,
      focused: true,
      disabled: false,
      mirrorOf: "none",
      availableModes: ["2880x1800@120.00Hz", "2880x1800@60.00Hz"]
    },
    {
      id: 1,
      name: "DP-5",
      description: "Acer X34 ABC",
      make: "Acer",
      model: "X34",
      serial: "ABC",
      width: 3440,
      height: 1440,
      refreshRate: 240,
      transform: 1,
      x: 1440,
      y: 0,
      scale: 1.25,
      focused: false,
      disabled: false,
      mirrorOf: "none",
      availableModes: ["3440x1440@240.00Hz", "1920x1080@144.00Hz", "1920x1080@60.00Hz"]
    }
  ]
' >"$monitors_json"

display_snapshot="$(PATH="$test_bin:$PATH" display_snapshot_json)"
jq -e '
  .activeCount == 2 and
  .internalCount == 1 and
  .externalCount == 1 and
  .outputs[0].identity == "description:Laptop Panel" and
  .outputs[1].identity == "edid:Acer|X34|ABC" and
  .outputs[1].mode == "3440x1440@240.00" and .outputs[1].transform == 1
' <<<"$display_snapshot" >/dev/null

PATH="$test_bin:$PATH" display_status_json | jq -e '
  .profileAvailable == false and .pending == null and
  (has("startupLayout") | not) and
  (.outputs | length) == 2
' >/dev/null

test ! -e "$display_profiles_file"
mkdir -p "$display_state_dir"
for invalid in 'broken' '{"version":2,"profiles":[{}]}'; do
  printf '%s\n' "$invalid" >"$display_profiles_file"
  if PATH="$test_bin:$PATH" display_status_json >/dev/null 2>&1; then exit 1; fi
  if PATH="$test_bin:$PATH" display_restore_profile >/dev/null 2>&1; then exit 1; fi
  test "$(cat "$display_profiles_file")" = "$invalid"
done
rm "$display_profiles_file"

duplicate_layout="$(
  display_layout_from_request "$display_snapshot" '{"preset":"duplicate","primary":"eDP-1"}'
)"
jq -e '
  .primary == "eDP-1" and
  all(.outputs[]; .enabled and .position == "0x0") and
  (.outputs[0] | .mode == "2880x1800@120.00" and .scale == 2 and .mirror == "") and
  (.outputs[1] | .mode == "3440x1440@240.00" and .scale == 1.25 and .mirror == "eDP-1")
' <<<"$duplicate_layout" >/dev/null

# Wake a disabled mirror while keeping the selected source's current mode,
# even when the displays also advertise a shared lower resolution.
wake_snapshot="$(jq '
  .outputs[0] |= (.enabled = false | .width = 0 | .height = 0 | .availableModes += ["1920x1080@60.00"]) |
  .outputs[1] |= (.refreshRate = 120 | .mode = "3440x1440@120.00" | .availableModes += [.mode])
' <<<"$display_snapshot")"
display_layout_from_request "$wake_snapshot" '{"preset":"duplicate","primary":"DP-5"}' |
  jq -e '(.outputs[0] | .enabled and .mode == "2880x1800@120.00" and .mirror == "DP-5") and
    (.outputs[1] | .mode == "3440x1440@120.00" and .mirror == "")' >/dev/null

# Hyprland can run a custom resolution or refresh absent from its advertised modes.
jq '.[0].availableModes = ["1280x720@60.00Hz"] | .[1].refreshRate = 100' \
  "$monitors_json" >"$test_root/custom-modes.json"
unlisted_snapshot="$(DESKTOP_SHELL_TEST_MONITORS_JSON="$test_root/custom-modes.json" PATH="$test_bin:$PATH" display_snapshot_json)"
display_layout_from_request "$unlisted_snapshot" '{"preset":"duplicate"}' |
  jq -e '.outputs[0].mode == "2880x1800@120" and .outputs[1].mode == "3440x1440@100"' >/dev/null
if display_layout_from_request "$unlisted_snapshot" \
  '{"preset":"custom","changes":{"eDP-1":{"mode":"800x600@60"}}}' >/dev/null 2>&1; then
  printf 'a newly requested unlisted mode must be rejected\n' >&2
  exit 1
fi

# Editing duplicated outputs must retain their mirror relationship.
duplicate_snapshot="$(jq -nc --argjson snapshot "$display_snapshot" --argjson layout "$duplicate_layout" '
  $snapshot | .outputs |= map(. as $output | . + ($layout.outputs[] | select(.name == $output.name)))
')"
display_layout_from_request "$duplicate_snapshot" \
  '{"preset":"custom","changes":{"eDP-1":{"scale":1.5},"DP-5":{"mode":"1920x1080@60.00","scale":1.5}}}' |
  jq -e '.outputs[0].scale == 1.5 and .outputs[1].scale == 1.5 and
    .outputs[1].mode == "1920x1080@60.00" and .outputs[1].mirror == "eDP-1"' >/dev/null

internal_layout="$(
  display_layout_from_request "$display_snapshot" '{"preset":"internal","primary":"DP-5"}'
)"
jq -e '
  .primary == "eDP-1" and
  ([.outputs[] | select(.name == "eDP-1")][0].enabled == true) and
  ([.outputs[] | select(.name == "DP-5")][0].enabled == false)
' <<<"$internal_layout" >/dev/null

if display_layout_from_request "$display_snapshot" \
  '{"preset":"custom","primary":"eDP-1","changes":{"eDP-1":{"scale":9}}}' >/dev/null 2>&1; then
  exit 1
fi

arranged_layout="$(
  display_layout_from_request "$display_snapshot" \
    '{"preset":"custom","primary":"DP-5","changes":{"eDP-1":{"position":"2752x0"},"DP-5":{"position":"0x180"}}}'
)"
jq -e '
  .primary == "DP-5" and
  ([.outputs[] | select(.name == "eDP-1")][0].position == "2752x0") and
  ([.outputs[] | select(.name == "DP-5")][0].position == "0x180")
' <<<"$arranged_layout" >/dev/null

if display_layout_from_request "$display_snapshot" \
  '{"preset":"custom","changes":{"eDP-1":{"position":"somewhere"}}}' >/dev/null 2>&1; then
  exit 1
fi

# Rotated external output is 1152 x 2752 logical pixels. Each alignment must
# reach the backend as a distinct exact position while keeping a shared edge.
for aligned_y in 0 926 1852; do
  request="$(jq -nc --arg position "1152x$aligned_y" '{preset:"custom", changes:{"eDP-1":{position:$position},"DP-5":{position:"0x0"}}}')"
  display_layout_from_request "$display_snapshot" "$request" |
    jq -e --arg position "1152x$aligned_y" '.outputs[0].position == $position and .outputs[1].transform == 1' >/dev/null
done
if display_layout_from_request "$display_snapshot" \
  '{"preset":"custom","changes":{"eDP-1":{"position":"0x0"},"DP-5":{"position":"0x0"}}}' >/dev/null 2>&1; then
  printf 'overlapping extended displays must be rejected\n' >&2
  exit 1
fi
display_layout_from_request "$display_snapshot" \
  '{"preset":"custom","changes":{"eDP-1":{"position":"-1440x0"},"DP-5":{"position":"0x0"}}}' |
  jq -e '.outputs[0].position == "-1440x0"' >/dev/null

# Profiles from before rotation was recorded inherit the current output transform.
legacy_profile="$(display_profile_from_layout "$arranged_layout" | jq 'del(.outputs[].transform)')"
display_layout_from_profile "$display_snapshot" "$legacy_profile" |
  jq -e '.outputs[1].transform == 1' >/dev/null

systemd_run_args="$test_root/systemd-run-args"
printf '#!%s\nprintf "%%s\\n" "$@" >"$DESKTOP_SHELL_TEST_SYSTEMD_RUN_ARGS"\n' \
  "$(command -v bash)" >"$test_bin/systemd-run"
printf '#!%s\nexit 0\n' "$(command -v bash)" >"$test_bin/systemctl"
chmod +x "$test_bin/systemd-run" "$test_bin/systemctl"
export DESKTOP_SHELL_TEST_SYSTEMD_RUN_ARGS="$systemd_run_args"

apply_result="$(
  PATH="$test_bin:$PATH" display_apply_request '{"preset":"duplicate","primary":"eDP-1"}'
)"
display_token="$(jq -r '.token' <<<"$apply_result")"
test -n "$display_token"
test -r "$display_pending_file"
grep -F 'hl.monitor({ output = "DP-5"' "$hyprctl_eval" >/dev/null
grep -F 'mirror = "eDP-1"' "$hyprctl_eval" >/dev/null
grep -F 'transform = 1' "$hyprctl_eval" >/dev/null
grep -F -- '--on-active=20s' "$systemd_run_args" >/dev/null

# The mock compositor has not applied the request yet.
if PATH="$test_bin:$PATH" display_keep "$display_token" 2>"$test_root/display-error"; then exit 1; fi
grep -F 'display settings did not take effect' "$test_root/display-error" >/dev/null
test -r "$display_pending_file"
test ! -e "$display_profiles_file"
cp "$monitors_json" "$test_root/extended.json"
jq '.[1] |= (.mirrorOf = 0 | .x = 0)' "$test_root/extended.json" >"$monitors_json"
# A profile written by another version during the test must survive confirmation.
printf '%s\n' '{"version":2,"profiles":[]}' >"$display_profiles_file"
if PATH="$test_bin:$PATH" display_keep "$display_token" 2>"$test_root/display-error"; then exit 1; fi
test -r "$display_pending_file"
test "$(cat "$display_profiles_file")" = '{"version":2,"profiles":[]}'
rm "$display_profiles_file"

PATH="$test_bin:$PATH" display_keep "$display_token"
test ! -e "$display_pending_file"
jq -e '(.profiles | length == 1) and .profiles[0].outputs[1].transform == 1' "$display_profiles_file" >/dev/null

cp "$test_root/extended.json" "$monitors_json"
apply_result="$(PATH="$test_bin:$PATH" display_apply_request '{"preset":"custom","changes":{"eDP-1":{"scale":2.5}}}')"
display_token="$(jq -r '.token' <<<"$apply_result")"
if PATH="$test_bin:$PATH" display_keep "$display_token" 2>"$test_root/display-error"; then exit 1; fi
grep -F 'did not take effect on eDP-1' "$test_root/display-error" >/dev/null
test -r "$display_pending_file"
PATH="$test_bin:$PATH" display_rollback "$display_token"

# A topology change during confirmation must not replace a valid saved profile
# or discard the pending rollback. Cover both removal and addition of an output.
cp "$monitors_json" "$test_root/connected-monitors.json"
cp "$display_profiles_file" "$test_root/saved-profiles.json"

# A Keep request arriving after the deadline loses even if the timer is pending.
apply_result="$(PATH="$test_bin:$PATH" display_apply_request '{"preset":"extend","primary":"eDP-1"}')"
display_token="$(jq -r '.token' <<<"$apply_result")"
jq --argjson now "$(date +%s)" '.deadline = $now - 1' "$display_pending_file" >"$display_pending_file.next"
mv "$display_pending_file.next" "$display_pending_file"
if PATH="$test_bin:$PATH" display_keep "$display_token" 2>"$test_root/display-error"; then
  printf 'confirmation must fail after the deadline\n' >&2
  exit 1
fi
grep -Fx 'desktop-shell: display confirmation expired' "$test_root/display-error" >/dev/null
cmp "$display_profiles_file" "$test_root/saved-profiles.json"
test -r "$display_pending_file"
PATH="$test_bin:$PATH" display_rollback "$display_token"
grep -Fx -- '--timer-property=AccuracySec=1s' "$systemd_run_args" >/dev/null

for topology_change in unplug plug; do
  apply_result="$(PATH="$test_bin:$PATH" display_apply_request '{"preset":"extend","primary":"eDP-1"}')"
  display_token="$(jq -r '.token' <<<"$apply_result")"
  if [ "$topology_change" = unplug ]; then
    jq '.[0:1]' "$test_root/connected-monitors.json" >"$monitors_json"
  else
    jq '. + [.[1] | .id = 2 | .name = "DP-7" | .serial = "OTHER"]' \
      "$test_root/connected-monitors.json" >"$monitors_json"
  fi
  if PATH="$test_bin:$PATH" display_keep "$display_token" 2>"$test_root/display-error"; then
    printf 'confirmation must fail when connected displays change\n' >&2
    exit 1
  fi
  grep -F 'connected displays changed' "$test_root/display-error" >/dev/null
  cmp "$display_profiles_file" "$test_root/saved-profiles.json"
  test -r "$display_pending_file"
  cp "$test_root/connected-monitors.json" "$monitors_json"
  PATH="$test_bin:$PATH" display_rollback "$display_token"
done

jq 'map(if .name == "DP-5" then .name = "DP-6" else . end)' "$monitors_json" >"$monitors_json.next"
mv "$monitors_json.next" "$monitors_json"
PATH="$test_bin:$PATH" display_restore_profile
grep -F 'hl.monitor({ output = "DP-6"' "$hyprctl_eval" >/dev/null
grep -F 'mirror = "eDP-1"' "$hyprctl_eval" >/dev/null
grep -F 'transform = 1' "$hyprctl_eval" >/dev/null

apply_result="$(
  PATH="$test_bin:$PATH" display_apply_request '{"preset":"external","primary":"DP-6"}'
)"
display_token="$(jq -r '.token' <<<"$apply_result")"
PATH="$test_bin:$PATH" display_rollback "$display_token"
test ! -e "$display_pending_file"
grep -F 'transform = 1' "$hyprctl_eval" >/dev/null

apply_result="$(
  PATH="$test_bin:$PATH" display_apply_request '{"preset":"external","primary":"DP-6"}'
)"
display_token="$(jq -r '.token' <<<"$apply_result")"
jq '.deadline = 0' "$display_pending_file" >"$display_pending_file.next"
mv "$display_pending_file.next" "$display_pending_file"
PATH="$test_bin:$PATH" display_restore_profile
test ! -e "$display_pending_file"

jq '.profiles += [{"topology":"another-display-set","primaryIdentity":"","outputs":[]}]' \
  "$display_profiles_file" >"$display_profiles_file.next"
mv "$display_profiles_file.next" "$display_profiles_file"
PATH="$test_bin:$PATH" display_reset
jq -e '.profiles == [{"topology":"another-display-set","primaryIdentity":"","outputs":[]}]' \
  "$display_profiles_file" >/dev/null
grep -Fx reload "$hyprctl_eval" >/dev/null

# Exercise telemetry arithmetic and ensure polling does not query sleeping GPUs.
bash "$source_root/tests/system-status.sh" "$source_root"
bash "$source_root/tests/telemetry.sh" "$source_root"
bash "$source_root/tests/session.sh" "$source_root"

bash "$source_root/tests/commands.sh" "$source_root" "$2"

bash "$source_root/tests/network.sh" "$source_root"
bash "$source_root/tests/network-controls.sh" "$source_root"

bash "$source_root/tests/tailscale.sh" "$source_root"

bash "$source_root/tests/hypr-environment.sh" "$source_root"

bash "$source_root/tests/config-booleans.sh" "$source_root"
