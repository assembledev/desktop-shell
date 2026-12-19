#!/usr/bin/env bash

set -eu

backend_dir="${BASH_SOURCE[0]%/*}"

action_usage() {
  source "$backend_dir/lib/commands.sh"
  cli_usage_error "$1"
  exit 2
}

load_config() {
  source "$backend_dir/lib/common.sh"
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

action_focus() {
  load_config
  source "$backend_dir/lib/session.sh"
  case "${1:-restore}" in
    on)
      write_preference focus 1
      bar_hide
      ;;
    off)
      write_preference focus 0
      bar_show
      ;;
    restore) focus_restore ;;
  esac
}

action_run() {
  load_config
  # FileView can watch a missing snapshot only when its parent already exists.
  install -d -m 0700 "${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}/desktop-shell"
  mkdir -p "$preferences_state_dir" "$wallpaper_state_dir"
  # Resolve cliphist's configured path once. The picker only watches it while open.
  while IFS=$'\t' read -r field database; do
    [[ "$field" == db-path && -n "$database" ]] || continue
    [[ "$database" == /* ]] || database="$PWD/$database"
    if [[ ! -d "${database%/*}/" ]]; then
      (umask 077 && mkdir -p -- "${database%/*}/") || break
    fi
    export DESKTOP_SHELL_CLIPBOARD_DB="$database"
    break
  done < <(cliphist version 2>&1)
  export DESKTOP_SHELL_BACKEND="$desktop_shell_executable"
  export DESKTOP_SHELL_DEFAULT_WALLPAPER="$default_wallpaper"
  export DESKTOP_SHELL_WALLPAPER_FILE="$current_wallpaper_file"
  export DESKTOP_SHELL_PREFERENCES_DIR="$preferences_state_dir"
  exec quickshell \
    --log-rules 'quickshell.hyprland.ipc.events=false;quickshell.wayland.toplevelManagement=false' \
    --path "${DESKTOP_SHELL_QML}/shell.qml"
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
  doctor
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
  load_config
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

action_network_control() {
  load_config
  source "$backend_dir/lib/network.sh"
  network_control_command "$2" "$1" "${@:3}"
}

action_tailscale() {
  source "$backend_dir/lib/tailscale.sh"
  tailscale_command "$@"
}

action_system() {
  source "$backend_dir/lib/system-status.sh"
  case "$1" in
    status-json) system_status_json ;;
    watch) system_status_watch ;;
  esac
}

action_brightness() {
  source "$backend_dir/lib/hypr-environment.sh"
  source "$backend_dir/lib/brightness.sh"
  case "$1" in
    backend) brightness_backend ;;
    capabilities-json) brightness_capabilities_json ;;
    get) brightness_get ;;
    watch) brightness_watch ;;
    set | up | down) brightness_set "$@" ;;
    idle-dim) brightness_idle_dim ;;
    idle-restore) brightness_idle_restore ;;
  esac
}

action_clipboard() {
  source "$backend_dir/lib/clipboard.sh"
  case "$1" in
    copy) clipboard_copy "$2" ;;
    delete) clipboard_delete "$2" ;;
    preview) clipboard_preview "$2" "$3" ;;
  esac
}

action_config() {
  load_config
  case "${1:-path}" in
    path) printf '%s\n' "$desktop_shell_config" ;;
    show) jq . "$desktop_shell_config" ;;
  esac
}

action_profiles() {
  load_config
  jq -c '.launcher.profiles // {}' "$desktop_shell_config"
}

action_apply_profile() {
  local profile_id="$1" started
  load_config
  if ! jq -e --arg profile "$profile_id" \
    '.launcher.profiles[$profile].applications | type == "array" and length > 0' \
    "$desktop_shell_config" >/dev/null; then
    printf 'desktop-shell: unknown launch profile: %s\n' "$profile_id" >&2
    exit 2
  fi
  desktop_shell_profile_wait_ready "$profile_id"
  if [ "${2:-}" = --wait ]; then
    started="$(date +%s%3N)"
  fi
  action_call launcher applyProfile "$profile_id"
  if [ "${2:-}" = --wait ]; then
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
  if [ "$1" = lock-keyboard ]; then
    source "$backend_dir/lib/hypr-environment.sh"
  else
    load_config
  fi
  source "$backend_dir/lib/session.sh"
  case "$1" in
    lock) lock_screen "${2:-lock}" ;;
    lock-run) lock_run ;;
    lock-keyboard) keyboard_set_layout "$3" "$4" ;;
  esac
}

action_session() {
  case "$1" in lock | hibernate) load_config ;; esac
  source "$backend_dir/lib/session.sh"
  session_action "$1"
}

action_vram() {
  source "$backend_dir/lib/metrics.sh"
  system_sys_root="${DESKTOP_SHELL_SYS_ROOT:-/sys}"
  local config="${DESKTOP_SHELL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/desktop-shell/config.json}"
  if [ ! -r "$config" ]; then
    config="${DESKTOP_SHELL_DEFAULT_CONFIG:?DESKTOP_SHELL_DEFAULT_CONFIG is not set}"
  fi
  DESKTOP_SHELL_BAR_SHOW_VRAM="$(jq -er '
    if type != "object" then error("configuration must be an object")
    elif .bar.showVram != null and (.bar.showVram | type) != "boolean" then
      error("bar.showVram must be a boolean or null")
    elif .bar.showVram == false then "0" else "1" end
  ' "$config")"
  vram_json
}

action_battery() {
  source "$backend_dir/lib/metrics.sh"
  desktop_shell_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/desktop-shell"
  system_proc_root="${DESKTOP_SHELL_PROC_ROOT:-/proc}"
  mkdir -p "$desktop_shell_state_dir"
  battery_analysis "$1"
}

action_power() {
  load_config
  source "$backend_dir/lib/session.sh"
  if [ "$#" -eq 0 ]; then
    power_status_json
  else
    power_set_profile "$1"
  fi
}

action_notification_sound() {
  pw-play "${DESKTOP_SHELL_NOTIFICATION_SOUND}" >/dev/null 2>&1 || true
}

action_recover_display() {
  source "$backend_dir/lib/hypr-environment.sh"
  ensure_hypr_env
  exec "$DESKTOP_SHELL_EXECUTABLE" display "$@"
}

action_bluetooth() {
  local address
  source "$backend_dir/lib/bluetooth.sh"
  case "$1" in
    status-json)
      bluetooth_status_json
      ;;
    devices-json)
      bluetooth_devices_json
      ;;
    on)
      bluetooth_power_on
      bluetooth_private_mode
      ;;
    off)
      bluetooth_private_mode
      if bluetooth_has_rfkill; then
        rfkill block bluetooth
      else
        bluetoothctl power off
      fi
      ;;
    session)
      bluetooth_pairing_session
      ;;
    session-close)
      if bluetooth_status_json | jq -e '.enabled' >/dev/null; then
        bluetooth_private_mode
      fi
      ;;
    discover)
      # Kept interactive so the owning QML process can stop discovery through
      # the same D-Bus client before asking bluetoothctl to exit.
      exec bluetoothctl
      ;;
    pair)
      address="$2"
      bluetooth_require_address "$address"
      bluetoothctl pair "$address" || exit 1
      bluetoothctl trust "$address" || exit 4
      # Some devices connect during pairing. Avoid a second Connect call.
      if ! bluetoothctl info "$address" | grep -Eq '^[[:space:]]*Connected: yes$'; then
        bluetoothctl connect "$address" || exit 3
      fi
      ;;
    connect | disconnect | remove)
      address="$2"
      bluetooth_require_address "$address"
      bluetoothctl "$1" "$address"
      ;;
  esac
}

# main.rs supplies a fixed handler name, followed by literal arguments.
handler="action_$1"
shift
"$handler" "$@"
