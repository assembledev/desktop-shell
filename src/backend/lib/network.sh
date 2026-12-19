#!/usr/bin/env bash

network_control_run_argv() {
  local provider="$1" key="$2" command_reader_pid
  shift 2
  local -a network_argv
  # The provider was validated as a complete mode before any command runs.
  # NUL preserves empty/multiline arguments without interpreting shell code.
  mapfile -d '' -t network_argv < <(jq -j --arg key "$key" '.[$key][] + "\u0000"' <<<"$provider")
  command_reader_pid=$!
  wait "$command_reader_pid" || return 2
  [ "${#network_argv[@]}" -gt 0 ] || return 2
  "${network_argv[@]}" "$@"
}

network_service_state() {
  local unit="$1" state command_status
  if state="$(timeout --signal=TERM --kill-after=0.2s 2s systemctl is-active -- "$unit" 2>&1)"; then
    :
  else
    command_status=$?
    case "$state" in
      inactive | failed | activating | deactivating) ;;
      *)
        printf 'desktop-shell: could not read %s state: %s\n' "$unit" "${state:-exit $command_status}" >&2
        return "$command_status"
        ;;
    esac
  fi
  printf '%s\n' "$state"
}

network_service_control() {
  local provider="$1" action="$2" unit label state key
  unit="$(jq -r '.unit' <<<"$provider")"
  label="$(jq -r '.label // .id' <<<"$provider")"
  state="$(network_service_state "$unit")" || return "$?"
  if [ "$action" = status ]; then
    jq -nc --arg state "$state" --arg label "$label" '
      {text: ($label + (if $state == "failed" then "!"
          elif $state == "activating" or $state == "deactivating" then "…" else "" end)),
       active: ($state == "active"), login: ($state == "failed"),
       tooltip: ($label + (if $state == "active" then " is active"
          elif $state == "inactive" then " is inactive"
          elif $state == "activating" then " is connecting"
          elif $state == "deactivating" then " is disconnecting"
          elif $state == "failed" then " failed; click to retry"
          else error("unsupported service state: " + $state) end))}
    '
    return
  fi
  case "$state" in
    active) key=stopCommand ;;
    inactive) key=startCommand ;;
    failed) key=retryCommand ;;
    activating | deactivating)
      printf 'desktop-shell: %s is already transitioning: %s\n' "$unit" "$state" >&2
      return 1
      ;;
    *)
      printf 'desktop-shell: unsupported %s state: %s\n' "$unit" "$state" >&2
      return 1
      ;;
  esac
  network_control_run_argv "$provider" "$key"
}

