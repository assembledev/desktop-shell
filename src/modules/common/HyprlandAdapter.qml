import QtQuick
import Quickshell.Hyprland

QtObject {
  function luaString(value) {
    return '"' + String(value).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
  }

  function focusWorkspace(workspace, outputName) {
    const id = Number(workspace);
    if (!outputName || !Number.isInteger(id) || id <= 0)
      return;

    // Resolve ownership and select the output in one compositor request.
    Hyprland.dispatch(`function()
      local monitor = hl.get_monitor(${luaString(outputName)})
      local workspace = hl.get_workspace(${id})
      if not monitor or (workspace and workspace.monitor and workspace.monitor.name ~= monitor.name) then return end
      if hl.get_active_monitor().name ~= monitor.name then
        hl.dispatch(hl.dsp.focus({ monitor = monitor }))
      end
      hl.dispatch(hl.dsp.focus({ workspace = ${id} }))
    end`);
  }

  function focusWindow(address) {
    Hyprland.dispatch("hl.dsp.focus({ window = " + luaString("address:" + address) + " })");
  }

  function moveWorkspaceToMonitor(workspace, outputName) {
    const id = Number(workspace);
    if (Number.isInteger(id) && id > 0 && outputName)
      Hyprland.dispatch("hl.dsp.workspace.move({ workspace = " + id + ", monitor = " + luaString(outputName) + " })");
  }

  function focusDirection(direction) {
    const cycle = direction === "l" || direction === "u" ? "cycleprev" : "cyclenext";
    Hyprland.dispatch(`function()
      local workspace = hl.get_active_special_workspace() or hl.get_active_workspace()
      if workspace and workspace.tiled_layout == "monocle" then
        hl.dispatch(hl.dsp.layout(${luaString(cycle)}))
      else
        hl.dispatch(hl.dsp.focus({ direction = ${luaString(direction)} }))
      end
    end`);
  }

  function moveWindowToWorkspace(address, workspace) {
    Hyprland.dispatch("hl.dsp.window.move({ workspace = " + Number(workspace)
                        + ", follow = false, window = " + luaString("address:" + address) + " })");
  }

  function desktopEntryIdIsValid(entryId) {
    return /^[A-Za-z0-9_.+-]+\.desktop$/.test(String(entryId || ""));
  }

  function launchDesktopEntry(entryId) {
    const fileId = String(entryId || "");
    if (!desktopEntryIdIsValid(fileId))
      return false;

    Hyprland.dispatch("hl.dsp.exec_cmd(" + luaString("uwsm app -- " + fileId) + ")");
    return true;
  }

  function launchDesktopEntryInWorkspace(entryId, workspace) {
    const fileId = String(entryId || "");
    const workspaceId = Number(workspace);
    if (!desktopEntryIdIsValid(fileId)
        || !Number.isInteger(workspaceId)
        || workspaceId <= 0)
      return false;

    Hyprland.dispatch("hl.dsp.exec_cmd("
                        + luaString("uwsm app -- " + fileId)
                        + ", { workspace = " + luaString(workspaceId + " silent")
                        + ", no_initial_focus = true })");
    return true;
  }

  function swapWindow(address, targetAddress) {
    focusWindow(address);
    Hyprland.dispatch("hl.dsp.window.swap({ target = " + luaString("address:" + targetAddress) + " })");
  }

  function closeWindow(address) {
    Hyprland.dispatch("hl.dsp.window.close({ window = " + luaString("address:" + address) + " })");
  }
}
