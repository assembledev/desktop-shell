#!/usr/bin/env bash

set -euo pipefail

source_root="${1:?source root is required}"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
# shellcheck source=../src/backend/lib/system-status.sh
source "$source_root/src/backend/lib/system-status.sh"

mkdir -p "$test_root/profiles" "$test_root/old" "$test_root/new" "$test_root/run"
ln -s "$test_root/old" "$test_root/profiles/system-1-link"
ln -s "$test_root/new" "$test_root/profiles/system-2-link"
ln -s system-2-link "$test_root/profiles/system"
current="$test_root/run/current-system"
ln -s "$test_root/old" "$current"

# Only the activation link's timestamp matters, even for an old retained system.
touch -d @1700000000 "$test_root/old"
touch -h -d @1791522859 "$current"
system_status_json "$current" "$test_root/profiles" |
  jq -e '.available and .activeSince == 1791522859 and .nextBootDiffers == true' >/dev/null

coproc SYSTEM_WATCH { system_status_watch "$test_root/run" "$test_root/profiles" 2>&1; }
watch_pid="$SYSTEM_WATCH_PID"
trap 'kill "$watch_pid" 2>/dev/null || true; wait "$watch_pid" 2>/dev/null || true; rm -rf -- "$test_root"' EXIT

read_watch_event() {
  local event
  IFS= read -r -t 2 -u "${SYSTEM_WATCH[0]}" event
  test "$event" = "$1"
}

read_watch_event 'Setting up watches.'
read_watch_event 'Watches established.'
touch "$test_root/run/unrelated"
# Both paths already exist and their replacement targets can have equal mtimes.
ln -s "$test_root/new" "$test_root/run/current-system.next"
mv -Tf "$test_root/run/current-system.next" "$test_root/run/current-system"
read_watch_event MOVED_TO
system_status_json "$current" "$test_root/profiles" |
  jq -e '.available and .nextBootDiffers == false' >/dev/null

# Selecting a different boot target does not change the active timestamp.
touch -h -d @1791523000 "$current"
ln -s system-1-link "$test_root/profiles/system.next"
mv -Tf "$test_root/profiles/system.next" "$test_root/profiles/system"
read_watch_event MOVED_TO
system_status_json "$current" "$test_root/profiles" |
  jq -e '.activeSince == 1791523000 and .nextBootDiffers == true' >/dev/null

rm "$test_root/profiles/system"
read_watch_event DELETE
system_status_json "$current" "$test_root/profiles" |
  jq -e '.available and .nextBootDiffers == null' >/dev/null
rm "$current"
read_watch_event DELETE
system_status_json "$current" "$test_root/profiles" |
  jq -e '.available == false' >/dev/null
