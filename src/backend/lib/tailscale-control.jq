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
