import QtQuick
import Quickshell.Hyprland

QtObject {
  function launchDesktopEntryInWorkspace(id, workspace) {
    Hyprland.launches = Hyprland.launches.concat([{id, workspace}]);
    return true;
  }
  function moveWindowToWorkspace(address, workspace) {
    Qt.callLater(function() {
      Hyprland.clients = Hyprland.clients.map(function(client) {
        return client.address === address ? Object.assign({}, client, {workspace: {id: workspace}}) : client;
      });
      Hyprland.rawEvent({name: "movewindowv2", data: address + "," + workspace + "," + workspace});
    });
  }
}
