#!/usr/bin/env bash

bluetooth_status_json() {
  { bluetoothctl show 2>/dev/null || true; } |
    jq -Rs '
      split("\n") as $lines
      | ([$lines[] | capture("^Controller (?<address>[[:xdigit:]]{2}(:[[:xdigit:]]{2}){5})( |$)").address][0] // "") as $controller
      | (reduce ($lines[] | capture("^\\s*(?<key>[^:]+):\\s*(?<value>.*)$")) as $field
          ({}; if has($field.key) then . else .[$field.key] = $field.value end)) as $properties
      | {
          available: ($controller != ""),
          enabled: ($properties.Powered == "yes"),
          discoverable: ($properties.Discoverable == "yes"),
          pairable: ($properties.Pairable == "yes"),
          discovering: ($properties.Discovering == "yes"),
          controller: $controller,
          alias: ($properties.Alias // "")
        }
    '
}

bluetooth_devices_json() {
  {
    bluetoothctl devices 2>/dev/null || true
    bluetoothctl devices Paired 2>/dev/null || true
    bluetoothctl devices Connected 2>/dev/null || true
  } |
    awk '
      $1 == "Device" && $2 ~ /^[[:xdigit:]]{2}(:[[:xdigit:]]{2}){5}$/ && !seen[$2]++ {
        print $2;
      }
    ' |
    while IFS= read -r address; do
      info="$(bluetoothctl info "$address" 2>/dev/null || true)"
      [ -n "$info" ] || continue

      printf '%s\0%s\0' "$address" "$info"
    done |
    jq -Rs '
      def properties:
        reduce (split("\n")[] | capture("^\\s*(?<key>[^:]+):\\s*(?<value>.*)$")) as $field
          ({}; if has($field.key) then . else .[$field.key] = $field.value end);
      def measurement:
        ((capture("\\((?<number>-?[0-9]+)\\)") // capture("^(?<number>-?[0-9]+)")).number | tonumber) // null;
      split("\u0000")[:-1] as $items
      | [range(0; $items | length; 2) as $i
          | ($items[$i + 1] | properties) as $device
          | (($device.RSSI // "") | measurement) as $rssi
          | {
              address: $items[$i],
              name: ([$device.Alias, $device.Name, $items[$i]] | map(select(. != null and . != "")) | first),
              icon: ($device.Icon // ""),
              paired: ($device.Paired == "yes"),
              trusted: ($device.Trusted == "yes"),
              connected: ($device.Connected == "yes"),
              rssi: $rssi,
              signal: (if $rssi == null then null else ([0, ([100, (($rssi + 100) * 2)] | min)] | max) end),
              battery: (($device["Battery Percentage"] // "") | measurement)
            }]
      | sort_by((.connected | not), (.paired | not), (.name | ascii_downcase))
    '
}

bluetooth_require_address() {
  address="$1"
  if ! printf '%s\n' "$address" | grep -Eq '^[[:xdigit:]]{2}(:[[:xdigit:]]{2}){5}$'; then
    printf 'Invalid Bluetooth address\n' >&2
    return 2
  fi
}

bluetooth_set_adapter_property() {
  local property="$1" value="$2" output status

  if output="$(timeout --signal=TERM --kill-after=0.2s 1s bluetoothctl "$property" "$value" 2>&1)"; then
    return 0
  else
    status=$?
  fi
  printf 'desktop-shell: could not set Bluetooth %s %s (exit %s)\n' "$property" "$value" "$status" >&2
  if [ -n "$output" ]; then
    printf '%s\n' "$output" >&2
  fi
  return 1
}

bluetooth_private_mode() {
  local failed=0
  bluetooth_set_adapter_property discoverable off || failed=1
  bluetooth_set_adapter_property pairable off || failed=1
  return "$failed"
}

bluetooth_has_rfkill() {
  [ -n "$(rfkill --noheadings --output ID list bluetooth 2>/dev/null)" ]
}

bluetooth_power_on() {
  local attempt state
  if ! bluetooth_has_rfkill; then
    bluetoothctl power on
    return
  fi

  rfkill unblock bluetooth || return
  # BlueZ may already be powering up after unblock. Wait for a stable
  # state before changing privacy settings or requesting power ourselves.
  for ((attempt = 0; attempt < 40; attempt++)); do
    state="$(bluetoothctl show | awk '$1 == "PowerState:" { print $2; exit }')"
    case "$state" in
      on) return 0 ;;
      off-enabling | on-disabling | off-blocked) sleep 0.05 ;;
      *)
        bluetoothctl power on
        return
        ;;
    esac
  done
  printf 'Bluetooth adapter did not finish powering on (%s)\n' "$state" >&2
  return 1
}

bluetooth_pairing_mode() {
  bluetooth_set_adapter_property pairable on && bluetooth_set_adapter_property discoverable on
}

bluetooth_pairing_session() {
  bluetooth_pairing_session_cleanup() {
    local result=$?
    trap - EXIT HUP INT TERM
    bluetooth_private_mode || exit 1
    exit "$result"
  }

  trap bluetooth_pairing_session_cleanup EXIT
  trap 'exit 0' HUP INT TERM

  bluetooth_pairing_mode || exit 1
  printf 'ready\n'

  while IFS= read -r request; do
    [ "$request" = close ] && break
  done
}
