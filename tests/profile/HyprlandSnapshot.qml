import QtQuick
import Quickshell.Hyprland

QtObject {
  required property string query
  signal succeeded(var clients)
  signal failed(string reason)
  function request() { Qt.callLater(() => succeeded(Hyprland.clients)); return true; }
}
