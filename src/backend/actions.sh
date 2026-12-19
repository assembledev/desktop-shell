#!/usr/bin/env bash

set -eu

backend_dir="${BASH_SOURCE[0]%/*}"

action_usage() {
  source "$backend_dir/lib/commands.sh"
  cli_usage_error "$1"
  exit 2
}

desktop_shell_ipc() {
  quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" call "$@"
}

action_call() {
  local target="$1" method="$2" attempt
  if desktop_shell_ipc "$@" >/dev/null 2>&1; then
    return 0
  fi

  systemctl --user start desktop-shell.service
  for ((attempt = 0; attempt < 20; attempt++)); do
    sleep 0.1
    if desktop_shell_ipc "$@" >/dev/null 2>&1; then
      return 0
    fi
  done

  printf 'desktop-shell: IPC target %s.%s did not become ready\n' "$target" "$method" >&2
  return 1
}

action_status() {
  if systemctl --user --quiet is-active desktop-shell.service; then
    printf 'desktop-shell.service: active\n'
    return 0
  fi

  state="$(systemctl --user is-active desktop-shell.service 2>/dev/null || true)"
  printf 'desktop-shell.service: %s\n' "${state:-unknown}"
  return 3
}

action_wait_ready() {
  attempt=0
  while [ "$attempt" -lt 50 ]; do
    state="$(
      quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" call desktopShell ping 2>/dev/null || true
    )"
    if [ "$state" = true ]; then
      return 0
    fi
    sleep 0.1
    attempt=$((attempt + 1))
  done

  printf 'desktop-shell: QML IPC did not become ready\n' >&2
  return 1
}

desktop_shell_profile_wait_ready() {
  profile_id="$1"
  attempt=0
  service_started=0
  while [ "$attempt" -lt 50 ]; do
    if state="$(
      quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" call launcher profileReady "$profile_id" 2>/dev/null
    )"; then
      if [ "$state" = true ]; then
        return 0
      fi
    elif [ "$service_started" -eq 0 ]; then
      systemctl --user start desktop-shell.service
      service_started=1
    fi
    sleep 0.1
    attempt=$((attempt + 1))
  done

  printf 'desktop-shell: desktop entries did not become ready for profile: %s\n' "$profile_id" >&2
  return 1
}

action_help() {
  source "$backend_dir/lib/commands.sh"
  cli_help "${1:-}"
}

action_help_all() {
  source "$backend_dir/lib/commands.sh"
  cli_help_all
}

action_doctor() {
  source "$backend_dir/lib/doctor.sh"
  doctor "$@"
}

action_ipc() {
  exec quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" "$@"
}

action_end_switch() {
  desktop_shell_ipc windowSwitcher "$1" >/dev/null 2>&1 || true
}

action_direction() {
  if ! desktop_shell_ipc windowSwitcher direction "$1" >/dev/null 2>&1; then
    source "$backend_dir/lib/hypr-environment.sh"
    ensure_hypr_env
    hyprctl dispatch "hl.dsp.focus({ direction = \"$1\" })" >/dev/null
  fi
}

action_wallpaper() {
  local wallpaper_dir="${DESKTOP_SHELL_WALLPAPER_DIR:-}" default_wallpaper="${DESKTOP_SHELL_DEFAULT_WALLPAPER:-}"
  local current_wallpaper_file="${DESKTOP_SHELL_WALLPAPER_FILE:-}" login_wallpaper_sync="${DESKTOP_SHELL_LOGIN_WALLPAPER_SYNC:-}"
  local wallpaper_state_dir="${current_wallpaper_file%/*}"
  source "$backend_dir/lib/wallpaper.sh"
  case "$1" in
    apply) reload_wallpaper ;;
    current) read_current_wallpaper ;;
    list-json) list_wallpapers_json ;;
    preview) preview_wallpaper "$2" ;;
    set) apply_wallpaper "$2" ;;
  esac
}

action_runtime() {
  source "$backend_dir/lib/hypr-environment.sh"
  source "$backend_dir/lib/commands.sh"
  runtime_command "$@"
}

