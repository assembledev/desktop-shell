pragma Singleton
import QtQuick

QtObject {
  property var clients: []
  property var toplevels: ({values: clients.map(c => ({lastIpcObject: c}))})
  property var activeToplevel: null
  property var launches: []
  signal rawEvent(var event)
}
