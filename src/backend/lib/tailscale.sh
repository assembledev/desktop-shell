#!/usr/bin/env bash

# LocalAPI only: no credentials, external API, cached netmap, or root helper.
tailscale_api() {
  curl --disable --noproxy '*' --silent --show-error --fail \
    --connect-timeout 1 --max-time 4 \
    --unix-socket "${DESKTOP_SHELL_TAILSCALE_SOCKET:-/var/run/tailscale/tailscaled.sock}" \
    "$@"
}

# Read and project the daemon response in one pass. A failed transfer must
# invalidate the result even if the body looked like complete JSON.
tailscale_status() (
  set -o pipefail
  tailscale_api http://local-tailscaled.sock/localapi/v0/status |
    jq -L "${BASH_SOURCE[0]%/*}" -escr "$@"
)

tailscale_snapshot_json() {
  local action="$1" snapshot files
  if ! snapshot="$(tailscale_status --arg action "$action" 'include "tailscale"; snapshot($action == "control-status-json")' 2>/dev/null)"; then
    local unavailable='{"available":false,"connected":false,"state":"Unavailable","peers":[],"files":[],"inboxAvailable":false}'
    if [ "$action" = control-status-json ]; then
      tailscale_unavailable_snapshot_json "$unavailable"
    else
      printf '%s\n' "$unavailable"
    fi
    return
  fi
  # Only the standalone status command needs the inbox. The panel watches it separately.
  if [ "$action" = status-json ] && files="$(tailscale_api http://local-tailscaled.sock/localapi/v0/files/ 2>/dev/null)" &&
    jq -esc 'select(length == 2 and (.[1] == null or (.[1] | type == "array"))) |
      .[0] + {files: [.[1][]? | {name: .Name, size: .Size}], inboxAvailable: true}
    ' <<<"$snapshot"$'\n'"$files" 2>/dev/null; then
    return
  fi
  printf '%s\n' "$snapshot"
}

# The model owns the waiting connection directly, so disabling it cancels curl
# rather than leaving a child behind. Zero seeds the inbox; 3600 awaits arrivals.
tailscale_inbox_json() {
  local wait_seconds="$1"
  case "$wait_seconds" in 0 | 3600) ;; *) return 2 ;; esac
  exec curl --disable --noproxy '*' --silent --show-error --fail \
    --connect-timeout 1 --max-time "$((wait_seconds + 5))" \
    --unix-socket "${DESKTOP_SHELL_TAILSCALE_SOCKET:-/var/run/tailscale/tailscaled.sock}" \
    "http://local-tailscaled.sock/localapi/v0/files/?waitsec=$wait_seconds"
}

