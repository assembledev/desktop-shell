import QtQuick
import QtTest
import "../../src/modules/common/HyprlandWindow.js" as HyprlandWindow
import "../../src/modules/common/HyprlandWorkspace.js" as Workspace
import "../../src/modules/window_switcher/SwitcherLayout.js" as SwitcherLayout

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

  function test_single_tiled_window_fills_preview_in_every_layout() {
    const monitor = { width: 2880, height: 1800, scale: 2 };
    const win = { address: "a", at: [0, 37], size: [1440, 863] };
    for (const mode of ["monocle", "dwindle", "scrolling"]) {
      const preview = SwitcherLayout.previewLayout(mode, 280, 189, monitor, [win]);
      compare(preview.tiles.a, { x: 0, y: 0, width: 280, height: 189 });
      compare(preview.extent, 280);
    }
    const floating = { address: "b", at: [360, 225], size: [720, 450], floating: true };
    const preview = SwitcherLayout.previewLayout("dwindle", 288, 180, monitor, [floating]);
    compare(preview.tiles.b, { x: 72, y: 45, width: 144, height: 90 });
  }

  function test_layout_previews() {
    const monitor = { x: 1200, y: 0, width: 2400, height: 1600, scale: 2 };
    const windows = [
      { address: "0xa", at: [600, 0], size: [600, 800] },
      { address: "0xb", at: [1200, 0], size: [600, 800] },
      { address: "0xc", at: [2400, 0], size: [600, 800] },
      { address: "0xd", at: [4500, 0], size: [600, 800], floating: true }
    ];
    const tile = SwitcherLayout.previewLayout("dwindle", 300, 200, monitor, windows);
    const scroll = SwitcherLayout.previewLayout("scrolling", 300, 200, monitor, windows);
    compare(tile.tiles["0xb"].x, 0);
    compare(scroll.tiles["0xb"].width, tile.tiles["0xb"].width);
    compare(scroll.tiles["0xa"].x, 0);
    compare(scroll.viewportX, 150);
    compare(scroll.extent, 600);
    compare(scroll.spans.length, 3);
    compare(SwitcherLayout.revealOffset(scroll.tiles["0xc"].x, 150, scroll.viewportX, 300, scroll.extent), 300);
    compare(SwitcherLayout.monitorSize({ width: 2400, height: 1600, scale: 2, transform: 1 }),
      { width: 800, height: 1200 });

    const stacked = windows.slice(0, 3).map(win => Object.assign({}, win, { at: [1200, 0], size: [1200, 800] }));
    const focus = SwitcherLayout.previewLayout("monocle", 300, 200, monitor, stacked);
    verify(focus.tiles["0xa"].x + focus.tiles["0xa"].width < focus.tiles["0xb"].x);
    verify(focus.tiles["0xc"].x + focus.tiles["0xc"].width > 300);
  }

  function test_sorted_rows_and_saved_layouts() {
    const slots = [{ id: 8, x: 4, y: 1 }, { id: 4, x: 3, y: 0 },
      { id: 1, x: 0, y: 0 }, { id: 2, x: 1, y: 0 }];
    compare(SwitcherLayout.workspaceRows(slots, 2).map(row => row.map(slot => slot.id)),
      [[1, 2], [4], [8]]);
    const saved = SwitcherLayout.savedLayouts("5 scrolling\n3 monocle\n5 dwindle\n0 monocle\n8 master\n");
    compare(saved[5], "dwindle");
    compare(saved[3], "monocle");
    compare(saved[0], undefined);
    compare(saved[8], undefined);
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
