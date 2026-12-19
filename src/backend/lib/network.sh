#!/usr/bin/env bash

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
