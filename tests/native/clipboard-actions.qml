import QtQuick
import Quickshell
import Quickshell.Io
import "modules/clipboard_history"

ShellRoot {
  id: suite
  property int step: 0
  property int lastGeneration: 0
  property string workingBackend: ""
  Window {
    id: window
    width: 800
    height: 700
    visible: true
    ClipboardPicker { id: history }
  }
  FileView { id: database; path: Quickshell.env("TEST_DB_FILE"); preload: false }
  FileView {
    id: actions
    path: Quickshell.env("TEST_ACTION_LOG")
    preload: true
    watchChanges: true
    onFileChanged: reload()
  }
  function verify(condition, message) {
    if (!condition) { console.error("FAIL clipboard actions: " + message); Qt.exit(1); }
  }
  function generation() { return Number(history.entries[0]?.generation || 0); }
  function item(entryId) { return {entryId: entryId}; }
  function checkFiltering() {
    const entries = history.entries;
    function row(id, label) { return { entryId:id, label:label, kind:"text", image:false, dimensions:"", size:"" }; }
    const list = history.content.find(child => child instanceof ListView);
    const search = window.activeFocusItem;
    verify(search instanceof TextInput, "search does not have focus");
    history.replaceEntries([row("1", "https://example.org"), row("2", "Keep   it"), row("3", "keep this")]);
    history.category = 2;
    verify(list.count === 1 && history.currentItem()?.entryId === "1", "links filter");
    history.category = 0;
    list.currentIndex = 1;
    list.forceLayout();
    const original = list.currentItem;
    verify(original && original.entryId === "2", "fixture selection");
    search.text = " KEEP ";
    list.forceLayout();
    verify(list.count === 2 && history.currentItem()?.entryId === "2", "filtered selection");
    verify(list.currentItem === original, "filter discarded a surviving preview delegate");
    history.replaceEntries([row("3", "keep this"), row("1", "skip"), row("2", "Keep it updated")]);
    list.forceLayout();
    verify(list.currentIndex === 1 && history.currentItem()?.label === "Keep it updated", "refresh lost selection or metadata");
    search.text = "updated keep";
    verify(list.count === 1 && history.currentItem()?.entryId === "2", "multi-word match on updated label");
    search.text = "[";
    verify(list.count === 0 && !history.currentItem(), "empty literal result");
    search.text = "";
    verify(history.currentItem()?.entryId === "3", "clearing query did not recover selection");
    history.replaceEntries(entries);
  }
  Timer {
    interval: 50; running: true; repeat: true
    onTriggered: {
      if (suite.step === 0 && !history.entries.length) {
        if (!history.open)
          history.open = true;
        return;
      }
      switch (suite.step) {
      case 0:
        suite.checkFiltering();
        history.open = true;
        history.wipe();
        suite.verify(history.wipeArmed, "first wipe request did not ask for confirmation");
        history.open = false;
        history.open = true;
        history.wipe();
        suite.verify(history.wipeArmed, "close/reopen retained the previous wipe confirmation");
        suite.step++;
        break;
      case 1:
        suite.verify(actions.text().trim() === "", "reopening allowed an unconfirmed wipe");
        history.open = false;
        history.open = true;
        history.wipe();
        suite.verify(history.wipeArmed, "direct dismissal retained wipe confirmation");
        suite.lastGeneration = suite.generation();
        history.wipe();
        suite.step++;
        break;
      case 2:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.lastGeneration = suite.generation();
        history.deleteItem(suite.item("failed"));
        history.deleteItem(suite.item("ignored"));
        history.copyItem(suite.item("ignored"));
        history.wipe();
        suite.step++;
        break;
      case 3:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.verify(history.message === "Failed to delete clipboard entry", "successful list refresh erased the deletion error");
        suite.lastGeneration = suite.generation();
        database.setText("changed");
        suite.step++;
        break;
      case 4:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.verify(history.message === "Failed to delete clipboard entry", "database refresh erased the deletion error");
        suite.lastGeneration = suite.generation();
        history.deleteItem(suite.item("good"));
        suite.step++;
        break;
      case 5:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.verify(history.message === "", "successful retry retained the old error");
        suite.lastGeneration = suite.generation();
        history.wipe();
        history.wipe();
        history.deleteItem(suite.item("ignored"));
        history.wipe();
        suite.step++;
        break;
      case 6:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.verify(history.message === "Failed to wipe clipboard history", "crashed wipe was not reported");
        suite.workingBackend = history.backend;
        history.backend = suite.workingBackend + "-missing";
        history.deleteItem(suite.item("missing"));
        history.wipe();
        suite.step++;
        break;
      case 7:
        if (history.message !== "Failed to delete clipboard entry") return;
        suite.verify(!history.actionRunning, "missing backend left actions disabled");
        history.backend = suite.workingBackend;
        suite.lastGeneration = suite.generation();
        history.deleteItem(suite.item("recovered"));
        suite.step++;
        break;
      case 8:
        if (suite.generation() <= suite.lastGeneration) return;
        suite.verify(history.message === "", "missing-backend recovery retained the error");
        console.log("PASS clipboard actions: confirmation lifetime, delete/wipe failures, refresh, overlaps and missing-backend recovery");
        Qt.quit();
      }
    }
  }
  Timer { interval: 5000; running: true; onTriggered: { console.error("FAIL clipboard actions: timed out at step " + suite.step); Qt.exit(1); } }
}