network_control_command() {
  local control_id="$1" action="$2" profile_id="${3:-}" provider mode snapshot
  [[ "$control_id" =~ ^[A-Za-z0-9_.-]+$ ]] || return 2
  case "$action" in
    status | toggle) [ "$#" -eq 2 ] || return 2 ;;
    select) [ "$#" -eq 3 ] && [[ "$profile_id" =~ ^[A-Za-z0-9_.-]+$ ]] || return 2 ;;
    *) return 2 ;;
  esac
  # Raw JSON and Home Manager configurations share the same complete modes.
  # Validate every argv before executing anything, including an apparent prefix.
  if ! provider="$(jq -ce --arg id "$control_id" '
    def empty_command: . == null or . == [];
    def argv:
      type == "array" and length > 0 and all(.[]; type == "string" and (contains("\u0000") | not)) and .[0] != "";
    [.bar.networkControls[]? | select(.id == $id)]
    | if length == 1 then .[0] else error("missing or duplicate provider") end
    | if ((.selectCommand | empty_command) or (.selectCommand | argv)) | not then error("invalid select command")
      elif (.statusCommand | argv) and (.toggleCommand | argv) and .unit == null
         and (.startCommand | empty_command) and (.stopCommand | empty_command) and (.retryCommand | empty_command)
      then . + {_mode: "command"}
      elif (.statusCommand | empty_command) and (.toggleCommand | empty_command)
           and (.selectCommand | empty_command) then
        if .id == "tailscale" and .unit == null
           and (.startCommand | empty_command) and (.stopCommand | empty_command) and (.retryCommand | empty_command)
        then . + {_mode: "tailscale"}
        elif (.unit | type == "string" and length > 0 and (contains("\u0000") | not))
           and (.startCommand | argv) and (.stopCommand | argv) and (.retryCommand | argv)
        then . + {_mode: "service"}
        else error("incomplete built-in provider") end
      else error("incomplete custom provider") end
  ' "$desktop_shell_config")"; then
    printf 'desktop-shell: network control %s has invalid provider configuration\n' "$control_id" >&2
    return 2
  fi
  mode="$(jq -r '._mode' <<<"$provider")"
  if [ "$action" = select ]; then
    [ "$mode" = command ] && jq -e '.selectCommand | length > 0' >/dev/null <<<"$provider" || return 2
    snapshot="$(network_control_run_argv "$provider" statusCommand)" || return "$?"
    # The provider owns policy; the shell dispatches only an advertised,
    # unambiguous ID and never interprets IDs or argv as shell source.
    if ! jq -e --arg id "$profile_id" '
      .profiles | type == "array" and length > 0
      and all(.[]; type == "object" and (.id | type == "string" and test("^[A-Za-z0-9_.-]+$"))
        and (.label | type == "string" and length > 0))
      and ([.[].id] | length == (unique | length))
      and any(.[]; .id == $id)
    ' >/dev/null <<<"$snapshot"; then
      printf 'desktop-shell: network control %s returned invalid or unknown profile %s\n' "$control_id" "$profile_id" >&2
      return 2
    fi
    network_control_run_argv "$provider" selectCommand "$profile_id"
    return
  fi
  case "$mode" in
    command) network_control_run_argv "$provider" "${action}Command" ;;
    service) network_service_control "$provider" "$action" ;;
    tailscale)
      # Load the existing LocalAPI owner only for an explicitly selected provider.
      # shellcheck source=tailscale.sh
      source "${BASH_SOURCE[0]%/*}/tailscale.sh"
      tailscale_control_command "$action"
      ;;
  esac
}

