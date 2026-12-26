#!/usr/bin/env bash

system_status_watch() {
  local run_dir="${1:-/run}" profiles="${2:-/nix/var/nix/profiles}"
  [ -d "$profiles" ] || return 0
  # Watch the links themselves: both can be replaced atomically.
  LC_ALL=C exec inotifywait --monitor --event create,delete,moved_to,moved_from \
    --include "^($run_dir/current-system|$profiles/system)$" \
    --format '%e' -- "$run_dir" "$profiles"
}

system_status_json() {
  local current="${1:-/run/current-system}"
  local selected="${2:-/nix/var/nix/profiles}/system"
  local active_since differs=null

  # Activation replaces the link, even when the store path already existed.
  if [[ ! -e "$current" ]] || ! active_since="$(stat -c %Y -- "$current" 2>/dev/null)"; then
    printf '{"available":false}\n'
    return
  fi
  if [[ -e "$selected" ]]; then
    if [[ "$current" -ef "$selected" ]]; then
      differs=false
    else
      differs=true
    fi
  fi

  jq -n --argjson activeSince "$active_since" --argjson nextBootDiffers "$differs" \
    '{available: true, $activeSince, $nextBootDiffers}'
}
