#!/usr/bin/env bash

system_status_watch() {
  local run_dir="${1:-/run}" profiles="${2:-/nix/var/nix/profiles}"
  [ -d "$profiles" ] || return 0
  # Nix replaces these directory entries atomically. Watching the link targets
  # would follow the old generation and miss its replacement.
  LC_ALL=C exec inotifywait --monitor --event create,delete,moved_to,moved_from \
    --include "^($run_dir/current-system|$profiles/system(-[0-9]+-link)?)$" \
    --format '%e' -- "$run_dir" "$profiles"
}

system_status_json() {
  local system_path="${1:-/run/current-system}"
  local profiles="${2:-/nix/var/nix/profiles}"
  local running profile candidate specialisation state=test timestamp

  if ! running="$(readlink -e -- "$system_path")"; then
    printf '{"available":false}\n'
    return
  fi

  for profile in "$profiles"/system-*-link; do
    candidate="$(readlink -e -- "$profile")" || continue
    if [ "$candidate" = "$running" ]; then
      state=switch
      break
    fi
    for specialisation in "$candidate"/specialisation/*; do
      if [ "$(readlink -e -- "$specialisation" 2>/dev/null)" = "$running" ]; then
        state=switch
        break 2
      fi
    done
  done

  # The daemon provides a consistent view while the host updates its store.
  # Immutable local-store reads can miss registrations still in SQLite's WAL.
  timestamp="$(
    nix path-info --offline --store daemon --json --json-format 1 "$running" 2>/dev/null |
      jq -er --arg path "$running" '.[$path].registrationTime // empty' 2>/dev/null
  )" || timestamp=null
  case "$timestamp" in
    '' | *[!0-9]*) timestamp=null ;;
  esac

  jq -n --arg state "$state" --argjson registrationTime "$timestamp" \
    '{available: true, state: $state, registrationTime: $registrationTime}'
}
