def control_status:
  . as $state
  | {text: (if $state == "Starting" or $state == "Stopping" then "Tail…" else "Tail" end),
     active: ($state == "Running"),
     login: ($state == "NeedsLogin" or $state == "NeedsMachineAuth"),
     tooltip: (if $state == "Running" then "Tailscale is running"
       elif $state == "NeedsLogin" or $state == "NeedsMachineAuth" then "Tailscale needs authentication"
       elif $state == "NoState" or $state == "Stopped" then "Tailscale is stopped"
       elif $state == "Starting" then "Tailscale is starting"
       elif $state == "Stopping" then "Tailscale is stopping"
       elif $state == "InUseOtherUser" then error("desktop-shell: Tailscale is owned by another local user")
       else error("desktop-shell: unsupported Tailscale backend state: " + $state) end)};

def status:
  select(length == 1) | .[0] | select(.BackendState | type == "string");

def target($id):
  status | select(.BackendState == "Running") | .Peer[]?
  | select(.ID == $id and .ShareeNode != true);

def peer:
  {id: .ID, name: (if (.DNSName // "") != "" then (.DNSName | split(".")[0]) else .HostName end),
   hostname: (.HostName // ""), dnsName: ((.DNSName // "") | rtrimstr(".")), os: (.OS // ""),
   addresses: (.TailscaleIPs // []), tags: (.Tags // []), online: (.Online == true), lastSeen: (.LastSeen // ""),
   expired: (.Expired == true), canSend: (.TaildropTarget == 1),
   connection: (if .Online != true then "offline" elif .Active != true then "idle"
     elif (.PeerRelay // "") != "" then "peer-relay" elif (.CurAddr // "") != "" then "direct"
     elif (.Relay // "") != "" then "relay" else "unknown" end), relay: (.Relay // "")};

def snapshot($control):
  status as $status |
  ($status.BackendState == "Running") as $connected |
  {available: true, connected: $connected, state: $status.BackendState,
   self: ($status.Self | peer),
   peers: (if $connected then [$status.Peer[]? | select(.ShareeNode != true) | peer]
     | sort_by([if .online then 0 else 1 end, (.name | ascii_downcase), .id]) else [] end),
   files: [], inboxAvailable: false} as $peers |
  if $control then
    {control: (try ($status.BackendState | control_status) catch {error:.}), peers: $peers}
  else $peers end;