# Choose a connected physical uplink from the main routing table. Policy-routed
# VPNs must not replace the Wi-Fi/Ethernet identity or its local addresses.
network_snapshot_json() {
  local mode="${1:-link}" devices routes4 routes6 selected interface kind
  local properties='' link='' frequency='' speed='' rx='' tx='' sys_root
  case "$mode" in link | details) ;; *) return 2 ;; esac
  if ! devices="$(nmcli --wait 2 --terse --escape no --fields DEVICE,TYPE,STATE device status 2>/dev/null)"; then
    printf '{"available":false,"connected":false,"interface":"","type":""}\n'
    return
  fi
  routes4="$(ip -j -4 route show default 2>/dev/null)" || routes4='[]'
  routes6="$(ip -j -6 route show default 2>/dev/null)" || routes6='[]'
  selected="$(jq -Rsr --argjson routes4 "$routes4" --argjson routes6 "$routes6" '
    def metric($routes; $interface):
      [$routes[] | select(.dev == $interface) | (.metric // 0)] | min;
    [split("\n")[] | split(":")
      | select(length >= 3 and (.[1] == "wifi" or .[1] == "ethernet") and (.[2] | startswith("connected")))
      | {interface: .[0], type: .[1]}]
    | sort_by(
      .interface as $interface |
      metric($routes4; $interface) as $ipv4 |
      metric($routes6; $interface) as $ipv6 |
      [if $ipv4 != null then 0 elif $ipv6 != null then 1 else 2 end,
       ($ipv4 // $ipv6 // 0), (if .type == "ethernet" then 0 else 1 end), .interface]
    ) | first // empty | .interface + ":" + .type
  ' <<<"$devices")"
  if [ -z "$selected" ]; then
    printf '{"available":true,"connected":false,"interface":"","type":""}\n'
    return
  fi
  IFS=: read -r interface kind <<<"$selected"
  if [ "$mode" = details ]; then
    # Split at the first colon only. IPv6 and connection names can contain
    # colons; --escape no keeps their values literal rather than backslashed.
    if ! properties="$(nmcli --wait 2 --terse --escape no --fields GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS device show "$interface" 2>/dev/null)"; then
      printf '{"available":true,"connected":false,"interface":"","type":""}\n'
      return
    fi
    if [ "$kind" = wifi ]; then
      link="$(iw dev "$interface" link 2>/dev/null)" || link=''
      IFS=: read -r frequency speed <<<"$(awk '
        $1 == "freq:" {freq = $2}
        $1 == "tx" && $2 == "bitrate:" && $4 == "MBit/s" {rate = $3}
        END {print freq ":" rate}
      ' <<<"$link")"
    fi
    sys_root="${DESKTOP_SHELL_SYS_ROOT:-/sys}"
    if [ "$kind" = ethernet ] && [ -r "$sys_root/class/net/$interface/speed" ]; then
      read -r speed 2>/dev/null <"$sys_root/class/net/$interface/speed" || speed=''
    fi
    if [ -r "$sys_root/class/net/$interface/statistics/rx_bytes" ]; then
      read -r rx <"$sys_root/class/net/$interface/statistics/rx_bytes" || rx=''
      read -r tx <"$sys_root/class/net/$interface/statistics/tx_bytes" || tx=''
    fi
  fi
  jq -nc --arg interface "$interface" --arg type "$kind" --arg properties "$properties" --arg mode "$mode" \
    --arg frequency "$frequency" --arg speed "$speed" --arg rx "$rx" --arg tx "$tx" '
    def positive: tonumber? | select(. > 0);
    def counter: tonumber? | select(. >= 0);
    def details:
      [split("\n")[] | capture("^(?<key>[^:]+):(?<value>.*)$") | select(.value != "" and .value != "--")] as $fields |
      def values($prefix): [$fields[] | select(.key | startswith($prefix)) | .value];
      {connection: (values("GENERAL.CONNECTION") | first // ""),
       ipv4: (values("IP4.ADDRESS[") | map(split("/")[0])),
       ipv6: (values("IP6.ADDRESS[") | map(split("/")[0] | select(startswith("fe80:") | not))),
       gateway: (values("IP4.GATEWAY") | first // ""),
       gateway6: (values("IP6.GATEWAY") | first // ""),
       dns: (values("IP4.DNS[") + values("IP6.DNS["))};
    { $interface, $type } + (if $mode == "details" then $properties | details else {} end)
    + {available: true, connected: true, detailed: ($mode == "details"),
      frequencyMHz: ($frequency | positive // null), linkMbps: ($speed | positive // null),
      rxBytes: ($rx | counter // null), txBytes: ($tx | counter // null)}
  '
}

network_ping_json() {
  local output status=0 milliseconds=''
  output="$(LC_ALL=C ping -n -c 1 -W 1 -w 2 1.1.1.1 2>/dev/null)" || status=$?
  if [ "$status" -eq 0 ]; then
    milliseconds="$(awk -F 'time[=<]' 'NF > 1 {split($2, value, " "); print value[1]; exit}' <<<"$output")"
  fi
  jq -nc --arg milliseconds "$milliseconds" --argjson status "$status" '
    {target: "1.1.1.1", milliseconds: ($milliseconds | tonumber? // null),
     state: (if $status == 1 then "timeout" elif $status == 0 and $milliseconds != "" then "reachable" else "unavailable" end)}
  '
}

# Query the current IPv4 egress through normal routing, including VPNs. The
# popover owns the lookup lifecycle; this helper does not cache or schedule it.
network_public_ip_json() {
  local address='' status=0
  address="$(curl --disable --fail --silent --proto '=https' --ipv4 --connect-timeout 2 --max-time 4 --retry 1 --retry-delay 1 --retry-max-time 8 --retry-connrefused --max-filesize 64 https://ip.me 2>/dev/null)" || status=$?
  if [ "$status" -ne 0 ]; then address=''; fi
  jq -nc --arg address "$address" --argjson status "$status" '
    ($address | gsub("^\\s+|\\s+$"; "")) as $ip |
    (if ($ip | test("^([0-9]{1,3}\\.){3}[0-9]{1,3}$")) then
      ($ip | split(".") | all(.[]; tonumber <= 255)) else false end) as $valid |
    {state: (if $valid then "ready" else "unavailable" end), address: (if $valid then $ip else "" end),
     error: (if $valid then null elif $status == 0 then "invalid-response"
       elif $status == 28 then "timeout" elif $status == 6 then "dns"
       elif $status == 60 then "tls" elif $status == 22 then "service" else "connection" end)}
  '
}
