import QtQuick
import QtTest
import "../../src/modules/common/HyprlandWindow.js" as HyprlandWindow
import "../../src/modules/common/HyprlandWorkspace.js" as Workspace

TestCase {
  name: "SwitcherWorkspaceIndex"

  function test_monitor_ownership_and_unassigned_slots() {
    const configured = [
      { id: 3, label: "chat", x: 2, y: 1 },
      { id: 1, label: "web", x: 0, y: 0 },
      { id: 2, label: "code", x: 1, y: 0 }
    ];
    const left = { name: "left" }, right = { name: "right" };
    const live = [{ id: 1, monitor: left }, { id: 3, monitor: right },
      { id: 9, monitor: right }, { id: 7, monitor: left }, { id: -1, monitor: left }];
    const ids = output => Workspace.items(configured, live, output).map(slot => slot.id);
    compare(ids("left"), [1, 2, 7]);
    compare(ids("right"), [3, 2, 9]);
    compare(ids(), [3, 1, 2, 7, 9]);
    const all = Workspace.items(configured, live);
    compare(all[0], { id: 3, label: "chat", x: 2, y: 1, output: "right" });
    compare(all[3], { id: 7, label: "7", x: 3, y: 0, output: "left" });

    live[0].monitor = right;
    live.splice(1, 1);
    compare(ids("left"), [3, 2, 7]);
    compare(ids("right"), [3, 1, 2, 9]);
  }

  QtObject {
    id: state

    property var windows: []
    property var workspaces: [1, 2]
    readonly property var index: HyprlandWindow.indexWindowsByWorkspace(windows, validWindow)

    function validWindow(win) {
      const workspace = Number(win?.workspace?.id || 0);
      return String(win?.address || "").length > 0 && workspaces.indexOf(workspace) >= 0 && !win?.hidden;
    }
  }

  function test_preserves_membership_and_window_order() {
    const first = { address: "0xb", workspace: { id: "2" } };
    const second = { address: "0xa", workspace: { id: 2 } };
    const ignored = { address: "0xc", workspace: { id: 3 } };
    state.windows = [first, null, { workspace: { id: 2 } },
      { address: "0xd", workspace: { id: 2 }, hidden: true }, ignored, second];

    compare(state.index[2], [first, second]);
    compare(state.index[3], undefined);
    const initial = state.index;
    verify(state.index === initial);

    state.workspaces = [1, 3];
    compare(state.index[2], undefined);
    compare(state.index[3], [ignored]);
    verify(state.index !== initial);

    state.windows = [];
    compare(state.index[3], undefined);
    state.workspaces = [1, 2];
  }
}