tailscale_ping_json() {
  local ip response code=0
  ip="$(tailscale_status --arg id "$1" '
    include "tailscale"; target($id) | if .Online == true then .TailscaleIPs[0] else "" end
  ')" || return 1
  if [ -z "$ip" ]; then
    printf '{"state":"offline","milliseconds":null,"connection":"offline"}\n'
    return
  fi
  response="$(tailscale_api --max-time 3 --request POST --get --data-urlencode "ip=$ip" --data-urlencode type=disco http://local-tailscaled.sock/localapi/v0/ping 2>/dev/null)" || code=$?
  jq -Rsc --argjson code "$code" '
    (try fromjson catch null) |
    if $code != 0 or type != "object" then
      {state: (if $code == 28 then "timeout" else "unavailable" end), milliseconds:null, connection:"unknown"}
    elif (.Err // "") != "" or (.LatencySeconds | type) != "number" then
      {state:"timeout",milliseconds:null,connection:"unknown"}
    else {state:"reachable", milliseconds:(.LatencySeconds * 1000),
      connection:(if (.PeerRelay // "") != "" then "peer-relay" elif (.Endpoint // "") != "" then "direct"
        elif (.DERPRegionID // 0) != 0 then "relay" else "unknown" end), relay:(.DERPRegionCode // "")} end
  ' <<<"$response"
}

# One file per process lets the shell cancel the actual upload, not a wrapper.
# Eligibility is rechecked at send time, including changes since the panel opened.
tailscale_send_file() {
  local id="$1" file="$2" destination
  case "$file" in /*) ;; *) file="$PWD/$file" ;; esac
  [ -f "$file" ] && [ -r "$file" ] || {
    printf 'Choose a readable regular file\n' >&2
    return 2
  }
  destination="$(tailscale_status --arg id "$id" --arg name "${file##*/}" '
    include "tailscale"; target($id) | select(.TaildropTarget == 1) | @uri "\($id)/\($name)"
  ')" || {
    printf 'Device cannot receive files\n' >&2
    return 1
  }
  exec curl --disable --noproxy '*' --silent --show-error --fail \
    --connect-timeout 3 --max-time 3600 \
    --unix-socket "${DESKTOP_SHELL_TAILSCALE_SOCKET:-/var/run/tailscale/tailscaled.sock}" \
    --upload-file "$file" "http://local-tailscaled.sock/localapi/v0/file-put/$destination"
}

tailscale_file_info() (
  set -o pipefail
  local file
  for file in "$@"; do
    [ -f "$file" ] && [ -r "$file" ] || return 2
  done
  stat -Lc '%s' -- "$@" | jq -nc --args '
    [$ARGS.positional[] | {path: ., name: (split("/") | last), size: input}]
  ' -- "$@"
)

# The chooser owns overwrite confirmation. Publish the complete file atomically,
# then acknowledge the inbox; failed downloads leave the destination untouched.
tailscale_receive_file() (
  local name="$1" target="$2" escaped temporary expected files removed=true
  case "$target" in /*) ;; *)
    printf 'Destination must be an absolute path\n' >&2
    return 2
    ;;
  esac
  files="$(tailscale_api http://local-tailscaled.sock/localapi/v0/files/)" || return 1
  expected="$(jq -er --arg name "$name" '.[]? | select(.Name == $name) | .Size' <<<"$files")" || return 1
  escaped="$(printf '%s' "$name" | jq -sRr '@uri')"
  temporary="$(mktemp -- "${target%/*}/.taildrop.XXXXXXXX")" || return 1
  trap 'rm -f -- "$temporary"' EXIT
  tailscale_api --max-time 3600 --output "$temporary" "http://local-tailscaled.sock/localapi/v0/files/$escaped" || return 1
  [ "$(stat -c '%s' -- "$temporary")" = "$expected" ] || {
    printf 'Incomplete download; file remains in inbox\n' >&2
    return 1
  }
  mv -fT -- "$temporary" "$target" || return 1
  tailscale_api --request DELETE "http://local-tailscaled.sock/localapi/v0/files/$escaped" >/dev/null || removed=false
  jq -nc --arg path "$target" --argjson removed "$removed" '{saved:true,path:$path,inboxRemoved:$removed}'
)

tailscale_control_state() {
  local daemon_state="$1" query_local_api="${2:-true}" state
  case "$daemon_state" in
    inactive)
      printf 'Stopped\n'
      return
      ;;
    deactivating)
      printf 'Stopping\n'
      return
      ;;
    activating)
      printf 'Starting\n'
      return
      ;;
    failed)
      printf 'desktop-shell: tailscaled.service is failed\n' >&2
      return 1
      ;;
    active) ;;
    *)
      printf 'desktop-shell: unsupported tailscaled.service state: %s\n' "$daemon_state" >&2
      return 1
      ;;
  esac
  if [ "$query_local_api" != true ] || ! state="$(tailscale_status 'include "tailscale"; status.BackendState' 2>/dev/null)"; then
    printf 'desktop-shell: Tailscale LocalAPI status is unavailable\n' >&2
    return 1
  fi
  printf '%s\n' "$state"
}

tailscale_control_status_json() {
  jq -L "${BASH_SOURCE[0]%/*}" -nc --arg state "$1" \
    'include "tailscale"; $state | try control_status catch (. + "\n" | halt_error(1))'
}

tailscale_control_command() {
  local action="$1" state daemon_state
  local executable="${DESKTOP_SHELL_TAILSCALE_COMMAND:-tailscale}"
  daemon_state="$(network_service_state tailscaled.service)" || return "$?"
  state="$(tailscale_control_state "$daemon_state")" || return "$?"
  if [ "$action" = status ]; then
    tailscale_control_status_json "$state"
    return
  fi
  case "$state" in
    Starting | Stopping)
      printf 'desktop-shell: Tailscale is already transitioning: %s\n' "$state" >&2
      return 1
      ;;
    Running | NeedsLogin | NeedsMachineAuth | NoState | Stopped) ;;
    *)
      tailscale_control_status_json "$state"
      return
      ;;
  esac
  if ! command -v "$executable" >/dev/null 2>&1; then
    printf 'desktop-shell: the Tailscale CLI is required to toggle this provider\n' >&2
    return 1
  fi
  if [ "$state" = Running ]; then
    timeout --signal=TERM --kill-after=0.2s 10s "$executable" down
  else
    # Starting the daemon requires explicit host authority. A running daemon
    # uses the existing user/operator permissions without elevation.
    if [ "$daemon_state" = inactive ]; then
      run_privileged tailscaled-start || return "$?"
    fi
    timeout --signal=TERM --kill-after=0.2s 20s "$executable" up
  fi
}

tailscale_unavailable_snapshot_json() {
  local peers="$1" state daemon_state control='' code=0
  # When LocalAPI is unavailable, distinguish a stopped daemon from a failure
  # without issuing a second LocalAPI request.
  # shellcheck source=network.sh
  source "${BASH_SOURCE[0]%/*}/network.sh"
  if daemon_state="$(network_service_state tailscaled.service)" &&
    state="$(tailscale_control_state "$daemon_state" false)"; then
    control="$(tailscale_control_status_json "$state")" || code=$?
  else
    code=$?
  fi
  jq -nc --argjson control "${control:-null}" --argjson peers "$peers" '{control: $control, peers: $peers}' || return "$?"
  return "$code"
}

tailscale_command() {
  local action="${1:-status-json}" id file
  if [ "$#" -gt 0 ]; then shift; fi
  case "$action:$#" in
    status-json:0 | peers-json:0 | control-status-json:0) tailscale_snapshot_json "$action" ;;
    inbox-json:1) tailscale_inbox_json "$1" ;;
    ping:1) tailscale_ping_json "$1" ;;
    file-info:*) [ "$#" -gt 0 ] && tailscale_file_info "$@" ;;
    send-file:2) tailscale_send_file "$1" "$2" ;;
    receive:2) tailscale_receive_file "$1" "$2" ;;
    send:*)
      [ "$#" -ge 2 ] || return 2
      id="$1"
      shift
      for file in "$@"; do
        (tailscale_send_file "$id" "$file") || return 1
        jq -nc --arg path "$file" '{sent:true,path:$path}'
      done
      ;;
    *) action_usage tailscale ;;
  esac
}
