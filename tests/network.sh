#!/usr/bin/env bash
set -euo pipefail
source_root="${1:?source root is required}"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
# shellcheck source=../src/backend/lib/network.sh
source "$source_root/src/backend/lib/network.sh"
export DESKTOP_SHELL_SYS_ROOT="$test_root/sys"
mkdir -p "$DESKTOP_SHELL_SYS_ROOT/class/net/wlan0/statistics" "$DESKTOP_SHELL_SYS_ROOT/class/net/eth0/statistics"
printf '1000\n' >"$DESKTOP_SHELL_SYS_ROOT/class/net/wlan0/statistics/rx_bytes"
printf '2000\n' >"$DESKTOP_SHELL_SYS_ROOT/class/net/wlan0/statistics/tx_bytes"
printf '1000\n' >"$DESKTOP_SHELL_SYS_ROOT/class/net/eth0/speed"
export PATH="$test_root:$PATH"
export fixture_routes='[{"dev":"wlan0","metric":100},{"dev":"eth0","metric":200},{"dev":"vpn0","metric":0}]'
export fixture_routes6='[]'
export fixture_nm
fixture_nm="$(jq -nc '
  def props: with_entries(.value |= {data: .});
  def address($addr): {address: $addr} | props;
  {data: [{
    "/wifi": {
      "org.freedesktop.NetworkManager.Device": ({Interface:"wlan0", DeviceType:2, State:100,
        Ip4Config:"/ip4", Ip6Config:"/ip6", ActiveConnection:"/active"} | props),
      "org.freedesktop.NetworkManager.Device.Wireless": ({ActiveAccessPoint:"/ap", Bitrate:866700} | props)
    },
    "/active": {"org.freedesktop.NetworkManager.Connection.Active": ({Id:"Cafe: Lab"} | props)},
    "/ap": {"org.freedesktop.NetworkManager.AccessPoint": ({Frequency:5300} | props)},
    "/ip4": {"org.freedesktop.NetworkManager.IP4Config": ({Gateway:"192.0.2.1",
      AddressData:[address("192.0.2.24")], NameserverData:[address("192.0.2.53")]} | props)},
    "/ip6": {"org.freedesktop.NetworkManager.IP6Config": ({Gateway:"fe80::1",
      AddressData:[address("2001:db8::24"),address("fe80::24")],
      Nameservers:[[32,1,13,184,0,0,0,0,0,0,0,0,0,0,0,83]]} | props)},
    "/eth": {"org.freedesktop.NetworkManager.Device": ({Interface:"eth0", DeviceType:1, State:100} | props)},
    "/vpn": {"org.freedesktop.NetworkManager.Device": ({Interface:"vpn0", DeviceType:16, State:100} | props)}
  }]}')"
printf '#!%s\n[ -n "$fixture_nm" ] || exit 1\necho "$fixture_nm"\n' "$(command -v bash)" >"$test_root/busctl"
printf '#!%s\nif [ "$2" = -4 ]; then echo "$fixture_routes"; else echo "$fixture_routes6"; fi\n' "$(command -v bash)" >"$test_root/ip"
chmod +x "$test_root/busctl" "$test_root/ip"
snapshot() { bash "$source_root/src/backend/desktop-shell.sh" network snapshot "$@"; }

snapshot link | jq -e '.connected and .interface == "wlan0" and .type == "wifi" and .detailed == false and .rxBytes == null' >/dev/null
snapshot details | jq -e '
  .connection == "Cafe: Lab" and .ipv4 == ["192.0.2.24"] and .ipv6 == ["2001:db8::24"]
  and .gateway == "192.0.2.1" and .gateway6 == "fe80::1"
  and .dns == ["192.0.2.53", "2001:db8::53"] and .frequencyMHz == 5300 and .linkMbps == 866.7
  and .rxBytes == 1000 and .txBytes == 2000' >/dev/null
fixture_routes='[{"dev":"eth0","metric":10},{"dev":"wlan0","metric":100}]'
snapshot details | jq -e '.type == "ethernet" and .interface == "eth0" and .linkMbps == 1000 and .rxBytes == null
  and .ipv4 == [] and .ipv6 == [] and .dns == []' >/dev/null
fixture_routes='[{"dev":"vpn0","metric":0}]'
fixture_routes6='[{"dev":"wlan0","metric":100}]'
snapshot link | jq -e '.interface == "wlan0"' >/dev/null
fixture_routes='[{"dev":"eth0","metric":200}]'
snapshot link | jq -e '.interface == "eth0"' >/dev/null
fixture_routes='[]'
fixture_routes6='[]'
snapshot link | jq -e '.type == "ethernet"' >/dev/null
fixture_nm="$(jq -c 'del(.data[0]["/eth"]) | .data[0]["/wifi"]["org.freedesktop.NetworkManager.Device"].State.data = 30' <<<"$fixture_nm")"
snapshot details | jq -e '.available and (.connected | not) and .interface == "" and (has("ipv4") | not)' >/dev/null
fixture_nm=
snapshot details | jq -e '(.available | not) and (.connected | not)' >/dev/null

fixture_ping_status=0
ping() {
  [ "$*" = '-n -c 1 -W 1 -w 2 1.1.1.1' ] || return 2
  if [ "$fixture_ping_status" -eq 0 ]; then printf '64 bytes: time=12.34 ms\n'; fi
  return "$fixture_ping_status"
}
network_ping_json | jq -e '.target == "1.1.1.1" and .state == "reachable" and .milliseconds == 12.34' >/dev/null
fixture_ping_status=1
network_ping_json | jq -e '.state == "timeout" and .milliseconds == null' >/dev/null
fixture_ping_status=2
network_ping_json | jq -e '.state == "unavailable" and .milliseconds == null' >/dev/null

fixture_public_status=0
fixture_public_ip='203.0.113.24'
curl() {
  [ "$*" = '--disable --fail --silent --proto =https --ipv4 --connect-timeout 2 --max-time 4 --retry 1 --retry-delay 1 --retry-max-time 8 --retry-connrefused --max-filesize 64 https://ip.me' ] || return 2
  printf '%s\n' "$fixture_public_ip"
  return "$fixture_public_status"
}
network_public_ip_json | jq -e '.state == "ready" and .address == "203.0.113.24"' >/dev/null
fixture_public_ip=$'  198.51.100.5\r\n'
network_public_ip_json | jq -e '.state == "ready" and .address == "198.51.100.5"' >/dev/null
for fixture_public_ip in '999.0.0.1' '1.2.3' '1.2.3.4.5' '<html>oops</html>' '' '2001:db8::1'; do
  network_public_ip_json | jq -e '.state == "unavailable" and .address == "" and .error == "invalid-response"' >/dev/null
done
fixture_public_ip='203.0.113.24'
for fixture_public_status in 6 7 22 28 60; do
  case "$fixture_public_status" in
    6) expected_error=dns ;;
    7) expected_error=connection ;;
    22) expected_error=service ;;
    28) expected_error=timeout ;;
    60) expected_error=tls ;;
  esac
  network_public_ip_json | jq -e --arg error "$expected_error" '.state == "unavailable" and .address == "" and .error == $error' >/dev/null
done
fixture_public_status=0
network_public_ip_json | jq -e '.state == "ready" and .address == "203.0.113.24" and .error == null' >/dev/null
