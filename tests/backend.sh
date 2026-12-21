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
export DESKTOP_SHELL_QML="$source_root/src"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$DESKTOP_SHELL_SYS_ROOT" "$DESKTOP_SHELL_PROC_ROOT"
mkdir -p "$XDG_STATE_HOME/desktop-shell/preferences"
printf '1\n' >"$XDG_STATE_HOME/desktop-shell/preferences/dnd"
printf '1\n' >"$XDG_STATE_HOME/desktop-shell/preferences/focus"

profile_config="$test_root/profile-config.json"
jq \
  '.launcher.profiles = {"test-profile": {
    label: "Test profile",
    icon: "applications-other",
    applications: [{id: "org.example.Demo.desktop", workspace: 2}]
  }} |
  .launcher.autoStartProfile = "test-profile"' \
  "$default_config" >"$profile_config"
export DESKTOP_SHELL_CONFIG="$profile_config"

# A rejected selection or a transient preview must leave the saved path alone.
(
  # shellcheck source=../src/backend/lib/wallpaper.sh
  source "$source_root/src/backend/lib/wallpaper.sh"
  wallpaper_state_dir="$test_root"
  wallpaper_calls="$test_root/wallpaper-calls"
  current_wallpaper_file="$test_root/current-wallpaper"
  login_wallpaper_sync=
  wallpaper_image="$test_root/image.jpg"
  action_call() { printf '%s\n' "$@" >>"$wallpaper_calls"; }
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

test_bin="$test_root/bin"
hyprctl_args="$test_root/hyprctl-args"
mkdir -p "$test_bin"
printf '#!%s\nprintf \"%%s\\n\" \"$@\" >\"$DESKTOP_SHELL_TEST_HYPRCTL_ARGS\"\n' \
  "$(command -v bash)" >"$test_bin/hyprctl"
chmod +x "$test_bin/hyprctl"
export DESKTOP_SHELL_TEST_HYPRCTL_ARGS="$hyprctl_args"

config_fixture="$test_root/config-fixture.json"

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
    "$DESKTOP_SHELL_EXECUTABLE" "$@"
}
printf '#!%s\n' "$(command -v bash)" >"$test_bin/quickshell"
cat >>"$test_bin/quickshell" <<'SH'
case "$*" in
  *'call launcher open') exit 0 ;;
  *'call launcher applyProfile test-profile') echo true ;;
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
lifecycle_cli launcher open
lifecycle_cli internal wait-ready
lifecycle_cli status | grep -Fx 'desktop-shell.service: active' >/dev/null
for action in start stop restart logs; do lifecycle_cli "$action"; done
if lifecycle_cli doctor >"$test_root/doctor-output" 2>&1; then
  printf 'doctor must fail for invalid configuration\n' >&2
  exit 1
fi
grep -F 'config: invalid' "$test_root/doctor-output" >/dev/null
grep -Fx 'hyprland: reachable' "$test_root/doctor-output" >/dev/null
grep -Fx 'service: active' "$test_root/doctor-output" >/dev/null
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
printf '{\n' >"$config_fixture"
rm "$test_bin/systemctl" "$test_bin/journalctl"

printf '#!%s\n' "$(command -v bash)" >"$test_bin/cliphist"
cat >>"$test_bin/cliphist" <<'CLIPHIST'
case "$1" in
  list)
    printf 'opening db: %s\n' "$DESKTOP_SHELL_TEST_CLIPBOARD_ERROR" >&2
    exit 1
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
  DESKTOP_SHELL_CONFIG="$config_fixture" PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" clipboard "$@"
}
test "$(DESKTOP_SHELL_TEST_CLIPBOARD_ERROR='please store something first' clipboard_cli list)" = '[]'
if DESKTOP_SHELL_TEST_CLIPBOARD_ERROR=timeout clipboard_cli list 2>/dev/null; then
  printf 'clipboard list must report database errors\n' >&2
  exit 1
fi

export DESKTOP_SHELL_TEST_COPY_OUTPUT="$test_root/copied"
export DESKTOP_SHELL_TEST_COPY_DONE="$test_root/copy-done"
export DESKTOP_SHELL_TEST_CLIPBOARD_DELETE="$test_root/deleted"
clipboard_cli copy 101
test "$(cat "$DESKTOP_SHELL_TEST_COPY_OUTPUT")" = 'clipboard fixture'
test -f "$DESKTOP_SHELL_TEST_COPY_DONE"
test "$(PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" internal clipboard preview 101 png | base64 -d)" = 'clipboard fixture'
test "$(PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" internal clipboard preview 101 text large)" = 'clipboard fixture'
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

PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" profile apply test-profile
"$DESKTOP_SHELL_EXECUTABLE" profile list |
  jq -e '.["test-profile"] == {
    "label":"Test profile",
    "icon":"applications-other",
    "applications":[{"id":"org.example.Demo.desktop","workspace":2}]
  }' >/dev/null
if PATH="$test_bin:$PATH" \
  "$DESKTOP_SHELL_EXECUTABLE" profile apply missing >/dev/null 2>&1; then
  exit 1
fi

PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" focus off
test "$(cat "$XDG_STATE_HOME/desktop-shell/preferences/focus")" = 0
test "$(cat "$XDG_STATE_HOME/desktop-shell/preferences/dnd")" = 1

PATH="$test_bin:$PATH" "$DESKTOP_SHELL_EXECUTABLE" direction l
mapfile -t captured_hyprctl_args <"$hyprctl_args"
test "${captured_hyprctl_args[0]}" = dispatch
test "${captured_hyprctl_args[1]}" = 'hl.dsp.focus({ direction = "l" })'

# Exercise telemetry arithmetic and ensure polling does not query sleeping GPUs.
bash "$source_root/tests/system-status.sh" "$source_root"
bash "$source_root/tests/telemetry.sh" "$source_root"
bash "$source_root/tests/session.sh" "$source_root"

bash "$source_root/tests/commands.sh" "$2"

bash "$source_root/tests/network.sh" "$source_root"

bash "$source_root/tests/hypr-environment.sh" "$source_root"
