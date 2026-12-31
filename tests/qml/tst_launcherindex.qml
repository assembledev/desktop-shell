import QtQuick
import QtTest
import "../../src/modules/common/HyprlandWindow.js" as HyprlandWindow
import "../../src/modules/launcher/LauncherSearch.js" as Search

TestCase {
  name: "LauncherWindowIndex"

  function indexWindows(apps, clients) {
    return Search.indexWindows(Search.prepareApplications(apps), clients);
  }

  QtObject {
    id: snapshot
    signal succeeded(var clients)
    property list<var> clients: []
    property var manageable: []
    onSucceeded: function(clients) { manageable = Search.manageableClients(clients); }
  }

  function test_toplevel_snapshot_normalizes_address_and_prefers_live_workspace() {
    const snapshot = HyprlandWindow.dataForToplevel({
      address: "ABC123",
      workspace: { id: 5, name: "5" },
      lastIpcObject: {
        address: "0xabc123",
        class: "editor",
        workspace: { id: 2, name: "2" }
      }
    });
    compare(snapshot.address, "0xabc123");
    compare(snapshot.workspace.id, 5);
    compare(snapshot.workspace.name, "5");
  }

  function test_desktop_suffix_in_entry_basename_is_preserved() {
    compare(Search.desktopEntryFileId({ id: "org.example.desktop" }), "org.example.desktop.desktop");
  }

  function test_usage_history_merges_launches_without_losing_disk_state() {
    const disk = {
      "editor.desktop": { launchCount: 4, lastLaunch: 100 },
      "browser.desktop": { launchCount: 2, lastLaunch: 80 }
    };
    let pending = Search.recordUsage({}, "editor.desktop", 120);
    pending = Search.recordUsage(pending, "org.example.desktop.desktop", 121);
    const merged = Search.mergeUsageHistory(disk, pending);
    compare(merged["editor.desktop"].launchCount, 5);
    compare(merged["editor.desktop"].lastLaunch, 120);
    compare(merged["browser.desktop"].launchCount, 2);
    compare(merged["org.example.desktop.desktop"].launchCount, 1);
  }

  function test_snapshot_signal_preserves_manageable_clients() {
    const clients = [
      { address: "0x1", mapped: true, hidden: false },
      { address: "0x2", hidden: true },
      { address: "0x3", mapped: false },
      { address: "" },
      null,
      { address: "0x4" }
    ];
    snapshot.clients = clients;
    compare(Search.manageableClients(snapshot.clients), [clients[0], clients[5]]);
    snapshot.succeeded(snapshot.clients);
    compare(snapshot.manageable, [clients[0], clients[5]]);
    snapshot.succeeded([]);
    compare(snapshot.manageable, []);
    compare(Search.manageableClients(null), []);
  }

  function test_all_matching_apps_keep_counts_but_focus_uses_strongest_identity() {
    const apps = [
      { id: "by-exec", execString: "env FLAG=1 /bin/editor %U" },
      { id: "editor" },
      { id: "by-startup", startupClass: "Editor" }
    ];
    const win = { address: "0x1", class: "editor" };
    const index = indexWindows(apps, [win]);
    for (const app of apps)
      compare(index.windowCounts[Search.desktopEntryFileId(app)], 1);
    compare(index.focusCandidates.length, 1);
    compare(index.focusCandidates[0].entry.id, "by-startup");
  }

  function test_equal_scores_preserve_app_order_and_unknown_windows() {
    const apps = [{ id: "first", startupClass: "editor" }, { id: "second", startupClass: "editor" }];
    const clients = [
      { address: "0x1", class: "editor" },
      { address: "0x2", class: "unknown", title: "A window" }
    ];
    const index = indexWindows(apps, clients);
    compare(index.focusCandidates[0].entry.id, "first");
    compare(index.focusCandidates[1].entry.name, "unknown");
    compare(index.focusCandidates[1].window.address, "0x2");
    const results = Search.focusEntries(index, "", false, null, null, null);
    compare(results.map(row => row.canLaunch), [true, false]);
  }

  function test_initial_class_and_unrelated_titles() {
    const apps = [{ id: "editor" }];
    const clients = [
      { address: "0x1", class: "changed", initialClass: "editor" },
      { address: "0x2", class: "browser", title: "editor" }
    ];
    const index = indexWindows(apps, clients);
    compare(index.windowCounts["editor.desktop"], 1);
    compare(index.focusCandidates[0].window, clients[0]);
    compare(index.focusCandidates[1].entry.id, "window-browser");
  }

  function test_new_snapshot_removes_stale_matches() {
    const apps = [{ id: "editor" }];
    const win = { address: "0x1", class: "editor" };
    const oldIndex = indexWindows(apps, [win]);
    const newIndex = indexWindows(apps, []);
    compare(oldIndex.windowCounts["editor.desktop"], 1);
    compare(newIndex.windowCounts["editor.desktop"], 0);
    compare(newIndex.focusCandidates.length, 0);
  }

  function test_exec_is_parsed_once_when_preparing_applications() {
    let reads = 0;
    const app = { id: "editor" };
    Object.defineProperty(app, "execString", { get: function() { reads++; return "/bin/editor %U"; } });
    const clients = [];
    for (let i = 0; i < 20; i++)
      clients.push({ address: "0x" + i, class: "editor" });
    const prepared = Search.prepareApplications([app]);
    const index = Search.indexWindows(prepared, clients);
    compare(index.windowCounts["editor.desktop"], 20);
    compare(Search.indexWindows(prepared, clients.slice(1)).windowCounts["editor.desktop"], 19);
    compare(reads, 1);
  }

  function test_prepared_search_ranking() {
    const app = Search.prepareApplication({ name: "Myeditor / EDITOR", genericName: "Writer",
      id: "org.example", execString: "env FLAG=1 /bin/edit-bin %U", comment: "Edit a file" });
    compare(Search.appMatchScore("editor", app), 6600); // Later word prefix beats earlier substring.
    compare(Search.appMatchScore("r / ed", app), 6400 - 7); // A literal spanning a separator isn't a word prefix.
    compare(Search.appMatchScore("writer", app), 5900);
    compare(Search.appMatchScore("example", app), 4500);
    compare(Search.appMatchScore("edit-bin", app), 4800);
    compare(Search.appMatchScore("file", app), 3400);
    compare(Search.appMatchScore("flag", app), -1);
    compare(Search.appMatchScore("", app), 0);
  }

  function test_matches_from_distinct_classes_keep_client_order_without_duplicates() {
    const apps = [{id: "editor", startupClass: "start", execString: "/bin/tool"}];
    const clients = [
      {address: "0xa", class: "tool", initialClass: "editor"},
      {address: "0xb", class: "editor"},
      {address: "0xc", class: "start", initialClass: "tool"}
    ];
    const index = indexWindows(apps, clients);
    compare(index.windowCounts["editor.desktop"], clients.length);
    compare(index.focusCandidates.map(candidate => candidate.window), clients);
    compare(index.focusCandidates.map(candidate => candidate.identityScore), [580, 580, 600]);
  }

  QtObject {
    id: state
    property var apps: []
    property var clients: []
    property string query: ""
    readonly property var preparedApps: Search.prepareApplications(apps)
    readonly property var index: Search.indexWindows(preparedApps, clients)
  }

  QtObject {
    id: mutableApp
    property string startupClass: ""
    property string execString: ""
  }

  function test_application_identity_changes_refresh_the_window_index() {
    const client = { address: "0x1", class: "new-class" };
    state.apps = [mutableApp];
    state.clients = [client];
    compare(state.index.windowCounts[""], 0);
    mutableApp.startupClass = "New-Class";
    compare(state.index.windowCounts[""], 1);
    mutableApp.startupClass = "";
  }

  function test_query_does_not_rebuild_identity_index() {
    state.apps = [{ id: "editor" }];
    state.clients = [{ address: "0x1", class: "editor" }];
    const initial = state.index;
    const prepared = state.preparedApps;
    state.query = "ed";
    verify(state.index === initial);
    state.clients = [];
    verify(state.index !== initial);
    verify(state.preparedApps === prepared);
    compare(state.index.windowCounts["editor.desktop"], 0);
    state.apps = [{ id: "other" }];
    verify(state.preparedApps !== prepared);
    compare(state.index.windowCounts["other.desktop"], 0);
  }
  function test_icon_identity_index_preserves_priority_and_ties() {
    const apps = [
      { id: "exec-first", execString: "env FLAG=1 /bin/editor %U" },
      { id: "editor" },
      { id: "startup-first", startupClass: "EDITOR" },
      { id: "startup-second", startupClass: "other" },
      { id: "constructor", execString: "/bin/special" }
    ];
    const index = Search.applicationIdentityIndex(apps);
    compare(Search.applicationForWindow(index, {class: "editor"}).id, "startup-first");
    compare(Search.applicationForWindow(index, {class: "other", initialClass: "editor"}).id, "startup-first");
    compare(Search.applicationForWindow(index, {class: "constructor"}).id, "constructor");
    compare(Search.applicationForWindow(index, {class: "unknown"}), null);
    compare(Search.applicationForWindow(index, {class: "editor", hidden: true}), null);
    compare(Search.applicationForWindow(Search.applicationIdentityIndex([]), {class: "editor"}), null);
  }

  function test_icon_lookups_do_not_reparse_exec() {
    let reads = 0;
    const app = { id: "test" };
    Object.defineProperty(app, "execString", {get: function() { reads++; return "/bin/editor"; }});
    const index = Search.applicationIdentityIndex([app]);
    for (let i = 0; i < 100; i++)
      compare(Search.applicationForWindow(index, {class: "editor"}), app);
    compare(reads, 1);
  }

  function test_launch_ranking_keeps_matching_windows_and_history_separate() {
    const apps = Search.prepareApplications([{ id: "alpha", name: "Alpha" }, { id: "beta", name: "Beta" }]);
    const current = { class: "alpha", address: "0x1", focusHistoryID: 0 };
    const other = { class: "alpha", address: "0x2", focusHistoryID: 1 };
    const index = Search.indexWindows(apps, [current, other]);
    const history = { "beta.desktop": { lastLaunch: 900, launchCount: 2 } };
    // Launch displays a count, not a ranked list of each application's windows.
    let titleReads = 0;
    Object.defineProperty(current, "title", {get: function() { titleReads++; return "Alpha"; }});
    const all = Search.rank(Search.launchEntries(apps, index, "", history, 1000), "launch");
    compare(all.map(row => row.entry.id), ["beta", "alpha"]);
    compare(all.map(row => row.windowCount), [0, 2]);
    const matches = Search.launchEntries(apps, index, "alpha", history, 1000);
    compare(titleReads, 0);
    compare(matches.map(row => row.entry.id), ["alpha"]);
  }

  function test_focus_ranking_and_tabs_only() {
    const current = { class: "editor", address: "0x1", title: "Notes" };
    const other = { class: "editor", address: "0x2", title: "Notes" };
    const index = Search.indexWindows([], [current, other]);
    const browser = { connected: true, session: "test", tabs: [
      { title: "Notes", active: true, lastAccessed: 200 },
      { title: "Notes", active: false, lastAccessed: 100 }
    ] };
    const entry = { name: "Browser" };
    const mixed = Search.rank(Search.focusEntries(index, "notes", false, current, browser, entry), "focus");
    compare(mixed.map(row => row.kind), ["window", "tab", "window"]);
    compare(mixed[0].window.address, "0x2");
    const tabs = Search.rank(Search.focusEntries(index, "", true, current, browser, entry), "focus");
    compare(tabs.map(row => row.tab.lastAccessed), [200, 100]);
    compare(Search.focusEntries(index, "", true, current, null, entry), []);
  }
}
