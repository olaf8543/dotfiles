import QtQuick
import Quickshell.Bluetooth
import Quickshell.Networking

// Warms the two panels whose content arrives over the air.
//
// Omarchy's Bluetooth and Wi-Fi panels only scan while they are open — the
// right call for a click-driven panel, but with hover-open it means the first
// second of every open is spent watching an empty list fill in. The cursor
// arriving anywhere on the bar is a good enough signal that a panel may be
// coming, so scanning starts then and keeps running for a few seconds after
// the cursor leaves. Whatever the scan finds stays in Quickshell's own device
// models, so the panel opens onto a populated list instead of an empty one.
//
// The Wi-Fi half is off unless asked for: turning NetworkManager's scanner on
// blocks the shell's QML thread long enough (~400ms measured here) to hold up
// the open of whichever panel the cursor was actually heading for. It buys a
// populated Wi-Fi list at the cost of making the whole bar feel dead, which is
// a bad trade for every icon except one. Bluetooth discovery is cheap.
//
// Both properties are driven through a Binding, so when this stops warming the
// value the panel (or Omarchy) had set is put back, and nothing here scans
// while the cursor is away from the bar — a radio scanning on a laptop is not
// free.
Item {
  id: root

  required property var host

  readonly property bool warming: !!host && !!host.bar && host.bar.barHovered === true

  // Scanning outlives the hover: the cursor sweeps off the bar constantly while
  // aiming at an icon, and restarting a scan per sweep would find nothing.
  property bool lingering: false

  // One bounded burst per visit to the bar, rather than scanning for as long as
  // the cursor happens to rest there. A few seconds is all it takes to fill the
  // lists, and a radio left scanning is both a battery cost and a stream of
  // model churn for the panels to chew on.
  property bool burstSpent: false
  readonly property bool active: (warming || lingering) && !burstSpent

  onWarmingChanged: {
    if (warming) {
      lingerTimer.stop()
      lingering = true
      if (!burstSpent) burstTimer.restart()
    } else if (lingering) {
      lingerTimer.restart()
    }
  }

  Timer {
    id: lingerTimer
    interval: host ? host.prewarmLinger : 5000
    onTriggered: {
      root.lingering = false
      // The next visit to the bar earns a fresh burst.
      root.burstSpent = false
    }
  }

  Timer {
    id: burstTimer
    interval: host ? host.prewarmScan : 4000
    onTriggered: root.burstSpent = true
  }

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property var wifiDevice: {
    if (!Networking.devices) return null
    var devices = Networking.devices.values
    for (var i = 0; i < devices.length; i++)
      if (devices[i] && devices[i].type === DeviceType.Wifi) return devices[i]
    return null
  }

  Binding {
    target: root.adapter
    property: "discovering"
    value: true
    when: root.active && !!root.adapter && root.adapter.enabled === true
    restoreMode: Binding.RestoreBindingOrValue
  }

  Binding {
    target: root.wifiDevice
    property: "scannerEnabled"
    value: true
    when: root.active && root.host.prewarmWifi && !!root.wifiDevice
    restoreMode: Binding.RestoreBindingOrValue
  }
}
