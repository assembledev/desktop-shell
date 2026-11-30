#!/usr/bin/env bash

set -eu

backend_dir="${BASH_SOURCE[0]%/*}"

usage() {
  # shellcheck source=lib/commands.sh
  source "$backend_dir/lib/commands.sh"
  cli_usage_error "$1"
  exit 2
}

load_config() {
  # shellcheck source=lib/common.sh
  source "$backend_dir/lib/common.sh"
}

desktop_shell_ipc() {
  quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" call "$@"
}

desktop_shell_ipc_call() {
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

service_status() {
  if systemctl --user --quiet is-active desktop-shell.service; then
    printf 'desktop-shell.service: active\n'
    return 0
  fi

  state="$(systemctl --user is-active desktop-shell.service 2>/dev/null || true)"
  printf 'desktop-shell.service: %s\n' "${state:-unknown}"
  return 3
}

desktop_shell_wait_ready() {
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

restore_focus() {
  load_config
  # shellcheck source=lib/session.sh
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

if [ "$#" -eq 2 ] && { [ "$2" = --help ] || [ "$2" = -h ]; }; then
  # shellcheck source=lib/commands.sh
  source "$backend_dir/lib/commands.sh"
  cli_help "$1"
  exit
fi

# Validate a route before reading config or dispatching to its owner.
case "${1:-help}" in
  help | -h | --help)
    [ "$#" -le 2 ] || exit 2
    # shellcheck source=lib/commands.sh
    source "$backend_dir/lib/commands.sh"
    cli_help "${2:-}"
    ;;
  help-all)
    [ "$#" -eq 1 ] || exit 2
    # shellcheck source=lib/commands.sh
    source "$backend_dir/lib/commands.sh"
    cli_help_all
    ;;
  doctor)
    [ "$#" -eq 1 ] || exit 2
    # shellcheck source=lib/doctor.sh
    source "$backend_dir/lib/doctor.sh"
    doctor
    ;;
  stop | restart)
    [ "$#" -eq 1 ] || usage "$1"
    exec systemctl --user "$1" desktop-shell.service
    ;;
  start)
    case "$#:${2:-}" in
      1:) exec systemctl --user start desktop-shell.service ;;
      2:--foreground) exec "${DESKTOP_SHELL_EXECUTABLE:-$0}" run ;;
      *) usage start ;;
    esac
    ;;
  status)
    [ "$#" -eq 1 ] || usage status
    service_status
    ;;
  logs)
    case "$#:${2:-}" in
      1:) exec journalctl --user-unit desktop-shell.service --no-pager -n 200 ;;
      2:--follow | 2:-f) exec journalctl --user-unit desktop-shell.service --follow ;;
      *) usage logs ;;
    esac
    ;;
  wait-ready)
    [ "$#" -eq 1 ] || exit 2
    desktop_shell_wait_ready
    ;;
  run)
    [ "$#" -eq 1 ] || exit 2
    load_config
    # FileView can watch a missing snapshot only when its parent already exists.
    install -d -m 0700 "${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}/desktop-shell"
    mkdir -p "$preferences_state_dir" "$wallpaper_state_dir"
    export CONTROL_CENTER_BACKEND="$desktop_shell_executable"
    export WALLPAPER_PICKER_BACKEND="$desktop_shell_executable"
    export DESKTOP_SHELL_BACKEND="$desktop_shell_executable"
    export DESKTOP_SHELL_DEFAULT_WALLPAPER="$default_wallpaper"
    export DESKTOP_SHELL_WALLPAPER_FILE="$current_wallpaper_file"
    export WALLPAPER_PICKER_STATE_DIR="$wallpaper_state_dir"
    export CONTROL_CENTER_STATE_DIR="$state_dir"
    export DESKTOP_SHELL_PREFERENCES_DIR="$preferences_state_dir"
    exec quickshell \
      --log-rules 'quickshell.hyprland.ipc.events=false;quickshell.wayland.toplevelManagement=false' \
      --path "${DESKTOP_SHELL_QML}/shell.qml"
    ;;
  ipc)
    case "${2:-}" in
      list)
        [ "$#" -eq 2 ] || usage ipc
        exec quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" show
        ;;
      call)
        [ "$#" -ge 4 ] && [ -n "$3" ] && [ -n "$4" ] || usage ipc
        shift 2
        exec quickshell ipc --path "${DESKTOP_SHELL_QML}/shell.qml" call "$@"
        ;;
      *) usage ipc ;;
    esac
    ;;
  toggle | open | close)
    [ "$#" -eq 1 ] || usage "$1"
    desktop_shell_ipc_call controlCenter "$1"
    ;;
  wifi-page | bluetooth-page | audio-page | display-page)
    [ "$#" -eq 1 ] || usage "$1"
    desktop_shell_ipc_call controlCenter "${1%-page}Page"
    ;;
  launcher | cheatsheet | lock-preview)
    [ "$#" -le 2 ] || usage "$1"
    method="${2:-toggle}"
    case "$1:$method" in
      *:open | *:close | *:toggle | launcher:focus)
        desktop_shell_ipc_call "${1/lock-preview/lockPreview}" "$method"
        ;;
      *) usage "$1" ;;
    esac
    ;;
  alttab)
    [ "$#" -le 2 ] || usage alttab
    action="${2:-next}"
    case "$action" in
      next | prev | left | right | up | down)
        desktop_shell_ipc_call windowSwitcher alttab "$action"
        ;;
      commit | cancel)
        desktop_shell_ipc windowSwitcher "$action" >/dev/null 2>&1 || true
        ;;
      *) usage alttab ;;
    esac
    ;;
  direction)
    [ "$#" -eq 2 ] || usage direction
    case "$2" in
      l | r | u | d) ;;
      *) usage direction ;;
    esac
    if ! desktop_shell_ipc windowSwitcher direction "$2" >/dev/null 2>&1; then
      # shellcheck source=lib/hypr-environment.sh
      source "$backend_dir/lib/hypr-environment.sh"
      ensure_hypr_env
      hyprctl dispatch "hl.dsp.focus({ direction = \"$2\" })" >/dev/null
    fi
    ;;
  pick)
    [ "$#" -eq 1 ] || usage pick
    desktop_shell_ipc_call wallpaperPicker pick
    ;;
  wallpaper-close)
    [ "$#" -eq 1 ] || usage wallpaper-close
    desktop_shell_ipc_call wallpaperPicker close
    ;;
  apply | current | list-json | preview | set)
    case "$1:$#" in
      apply:1 | current:1 | list-json:1 | preview:2 | set:2) ;;
      *) usage "$1" ;;
    esac
    load_config
    # shellcheck source=lib/wallpaper.sh
    source "$backend_dir/lib/wallpaper.sh"
    case "$1" in
      apply) reload_wallpaper ;;
      current) read_current_wallpaper ;;
      list-json) list_wallpapers_json ;;
      preview) preview_wallpaper "$2" ;;
      set) apply_wallpaper "$2" ;;
    esac
    ;;
  audio | wifi | media | dnd | notifications | network)
    case "$1:${2:-}" in
      network:open | network:close | network:toggle)
        [ "$#" -eq 2 ] || usage network
        desktop_shell_ipc_call network "$2"
        ;;
      network:snapshot | network:ping | network:public-ip)
        case "$2:$#" in
          snapshot:2 | snapshot:3 | ping:2 | public-ip:2) ;;
          *) usage network ;;
        esac
        # shellcheck source=lib/network.sh
        source "$backend_dir/lib/network.sh"
        case "$2" in
          snapshot) network_snapshot_json "${3:-link}" ;;
          ping) network_ping_json ;;
          public-ip) network_public_ip_json ;;
        esac
        ;;
      *)
        # shellcheck source=lib/hypr-environment.sh
        source "$backend_dir/lib/hypr-environment.sh"
        # shellcheck source=lib/commands.sh
        source "$backend_dir/lib/commands.sh"
        runtime_command "$@"
        ;;
    esac
    ;;
  tailscale)
    case "${2:-}" in
      open | close | toggle)
        [ "$#" -eq 2 ] || usage tailscale
        desktop_shell_ipc_call tailscale "$2"
        ;;
      *)
        # shellcheck source=lib/commands.sh
        source "$backend_dir/lib/commands.sh"
        # shellcheck source=lib/tailscale.sh
        source "$backend_dir/lib/tailscale.sh"
        shift
        tailscale_command "$@"
        ;;
    esac
    ;;
  system)
    [ "$#" -eq 2 ] || usage system
    # shellcheck source=lib/system-status.sh
    source "$backend_dir/lib/system-status.sh"
    case "$2" in
      status-json) system_status_json ;;
      watch) system_status_watch ;;
      *) usage system ;;
    esac
    ;;
  brightness)
    action="${2:-get}"
    case "$action:$#" in
      get:1 | get:2 | backend:2 | capabilities-json:2 | watch:2 | up:2 | down:2 | idle-dim:2 | idle-restore:2 | set:2 | set:3) ;;
      *) usage brightness ;;
    esac
    # shellcheck source=lib/hypr-environment.sh
    source "$backend_dir/lib/hypr-environment.sh"
    # shellcheck source=lib/brightness.sh
    source "$backend_dir/lib/brightness.sh"
    case "$action" in
      backend) brightness_backend ;;
      capabilities-json) brightness_capabilities_json ;;
      get) brightness_get ;;
      watch) brightness_watch ;;
      set) brightness_set "${3:-50}" ;;
      up) brightness_adjust 5 ;;
      down) brightness_adjust -5 ;;
      idle-dim) brightness_idle_dim ;;
      idle-restore) brightness_idle_restore ;;
    esac
    ;;
  clipboard)
    action="${2:-toggle}"
    case "$action:$#" in
      toggle:1 | open:2 | close:2 | toggle:2 | refresh:2)
        desktop_shell_ipc_call clipboardHistory "$action"
        ;;
      list-json:2 | copy:3 | delete:3 | preview:4 | wipe:2 | watch:2)
        # shellcheck source=lib/clipboard.sh
        source "$backend_dir/lib/clipboard.sh"
        case "$action" in
          list-json) clipboard_list_json ;;
          copy) clipboard_copy "$3" ;;
          delete) clipboard_delete "$3" ;;
          preview) clipboard_preview "$3" "$4" ;;
          wipe) exec cliphist wipe ;;
          watch) clipboard_watch ;;
        esac
        ;;
      *) usage clipboard ;;
    esac
    ;;
  config)
    [ "$#" -le 2 ] || usage config
    case "${2:-path}" in
      path)
        load_config
        printf '%s\n' "$desktop_shell_config"
        ;;
      show)
        load_config
        jq . "$desktop_shell_config"
        ;;
      *) usage config ;;
    esac
    ;;
  profile)
    action="${2:-list-json}"
    case "$action" in
      apply)
        profile_id="${3:-}"
        if [ "$#" -ne 3 ] && { [ "$#" -ne 4 ] || [ "$4" != --wait ]; }; then
          usage profile
        fi
        load_config
        if ! jq -e --arg profile "$profile_id" \
          '.launcher.profiles[$profile].applications | type == "array" and length > 0' \
          "$desktop_shell_config" >/dev/null; then
          printf 'desktop-shell: unknown launch profile: %s\n' "$profile_id" >&2
          exit 2
        fi
        desktop_shell_profile_wait_ready "$profile_id"
        if [ "${4:-}" = --wait ]; then
          profile_started_at="$(date +%s%3N)"
        fi
        desktop_shell_ipc_call launcher applyProfile "$profile_id"
        if [ "${4:-}" = --wait ]; then
          # shellcheck source=lib/commands.sh
          source "$backend_dir/lib/commands.sh"
          profile_wait "$profile_id" "$profile_started_at"
        fi
        ;;
      status-json)
        [ "$#" -eq 3 ] && [ -n "$3" ] || {
          usage profile
        }
        # shellcheck source=lib/hypr-environment.sh
        source "$backend_dir/lib/hypr-environment.sh"
        # shellcheck source=lib/commands.sh
        source "$backend_dir/lib/commands.sh"
        profile_snapshot "$3"
        ;;
      list-json)
        [ "$#" -le 2 ] || usage profile
        load_config
        jq -c '.launcher.profiles // {}' "$desktop_shell_config"
        ;;
      *)
        usage profile
        ;;
    esac
    ;;
  browser-tabs)
    case "${2:-}" in
      activate)
        [ "$#" -eq 5 ] || exit 2
        exec "$DESKTOP_SHELL_BROWSER_BRIDGE" activate "$3" "$4" "$5"
        ;;
      state-path)
        [ "$#" -eq 2 ] || exit 2
        printf '%s/desktop-shell/browser-tabs.json\n' "${XDG_RUNTIME_DIR:?}"
        ;;
      *)
        exit 2
        ;;
    esac
    ;;
  lock | lock-run | lock-keyboard)
    case "$1:${2:-}:$#" in
      lock::1 | lock:lock:2 | lock:status:2 | lock:focus:2 | lock-run::1 | lock-keyboard:set:4) ;;
      *) exit 2 ;;
    esac
    if [ "$1" = lock-keyboard ]; then
      # shellcheck source=lib/hypr-environment.sh
      source "$backend_dir/lib/hypr-environment.sh"
    else
      load_config
    fi
    # shellcheck source=lib/session.sh
    source "$backend_dir/lib/session.sh"
    case "$1" in
      lock) lock_screen "${2:-lock}" ;;
      lock-run) lock_run ;;
      lock-keyboard) keyboard_set_layout "$3" "$4" ;;
    esac
    ;;
  bar)
    case "${2:-}:$#" in
      show:2) desktop_shell_ipc_call desktopBar reveal ;;
      hide:2) desktop_shell_ipc_call desktopBar conceal ;;
      calendar:2) desktop_shell_ipc_call calendar toggle ;;
      restore:2) restore_focus ;;
      keyboard-json:2)
        # shellcheck source=lib/hypr-environment.sh
        source "$backend_dir/lib/hypr-environment.sh"
        # shellcheck source=lib/session.sh
        source "$backend_dir/lib/session.sh"
        keyboard_json
        ;;
      session:3)
        case "$3" in
          lock | hibernate) load_config ;;
          sleep | capabilities | restart | shutdown) ;;
          *) usage bar ;;
        esac
        # shellcheck source=lib/session.sh
        source "$backend_dir/lib/session.sh"
        session_action "$3"
        ;;
      vram-json:2 | battery-analysis:3)
        # shellcheck source=lib/metrics.sh
        source "$backend_dir/lib/metrics.sh"
        if [ "$2" = vram-json ]; then
          system_sys_root="${DESKTOP_SHELL_SYS_ROOT:-/sys}"
          config_file="${DESKTOP_SHELL_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/desktop-shell/config.json}"
          if [ ! -r "$config_file" ]; then
            config_file="${DESKTOP_SHELL_DEFAULT_CONFIG:?DESKTOP_SHELL_DEFAULT_CONFIG is not set}"
          fi
          DESKTOP_SHELL_BAR_SHOW_VRAM="$(jq -er '
            if type != "object" then error("configuration must be an object")
            elif .bar.showVram != null and (.bar.showVram | type) != "boolean" then
              error("bar.showVram must be a boolean or null")
            elif .bar.showVram == false then "0" else "1" end
          ' "$config_file")"
          vram_json
        else
          desktop_shell_state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/desktop-shell"
          system_proc_root="${DESKTOP_SHELL_PROC_ROOT:-/proc}"
          mkdir -p "$desktop_shell_state_dir"
          battery_analysis "$3"
        fi
        ;;
      *) usage bar ;;
    esac
    ;;
  focus)
    action="${2:-restore}"
    case "$action:$#" in
      restore:1 | restore:2 | on:2 | off:2) restore_focus "$action" ;;
      *) usage focus ;;
    esac
    ;;
  notification-status)
    [ "$#" -eq 1 ] || exit 2
    load_config
    dnd=0
    [ -f "$preferences_state_dir/dnd" ] && dnd="$(cat "$preferences_state_dir/dnd")"
    count=0
    [ -f "$state_dir/count" ] && count="$(cat "$state_dir/count")"
    if [ "$dnd" = 1 ] && [ "$count" -gt 0 ] 2>/dev/null; then
      icon=""
      class="dnd-unread"
    elif [ "$dnd" = 1 ]; then
      icon=""
      class="dnd"
    elif [ "$count" -gt 0 ] 2>/dev/null; then
      icon=""
      class="unread"
    else
      icon=""
      class="normal"
    fi
    jq -nc --arg text "$icon" --arg class "$class" --arg tooltip "Control center" \
      '{text: $text, class: $class, tooltip: $tooltip}'
    ;;
  bluetooth)
    action="${2:-status-json}"
    case "$action:$#" in
      status-json:1 | status-json:2 | devices-json:2 | on:2 | off:2 | session:2 | session-close:2 | discover:2 | pair:3 | connect:3 | disconnect:3 | remove:3) ;;
      *) usage bluetooth ;;
    esac
    # shellcheck source=lib/bluetooth.sh
    source "$backend_dir/lib/bluetooth.sh"
    case "$action" in
      status-json)
        bluetooth_status_json
        ;;
      devices-json)
        bluetooth_devices_json
        ;;
      on)
        if bluetooth_has_rfkill; then
          rfkill unblock bluetooth
        fi
        bluetoothctl power on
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
        address="$3"
        bluetooth_require_address "$address"
        bluetoothctl pair "$address"
        bluetoothctl trust "$address"
        bluetoothctl connect "$address" >/dev/null 2>&1 || true
        ;;
      connect | disconnect | remove)
        address="$3"
        bluetooth_require_address "$address"
        bluetoothctl "$action" "$address"
        ;;
    esac
    ;;
  display)
    action="${2:-status-json}"
    case "$action:$#" in
      status-json:1 | status-json:2 | apply:3 | keep:3 | rollback:3 | restore:2 | reset:2) ;;
      *) usage display ;;
    esac
    load_config
    # shellcheck source=lib/display.sh
    source "$backend_dir/lib/display.sh"
    case "$action" in
      status-json) display_status_json ;;
      apply) display_apply_request "$3" ;;
      keep) display_keep "$3" ;;
      rollback) display_rollback "$3" ;;
      restore) display_restore_profile ;;
      reset) display_reset ;;
    esac
    ;;
  volume)
    case "${2:-}:$#" in
      up:2) exec pamixer -i 2 ;;
      down:2) exec pamixer -d 2 ;;
      mute:2) exec pamixer -t ;;
      *) usage volume ;;
    esac
    ;;
  power)
    action="${2:-status-json}"
    case "$action:$#" in
      status-json:1 | status-json:2 | set:3) ;;
      *) usage power ;;
    esac
    load_config
    # shellcheck source=lib/session.sh
    source "$backend_dir/lib/session.sh"
    case "$action" in
      status-json) power_status_json ;;
      set) power_set_profile "$3" ;;
    esac
    ;;
  network-control)
    case "${2:-}:$#" in
      status:3 | toggle:3 | select:4) ;;
      *) usage network-control ;;
    esac
    load_config
    # shellcheck source=lib/network.sh
    source "$backend_dir/lib/network.sh"
    network_control_command "$3" "$2" "${@:4}"
    ;;
  cursor)
    case "${2:-near-top}:$#" in
      near-top:1 | near-top:2) ;;
      *) exit 2 ;;
    esac
    # shellcheck source=lib/hypr-environment.sh
    source "$backend_dir/lib/hypr-environment.sh"
    ensure_hypr_env
    y="$(hyprctl cursorpos -j 2>/dev/null | jq -r '.y // 9999' || printf 9999)"
    if [ "$y" -le 45 ] 2>/dev/null; then
      printf 'yes\n'
    else
      printf 'no\n'
    fi
    ;;
  sound)
    [ "$#" -eq 2 ] && [ "$2" = notification ] || exit 2
    pw-play "${DESKTOP_SHELL_NOTIFICATION_SOUND}" >/dev/null 2>&1 || true
    ;;
  *)
    printf 'desktop-shell: unknown command: %s\n' "$1" >&2
    printf '%s\n' 'Run desktop-shell help for usage.' >&2
    exit 2
    ;;
esac
