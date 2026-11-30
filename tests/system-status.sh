#!/usr/bin/env bash

set -euo pipefail

source_root="${1:?source root is required}"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
# shellcheck source=../src/backend/lib/system-status.sh
source "$source_root/src/backend/lib/system-status.sh"

mkdir -p "$test_root/profiles" "$test_root/old/specialisation" "$test_root/new" "$test_root/test" "$test_root/special" "$test_root/bin"
ln -s "$test_root/old" "$test_root/profiles/system-1-link"
ln -s "$test_root/new" "$test_root/profiles/system-2-link"
ln -s system-2-link "$test_root/profiles/system"
ln -s "$test_root/missing" "$test_root/profiles/system-10-link"
ln -s "$test_root/special" "$test_root/old/specialisation/demo"
ln -s "$test_root/old" "$test_root/current"

printf '#!%s\n' "$(command -v bash)" >"$test_root/bin/nix"
cat >>"$test_root/bin/nix" <<'EOF'
set -eu
test "$1" = path-info
# Query the live host store through its daemon, without network access.
# Immutable local-store reads can miss registrations still in SQLite's WAL.
test "$2" = --offline
test "$3" = --store
test "$4" = daemon
test "$5" = --json
test "$6" = --json-format
test "$7" = 1
jq -n --arg path "$8" '{($path): {registrationTime: 1791522859}}'
EOF
chmod +x "$test_root/bin/nix"
export PATH="$test_root/bin:$PATH"

# Running an older retained generation remains switch even if another is selected.
system_status_json "$test_root/current" "$test_root/profiles" |
  jq -e '.available and .state == "switch" and .registrationTime == 1791522859' >/dev/null
ln -sfn "$test_root/test" "$test_root/current"
system_status_json "$test_root/current" "$test_root/profiles" |
  jq -e '.available and .state == "test"' >/dev/null
ln -sfn "$test_root/special" "$test_root/current"
system_status_json "$test_root/current" "$test_root/profiles" |
  jq -e '.available and .state == "switch"' >/dev/null

# Metadata failure must not invent a timestamp or alter the inferred state.
printf '#!%s\nexit 1\n' "$(command -v bash)" >"$test_root/bin/nix"
system_status_json "$test_root/current" "$test_root/profiles" |
  jq -e '.available and .state == "switch" and .registrationTime == null' >/dev/null
system_status_json "$test_root/missing" "$test_root/profiles" |
  jq -e '.available == false' >/dev/null

mkdir "$test_root/run"
ln -s "$test_root/old" "$test_root/run/current-system"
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
ln -s system-1-link "$test_root/profiles/system.next"
mv -Tf "$test_root/profiles/system.next" "$test_root/profiles/system"
read_watch_event MOVED_TO
ln -s "$test_root/test" "$test_root/profiles/system-3-link"
read_watch_event CREATE
rm "$test_root/run/current-system" "$test_root/profiles/system-3-link"
read_watch_event DELETE
read_watch_event DELETE