action_network() {
  source "$backend_dir/lib/network.sh"
  case "$1" in
    ping) network_ping_json ;;
    public-ip) network_public_ip_json ;;
  esac
}

action_system() {
  source "$backend_dir/lib/system-status.sh"
  case "$1" in
    status-json) system_status_json ;;
    watch) system_status_watch ;;
  esac
}

action_brightness_monitors() {
  source "$backend_dir/lib/hypr-environment.sh"
  ensure_hypr_env
  exec hyprctl -j monitors
}

action_clipboard() {
  source "$backend_dir/lib/clipboard.sh"
  case "$1" in
    copy) clipboard_copy "$2" ;;
    delete) clipboard_delete "$2" ;;
    preview) clipboard_preview "$2" "$3" ;;
  esac
}

action_apply_profile() {
  local profile_id="$1" started
  desktop_shell_profile_wait_ready "$profile_id"
  if [ "${2:-}" = --wait ]; then
    started="$(date +%s%3N)"
  fi
  action_call launcher applyProfile "$profile_id"
  if [ "${2:-}" = --wait ]; then
    source "$backend_dir/lib/hypr-environment.sh"
    source "$backend_dir/lib/commands.sh"
    profile_wait "$profile_id" "$started"
  fi
}

action_profile_status() {
  source "$backend_dir/lib/hypr-environment.sh"
  source "$backend_dir/lib/commands.sh"
  profile_snapshot "$1"
}

action_lock() {
  source "$backend_dir/lib/hypr-environment.sh"
  source "$backend_dir/lib/session.sh"
  case "$1" in
    lock) lock_screen "$2" ;;
    lock-keyboard) keyboard_set_layout "$3" "$4" ;;
  esac
}

action_session() {
  source "$backend_dir/lib/hypr-environment.sh"
  source "$backend_dir/lib/session.sh"
  session_action "$1"
}

action_vram() {
  source "$backend_dir/lib/metrics.sh"
  system_sys_root="${DESKTOP_SHELL_SYS_ROOT:-/sys}"
  vram_json
}

action_battery() {
  source "$backend_dir/lib/metrics.sh"
  desktop_shell_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/desktop-shell"
  system_proc_root="${DESKTOP_SHELL_PROC_ROOT:-/proc}"
  mkdir -p "$desktop_shell_state_dir"
  battery_analysis "$1"
}

action_notification_sound() {
  pw-play "${DESKTOP_SHELL_NOTIFICATION_SOUND}" >/dev/null 2>&1 || true
}

action_recover_hypr() {
  source "$backend_dir/lib/hypr-environment.sh"
  ensure_hypr_env
  exec "$DESKTOP_SHELL_EXECUTABLE" "$@"
}

# The pairing session owns visibility until close, EOF or termination.
bluetooth_set_adapter_property() {
  local property="$1" value="$2" output status

  if output="$(timeout --signal=TERM --kill-after=0.2s 1s bluetoothctl "$property" "$value" 2>&1)"; then
    return 0
  else
    status=$?
  fi
  printf 'desktop-shell: could not set Bluetooth %s %s (exit %s)\n' "$property" "$value" "$status" >&2
  if [ -n "$output" ]; then
    printf '%s\n' "$output" >&2
  fi
  return 1
}

action_bluetooth_private() {
  local failed=0
  bluetooth_set_adapter_property discoverable off || failed=1
  bluetooth_set_adapter_property pairable off || failed=1
  return "$failed"
}

action_bluetooth_session() {
  trap 'trap - HUP INT TERM; action_bluetooth_private || exit 1' EXIT
  trap 'exit 0' HUP INT TERM

  bluetooth_set_adapter_property pairable on
  bluetooth_set_adapter_property discoverable on
  printf 'ready\n'

  while IFS= read -r request; do
    [ "$request" = close ] && break
  done
}

# main.rs supplies a fixed handler name, followed by literal arguments.
handler="action_$1"
shift
"$handler" "$@"
