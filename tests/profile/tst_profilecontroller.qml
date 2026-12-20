import QtQuick
import QtTest
import Quickshell.Hyprland
import "launcher"

TestCase {
  name: "ProfileController"

  ProfileController {
    id: controller
    applications: [{id: "example", startupClass: "example"}, {id: "other", startupClass: "other"}]
    profiles: ({a: {applications: [{id: "example.desktop", workspace: 1}]},
                b: {applications: [{id: "example.desktop", workspace: 4}, {id: "other.desktop", workspace: 5}]},
                c: {applications: [{id: "example.desktop", workspace: 6}]}})
    presentationWindows: Hyprland.clients
  }
  SignalSpy { id: finished; target: controller; signalName: "applyFinished" }

  function init() {
    Hyprland.clients = [];
    Hyprland.launches = [];
    controller.launchLeases = ({});
    finished.clear();

    verify(controller.applyProfile("a"));
    tryCompare(finished, "count", 1);
    compare(Hyprland.launches.length, 1);
    verify(controller.applyProfile("b"));
    tryVerify(() => controller.launchWaitDeadline > 0);
    compare(controller.activeProfileId, "b");
    compare(finished.count, 1);
    compare(Hyprland.launches.length, 1);
  }

  function test_switch_places_delayed_window_and_preserves_queued_profile() {
    verify(controller.applyProfile("c"));
    Hyprland.clients = [{address: "0x2", class: "example", workspace: {id: 1}}];
    tryCompare(finished, "count", 3);
    compare(Array.from(finished.signalArguments[1]), ["b", true]);
    compare(Array.from(finished.signalArguments[2]), ["c", true]);
    compare(Hyprland.clients[0].workspace.id, 6);
    verify(controller.commandStatus("c").converged);
    verify(!controller.commandStatus("a").converged);
    compare(Hyprland.launches.length, 2);
    compare(Hyprland.launches[1].id, "other.desktop");
    compare(controller.activeProfileId, "");
  }

  function test_wait_expires_without_relaunching() {
    // Advance the captured deadline instead of sleeping for the full lease.
    controller.launchWaitDeadline = Date.now() - 1;
    tryCompare(finished, "count", 2);
    compare(Array.from(finished.signalArguments[1]), ["b", false]);
    compare(controller.activeProfileId, "");
    compare(Hyprland.launches.length, 1);
  }
}
