pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Scope {
  id: root

  required property string query
  signal succeeded(var result)
  signal failed(string reason)

  property bool pending: false
  property bool requestSent: false
  property string response: ""
  readonly property int timeoutMs: 500

  function request() {
    if (pending)
      return false;

    requestSent = false;
    response = "";
    requestTimeout.restart();
    pending = true;
    return true;
  }

  function fail(reason) {
    if (!pending)
      return;
    requestTimeout.stop();
    pending = false;
    failed(reason);
  }

  function complete(result) {
    requestTimeout.stop();
    pending = false;
    succeeded(result);
  }

  function parseResponse() {
    const result = JSON.parse(response);
    if (!Array.isArray(query === "devices" ? result?.keyboards : result))
      throw new Error("expected a " + query + " snapshot");
    return result;
  }

  function finish() {
    if (!pending)
      return;

    try {
      complete(parseResponse());
    } catch (error) {
      fail("invalid " + query + " response: " + error);
    }
  }

  function consume(data) {
    if (!pending)
      return;
    response = data;

    // Hyprland sends one JSON document and then closes the request socket.
    // Closing as soon as the document is complete avoids treating that normal
    // protocol EOF as a QLocalSocket PeerClosedError.
    try {
      complete(parseResponse());
    } catch (error) {
      // A response may arrive in several chunks. EOF or the timeout turns a
      // still-incomplete document into an explicit failure.
    }
  }

  // A request owns its socket, including after an initial connection failure.
  Loader {
    active: root.pending
    sourceComponent: Socket {
      connected: true
      path: Hyprland.requestSocketPath

      // Decode the accumulated bytes so UTF-8 characters can span socket reads.
      parser: StdioCollector {
        waitForEnd: false
        onTextChanged: root.consume(text)
      }

      onConnectionStateChanged: {
        if (connected && root.pending) {
          root.requestSent = true;
          write("j/" + root.query);
          flush();
        } else if (!connected && root.pending && root.requestSent) {
          root.finish();
        }
      }
    }
  }

  Timer {
    id: requestTimeout
    interval: root.timeoutMs
    repeat: false
    onTriggered: root.fail(root.query + " request timed out")
  }
}
