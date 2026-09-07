import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Hover-driven bar panels, without touching any other plugin.
//
// Omarchy's bar panels open on click or on an IPC summon. This widget paints
// almost nothing of its own; it attaches hover behavior to the *other* widgets
// on the same bar so their panels pop out when the cursor rests on the bar
// icon, stay open while the cursor is on the panel, and close again once the
// cursor leaves both. A click still opens a panel, and pins it: a pinned panel
// ignores the cursor leaving and closes the way it always did (click the icon
// again, or click outside).
//
// It does paint one thing: a hairline along the bar's inner edge, in the popup
// border color, with a soft halo. When a panel is attached the hairline notches
// open over the panel's span, and HoverPopout.qml draws the rest of that same
// line — the two fillets and the panel's three free sides — inside the panel's
// own window, which is stacked above the bar. The result is one continuous
// outline with the panel hanging out of it.
//
// Everything else is done from the outside so first-party panels keep updating
// with Omarchy. The host contract used here is the bar's own widget registry:
// `bar.moduleSlots`, `slot.moduleName`, `slot.activeItem`, `bar.slotWindow()`,
// and the open/close/opened convention that `Bar.findPanelWidget` already
// requires of any panel widget. HoverPopout.qml documents the assumptions it
// makes on top of that.
//
// Settings (shell.json layout entry):
//   openDelay       ms the cursor must rest on an icon before its panel opens
//   closeDelay      ms after the cursor leaves icon+panel before it closes
//   animate         unroll the panel out of the bar edge as it opens
//   revealDuration  ms that unroll takes
//   collapseDuration
//                   ms the panel takes to roll back up when it closes
//   attach          flush, square-cornered, one continuous outline
//   fillet          radius of the curve where the panel leaves the bar
//   edge            draw the hairline along the bar's inner edge
//   edgeThickness   its thickness
//   edgeColor       its color
//   edgeGlow        halo around the hairline and the panel outline
//   notch           open the hairline where a panel is attached
//   prewarm         scan Bluetooth while the cursor is on the bar
//   prewarmWifi     scan Wi-Fi too — off by default, it stalls the shell
//   prewarmLinger   ms that scan keeps running after the cursor leaves
//   prewarmScan     ms of scanning per visit to the bar
//   exclude         module ids to leave click-only
//   debug           log discovery and hover transitions to the shell journal
BarWidget {
  id: root
  moduleName: "oh.hover-popouts"

  readonly property int openDelay: Math.max(0, Number(setting("openDelay", 80)) || 0)
  readonly property int closeDelay: Math.max(0, Number(setting("closeDelay", 320)) || 0)
  readonly property int revealDuration: Math.max(0, Number(setting("revealDuration", 180)) || 0)

  // The roll-up shares the close with the card's own fade, which Omarchy runs
  // for 140ms (`Ui/KeyboardPanel.qml`, the card's `Behavior on opacity`). Keep
  // this under that: the geometry is only visible while the card still has
  // opacity, and a longer roll-up finishes against a panel nobody can see.
  readonly property int collapseDuration: Math.max(0, Number(setting("collapseDuration", 110)) || 0)
  readonly property bool animate: setting("animate", true) === true
  readonly property bool attach: setting("attach", true) === true
  readonly property bool edge: setting("edge", true) === true
  readonly property bool edgeGlow: setting("edgeGlow", true) === true
  readonly property bool notch: setting("notch", true) === true
  readonly property bool prewarm: setting("prewarm", true) === true

  // Off by default. Enabling NetworkManager's scanner blocks the shell's QML
  // thread for ~400ms on this machine, and the prewarm fires exactly when the
  // cursor reaches the bar — so it lands on top of every open delay, whichever
  // icon the cursor was heading for. Bluetooth discovery is cheap and stays on.
  // Hover-to-open measured with `openDelay` at 150: 157ms with no prewarm,
  // 163ms with Bluetooth alone, 550-650ms once the Wi-Fi scan joins in.
  readonly property bool prewarmWifi: setting("prewarmWifi", false) === true
  readonly property int prewarmLinger: Math.max(0, Number(setting("prewarmLinger", 5000)) || 0)
  readonly property int prewarmScan: Math.max(500, Number(setting("prewarmScan", 4000)) || 4000)
  readonly property bool debug: setting("debug", false) === true

  // omarchy.menu is the application menu: hovering the bar on the way to
  // something else should not throw it open. Tray icons own their menus on
  // right-click, and a menu that opens as the cursor sweeps the tray is
  // noise rather than convenience.
  readonly property var excluded: setting("exclude", ["omarchy.menu", "omarchy.tray"])

  // A hairline, not a border: 1px by default, in the popup border color, so
  // the bar edge and a panel's outline are the same line.
  readonly property real edgeThickness: Math.max(1, Number(setting("edgeThickness", 1)) || 1)
  readonly property color edgeColor: String(setting("edgeColor", "")).length > 0
    ? setting("edgeColor", "") : Color.popups.border
  readonly property real glowExtent: edgeGlow ? edgeThickness * 6 : 0

  // How far the outline curves as it leaves the bar. A little more than the
  // corner radius reads as molded rather than mitred.
  readonly property real fillet: Math.max(2, Number(setting("fillet", Style.cornerRadius + 3)) || 2)

  // The bar object is shared by every monitor's bar surface, so `moduleSlots`
  // lists slots from all of them. Each monitor instantiates this widget once;
  // each instance takes only the slots that live in its own window, which is
  // also what keeps one panel per monitor independent of the others.
  readonly property var barWindow: QsWindow.window
  readonly property Item barContent: barWindow ? barWindow.contentItem : null
  readonly property var hoverSlots: {
    if (!bar || !bar.moduleSlots || !barWindow) return []
    var out = []
    for (var i = 0; i < bar.moduleSlots.length; i++) {
      var slot = bar.moduleSlots[i]
      if (!slot || !slot.moduleName || slot.moduleName === moduleName) continue
      if (excluded.indexOf(slot.moduleName) !== -1) continue
      if (bar.slotWindow(slot) !== barWindow) continue
      out.push(slot)
    }
    return out
  }

  // One instance per monitor, but Bluetooth and Wi-Fi are one radio each.
  readonly property bool primary: {
    if (!bar || typeof bar.moduleWidgets !== "function") return false
    var peers = bar.moduleWidgets(moduleName)
    return peers.length > 0 && peers[0] === root
  }

  function log(message) {
    if (debug) console.log("[oh.hover-popouts] " + message)
  }

  // The HoverPopout whose panel is currently on this bar's screen, published
  // by the popout itself and held through the fade-out so the notch does not
  // snap shut early. Single-popout bar, so at most one at a time.
  property var attachedPopout: null

  // Size the last panel had reached and when it left, so the next panel can
  // morph out of it instead of starting from nothing.
  property real lastRevealed: 0
  property real lastRevealedAt: 0

  // The last place the pointer was seen on this bar's screen, in the bar's own
  // coordinates, while one of our panels was open — published by that panel's
  // popout. Only ever replaced, never retracted while the panel is up: with a
  // panel over the bar the compositor stops reporting a cursor that has
  // stopped moving, and taking that silence for a leave is what used to close
  // a panel out from under a motionless cursor. HoverPopout.qml's header has
  // the measurements.
  property bool pointerKnown: false
  property real pointerBarX: -1
  property real pointerBarY: -1

  // One panel is open at a time, and only its popout may forget the position.
  property var pointerSource: null

  function notePointer(source, x, y) {
    pointerSource = source
    pointerBarX = x
    pointerBarY = y
    pointerKnown = true
  }

  function forgetPointer(source) {
    if (pointerSource !== source) return
    pointerSource = null
    pointerKnown = false
  }

  // Set while one panel is handing over to the next, by the incoming popout.
  // The hole in the hairline slides along the bar only then: every other move
  // would drag an open hole along a bar edge with no panel under it.
  property bool notchSliding: false

  readonly property bool verticalBar: bar && (bar.position === "left" || bar.position === "right")
  readonly property string barPos: bar ? bar.position : "top"
  readonly property real barExtent: barContent ? (verticalBar ? barContent.height : barContent.width) : 0

  // The hairline is whole except while an attached panel draws its own outline
  // across the gap. That includes the fade-out: the panel rolls back into the
  // bar, its outline flattens onto the bar edge, and the hairline takes the
  // line back over in one step at the end. Anything gradual here is a hole
  // travelling along a bar edge with no panel hanging out of it.
  readonly property bool notchOpen: notch && !!attachedPopout
    && attachedPopout.notching === true

  onNotchOpenChanged: if (!notchOpen) notchSliding = false

  function clampToBar(position) {
    return Math.max(0, Math.min(position, barExtent))
  }

  // Ends of the gap, in bar coordinates, written only while it is open --
  // `RestoreNone` leaves the last open position behind. So closing the gap
  // moves nothing, and re-opening at the same icon has nothing to animate.
  property real notchFrom: barExtent
  property real notchTo: barExtent

  Binding {
    target: root
    property: "notchFrom"
    value: root.attachedPopout ? root.clampToBar(root.attachedPopout.notchFrom) : 0
    when: root.notchOpen
    restoreMode: Binding.RestoreNone
  }

  Binding {
    target: root
    property: "notchTo"
    value: root.attachedPopout ? root.clampToBar(root.attachedPopout.notchTo) : 0
    when: root.notchOpen
    restoreMode: Binding.RestoreNone
  }

  // Slides the gap from one icon to the next as the cursor walks the bar.
  Behavior on notchFrom {
    enabled: root.notchSliding
    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
  }

  Behavior on notchTo {
    enabled: root.notchSliding
    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
  }

  // Nothing to paint in the slot itself. The bar collapses the slot of an
  // invisible widget to zero size, so the layout is unchanged wherever this is
  // placed; the hairline below is parented into the bar surface instead.
  visible: false
  implicitWidth: 0
  implicitHeight: 0

  EdgeSegment {
    from: 0
    to: root.notchOpen ? root.notchFrom : root.barExtent
  }

  EdgeSegment {
    from: root.notchOpen ? root.notchTo : root.barExtent
    to: root.barExtent
  }

  Instantiator {
    model: root.hoverSlots

    delegate: HoverPopout {
      required property var modelData

      host: root
      slot: modelData
    }
  }

  // Bluetooth and Wi-Fi panels only scan while they are open, so the first
  // second of an open is spent watching an empty list fill in. The cursor
  // reaching the bar is a good enough signal that a panel may be coming.
  Loader {
    active: root.prewarm && root.primary
    sourceComponent: Prewarm {
      host: root
    }
  }

  // A hairline along the bar's inner edge plus, when the glow is on, a band
  // that fades away from it. The band sits inside the bar because the bar
  // surface ends exactly at the line — there is nothing of ours to paint on
  // outside it.
  component EdgeSegment: Item {
    id: segment

    required property real from
    required property real to

    readonly property real thickness: root.edgeThickness
    readonly property real span: Math.max(0, to - from)

    parent: root.barContent ? root.barContent : root
    visible: root.edge && root.barContent !== null && span > 0
    z: 50

    x: root.verticalBar ? (root.barPos === "right" ? 0 : inset) : from
    y: root.verticalBar ? from : (root.barPos === "bottom" ? 0 : inset)
    width: root.verticalBar ? thickness + root.glowExtent : span
    height: root.verticalBar ? span : thickness + root.glowExtent

    // The glow band lies on the bar side of the line, so the item starts that
    // much further in.
    readonly property real inset: {
      if (!root.barContent) return 0
      if (root.verticalBar)
        return root.barPos === "left"
          ? root.barContent.width - thickness - root.glowExtent
          : 0
      return root.barPos === "top"
        ? root.barContent.height - thickness - root.glowExtent
        : 0
    }

    readonly property bool lineFirst: root.barPos === "bottom" || root.barPos === "right"

    Rectangle {
      visible: root.glowExtent > 0
      x: 0
      y: 0
      width: root.verticalBar ? root.glowExtent : segment.width
      height: root.verticalBar ? segment.height : root.glowExtent
      anchors.right: root.verticalBar && !segment.lineFirst ? parent.right : undefined
      anchors.bottom: !root.verticalBar && !segment.lineFirst ? parent.bottom : undefined

      gradient: Gradient {
        orientation: root.verticalBar ? Gradient.Horizontal : Gradient.Vertical

        GradientStop {
          position: 0
          color: segment.lineFirst ? Util.alpha(root.edgeColor, 0.16) : "transparent"
        }
        GradientStop {
          position: 1
          color: segment.lineFirst ? "transparent" : Util.alpha(root.edgeColor, 0.16)
        }
      }
    }

    Rectangle {
      color: root.edgeColor
      width: root.verticalBar ? segment.thickness : segment.width
      height: root.verticalBar ? segment.height : segment.thickness
      x: root.verticalBar && !segment.lineFirst ? segment.width - width : 0
      y: !root.verticalBar && !segment.lineFirst ? segment.height - height : 0
    }
  }
}
