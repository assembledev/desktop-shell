#!/usr/bin/env bash

# Confirmation budget for the lock command, not a password-entry timeout.
lock_confirmation_timeout_seconds=10

keyboard_set_layout() {
  ensure_hypr_env || return
  [[ -n "${1:-}" && "${2:-}" =~ ^[0-9]+$ ]] || return 0
  hyprctl switchxkblayout -- "$1" "$2" >/dev/null 2>&1 || true
}

session_capabilities() {
  local answer
  answer="$(busctl --system --timeout=2s call org.freedesktop.login1 \
    /org/freedesktop/login1 org.freedesktop.login1.Manager CanHibernate 2>/dev/null || true)"
  case "$answer" in
    's "yes"' | 's "challenge"') printf '{"hibernate":true}\n' ;;
    *) printf '{"hibernate":false}\n' ;;
  esac
}

session_action() {
  case "${1:-}" in
    lock) lock_screen lock ;;
    sleep) systemctl suspend ;;
    capabilities) session_capabilities ;;
    hibernate)
      # Lock confirmation is required even if the desktop idle daemon is absent.
      lock_screen lock && systemctl hibernate
      ;;
    reboot) systemctl reboot ;;
    shutdown) systemctl poweroff ;;
    *) return 2 ;;
  esac
}

lock_ipc() {
  local method="$1"
  ensure_hypr_env || return
  timeout "${2:-$lock_confirmation_timeout_seconds}s" \
    quickshell ipc --path "${DESKTOP_SHELL_QML}"/lock.qml call screenLock "$method"
}

lock_prepare_keyboard() {
  local -a keyboard
  ensure_hypr_env || return
  mapfile -d '' -t keyboard < <(
    hyprctl devices -j 2>/dev/null | jq -j '
      first(.keyboards[] | select(.main == true)) |
      (.name // ""), "\u0000", (.active_layout_index // 0), "\u0000"
    ' 2>/dev/null
  )
  lock_restore_keyboard="${keyboard[0]:-}"
  lock_restore_index="${keyboard[1]:-0}"
  [[ "$lock_restore_index" =~ ^[0-9]+$ ]] || lock_restore_index=0
  keyboard_set_layout "$lock_restore_keyboard" "${DESKTOP_SHELL_LOCK_KEYBOARD_INDEX:-}"
}

lock_start() {
  lock_prepare_keyboard
  # The locker belongs to the caller's session, even if the manager env is stale.
  systemd-run \
    --user \
    --collect \
    --unit desktop-lock \
    "--setenv=XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR" \
    "--setenv=WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-}" \
    "--setenv=DISPLAY=${DISPLAY:-}" \
    "--setenv=HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE:-}" \
    "--setenv=DESKTOP_LOCK_RESTORE_KEYBOARD=$lock_restore_keyboard" \
    "--setenv=DESKTOP_LOCK_RESTORE_INDEX=$lock_restore_index" \
    --quiet \
    "$DESKTOP_SHELL_EXECUTABLE" internal lock-run >/dev/null
}

lock_wait_secure() {
  local deadline="${1:?confirmation deadline is required}" remaining
  # A stalled request may consume the remaining budget, but cannot extend it.
  while
    remaining=$((deadline - SECONDS))
    ((remaining > 0))
  do
    if [ "$(lock_ipc status "$remaining" 2>/dev/null || true)" = true ]; then
      return 0
    fi
    sleep 0.1
  done
  printf 'desktop-shell: session lock not confirmed by compositor\n' >&2
  return 1
}

lock_screen() {
  local deadline remaining
  method="${1:-lock}"
  case "$method" in
    lock | status | focus) ;;
    *) exit 2 ;;
  esac

  case "$method" in
    status)
      state="$(lock_ipc status 2>/dev/null || true)"
      if [ "$state" = true ]; then
        printf 'true\n'
      else
        printf 'false\n'
      fi
      ;;
    focus)
      lock_ipc focus >/dev/null 2>&1 || true
      ;;
    lock)
      deadline=$((SECONDS + lock_confirmation_timeout_seconds))
      state="$(lock_ipc status "$lock_confirmation_timeout_seconds" 2>/dev/null || true)"
      if [ "$state" = true ]; then
        remaining=$((deadline - SECONDS))
        if ((remaining > 0)); then
          lock_ipc focus "$remaining" >/dev/null 2>&1 || true
        fi
      else
        if ((SECONDS < deadline)); then
          lock_start || return 1
        fi
        lock_wait_secure "$deadline"
      fi
      ;;
  esac
}
