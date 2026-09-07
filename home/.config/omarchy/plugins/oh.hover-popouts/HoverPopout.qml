import QtQuick
import QtQuick.Shapes
import qs.Commons

// Hover behavior and the attached look for one bar widget's panel, applied
// from the outside.
//
// What it needs from the widget it drives, and why each is safe to rely on:
//
//   slot.activeItem with open()/close()/opened
//       The contract `Bar.findPanelWidget` already imposes on every panel
//       widget, so the keyboard summons (SUPER+SHIFT+A and friends) work.
//       Anything without it is skipped.
//
//   a popup child exposing anchorItem/open/contentWidth
//       Ui/KeyboardPanel.qml and Ui/PopupCard.qml both do. `anchorItem` is
//       the widget's own trigger item, which is what makes this generic:
//       the hover target is whatever the panel already anchors itself to,
//       not a guess about which child is the button.
//
//   the card: the popup's first BorderSurface-shaped child
//       Knowing the cursor is on the panel, the reveal animation, and the
//       outline geometry all come from it. Without it hover-open still works
//       and only those degrade, so the failure is visible but not destructive.
//
//   the popup's outside-click catcher, found by its own `hoveringBar`
//       Where the pointer is read from while a panel is open, for the reason
//       below. Without it the hover falls back to the bar's own handlers,
//       which is the behavior this plugin had before.
//
// The awkward part is what a panel does to the pointer. A KeyboardPanel is a
// full-screen layer-shell window stacked over the bar, and about 190ms after
// one maps, the compositor drops pointer focus over the bar strip entirely:
// measured here, neither the bar's icons nor the panel's own dismissal
// MouseArea is told anything about a cursor that has stopped moving, and
// neither is told again until it moves. Punching the bar strip out of the
// panel's input mask does not buy the bar its input back — the pointer is not
// handed down through the hole — so that is not done here; the stock mask
// stays, and with it the stock path that forwards a bar click through the
// overlay.
//
// Taken naively that reads as "the cursor left the icon", which closed a panel
// the cursor was sitting on, whereupon the window unmapped, the icon reported
// itself hovered again, and the panel reopened: the flicker.
//
// So the pointer is remembered rather than asked for. The panel's window is
// the surface every move does reach, its hover handler publishes each position
// it sees, an open seeds the icon the cursor opened it from, and nothing is
// ever retracted — silence means the cursor has not moved, not that it is
// gone. The bar's icons are then hit-tested against that remembered point,
// which is how a shell that owns bar and popouts in one window does it; this
// one owns two and borrows the answer from whichever is on top.
Item {
  id: root

  required property var host
  required property var slot

  // --- discovery -----------------------------------------------------------

  readonly property var widget: slot ? slot.activeItem : null

  property var panel: null
  property var popup: null
  property Item anchor: null
  property Item card: null
  property Item dismissArea: null

  // Set by rescan() rather than derived: reading `"gap" in popup` inside a
  // Binding's `when` made the Binding depend on the very property it writes,
  // which Qt reports as a binding loop.
  property bool gapPatchable: false
  property bool centerPatchable: false
  property bool focusPrimable: false

  // The panel window's own content item, captured at scan time. It is the
  // card's parent — but only until the reveal reparents the card into its
  // clipping frame, and deriving it live from `card.parent` would make the
  // Binding that writes that parent depend on it.
  property Item windowContent: null

  // A KeyboardPanel is the full-screen overlay kind; a PopupCard is a popup
  // window the size of its own card. Only the former can be made to look like
  // part of the bar: its window already spans the screen, so its card is free
  // to sit flush against the bar edge and one outline can be drawn across the
  // seam — the bar surface itself is a separate window, and below this one.
  readonly property bool overlayPopup: !!popup && ("cardOrigin" in popup)
  readonly property Item popupContent: overlayPopup ? windowContent : null
  readonly property string barPos: host && host.bar ? host.bar.position : "top"
  readonly property bool verticalBar: barPos === "left" || barPos === "right"
  readonly property bool awayIsPositive: barPos === "top" || barPos === "left"

  function isPanelWidget(item) {
    return !!item && typeof item.open === "function" && typeof item.close === "function"
      && item.opened !== undefined
  }

  // Breadth-first walk over an object's QML children. `data` holds both the
  // visual children and the non-visual ones (a popup window declared inside a
  // widget lands there, never in `children`), and a window keeps its own
  // children under contentItem.
  function childrenOf(obj) {
    var out = []
    if (!obj) return out
    var lists = []
    try { if (obj.data !== undefined) lists.push(obj.data) } catch (e) {}
    if (lists.length === 0) {
      try { if (obj.children !== undefined) lists.push(obj.children) } catch (e2) {}
    }
    try { if (obj.contentItem) out.push(obj.contentItem) } catch (e3) {}
    for (var l = 0; l < lists.length; l++) {
      var list = lists[l]
      if (!list) continue
      for (var i = 0; i < list.length; i++)
        if (list[i]) out.push(list[i])
    }
    return out
  }

  function findFirst(from, predicate, maxNodes) {
    var queue = [from]
    var seen = 0
    while (queue.length > 0 && seen < maxNodes) {
      var node = queue.shift()
      seen++
      if (node !== from && predicate(node)) return node
      var kids = childrenOf(node)
      for (var i = 0; i < kids.length; i++) queue.push(kids[i])
    }
    return null
  }

  function isPopup(obj) {
    if (!obj) return false
    if (!("anchorItem" in obj) || !("open" in obj) || !("contentWidth" in obj)) return false
    // A popup already driven by hover (the window shelf's preview, the
    // workspace offer) owns its own hover logic; taking it over would mean two
    // sources fighting for one `open`.
    if ("triggerMode" in obj && obj.triggerMode === "hover") return false
    return true
  }

  // The panel's own outside-click catcher: a MouseArea filling the whole
  // window, below the card. Qt stops delivering a hover event at the first
  // item that takes it, so this one swallows every hover over the bar strip
  // before any handler on the window's content item could see it — which is
  // why the pointer is read from here rather than from the content item.
  function isDismissArea(obj) {
    return !!obj && ("hoveringBar" in obj) && (typeof obj.pressTargetAt === "function")
  }

  function isCard(obj) {
    return !!obj && ("borderSpec" in obj) && ("contentTopInset" in obj) && ("radius" in obj)
  }

  function rescan() {
    var item = root.widget
    var foundPanel = isPanelWidget(item) ? item : null
    var foundPopup = item ? findFirst(item, isPopup, 400) : null
    var foundAnchor = foundPopup && foundPopup.anchorItem ? foundPopup.anchorItem : null
    var foundCard = foundPopup ? findFirst(foundPopup, isCard, 200) : null
    var foundDismiss = foundPopup ? findFirst(foundPopup, isDismissArea, 200) : null

    // Prefer the popup's own owner: a widget that hosts its panel in a Loader
    // (the calendar, omodoro) forwards open/close to it, but the panel object
    // itself is the one whose `opened` the popup follows.
    if (foundPopup && isPanelWidget(foundPopup.owner)) foundPanel = foundPopup.owner

    panel = foundPanel
    popup = foundPopup
    anchor = foundAnchor
    card = foundCard
    dismissArea = foundDismiss
    gapPatchable = !!foundPopup && ("gap" in foundPopup)
    centerPatchable = !!foundPopup && ("centerOnBar" in foundPopup)
    focusPrimable = !!foundPopup && ("focusPrimed" in foundPopup)

    // `card.parent` is the window's content item — unless this rescan lands
    // while the card is already inside the clipping frame, in which case the
    // one we captured earlier is still the right answer. Reached this way
    // because KeyboardPanel shadows `contentItem` with a default alias to its
    // content holder's children, which is a list rather than an item.
    var cardParent = foundCard ? foundCard.parent : null
    if (cardParent !== clipFrame) windowContent = cardParent

    if (host)
      host.log(slot.moduleName + ": " + (ready
        ? "hover ready (" + (overlayPopup ? "overlay" : "popup") + (card ? ", card" : ", no card") + ")"
        : "click only (panel " + (!!panel) + ", popup " + (!!popup) + ", anchor " + (!!anchor) + ")"))
  }

  readonly property bool ready: !!panel && !!popup && !!anchor

  onWidgetChanged: rescanTimer.restart()
  Component.onCompleted: rescanTimer.restart()

  // Widgets finish building their panel a frame or two after the slot loads,
  // and a plugin rescan can swap a widget out from under us.
  Timer {
    id: rescanTimer
    interval: 250
    onTriggered: root.rescan()
  }

  // --- hover state ---------------------------------------------------------

  readonly property bool popupOpen: panel ? panel.opened === true : false
  readonly property bool barBusy: !!host && !!host.bar
    && (!!host.bar.barDragSource || host.bar.barMoveActive === true)

  // Three sources, because no one of them covers the whole gesture. The icon's
  // own hover handler starts the first open. The remembered pointer keeps the
  // panel open once its window has blinded the bar, and is what carries a
  // cursor walking from one icon to the next. The card holds the panel open
  // while the cursor is on it — but only while the panel is logically open,
  // since the window stays mapped through the fade-out and an invisible card
  // must not be able to hold a closed panel open.
  readonly property bool hovered: ready && !barBusy
    && (anchorHover.hovered || pointerOnAnchor || (popupOpen && cardHover.hovered))

  // `pinned` survives the cursor leaving. A click sets it, so does an IPC
  // summon; only hover leaves it clear.
  property bool pinned: false
  property bool hoverOpened: false
  property bool pinnedAtLastClose: false

  HoverHandler {
    id: anchorHover
    parent: root.anchor ? root.anchor : root
    enabled: root.anchor !== null
  }

  HoverHandler {
    id: cardHover
    parent: root.card ? root.card : root
    enabled: root.card !== null
  }

  // The pointer, read off the panel's own window, and remembered.
  //
  // See the note at the top of this file: with a panel up, a motionless cursor
  // over the bar is reported by nobody. So the last place the pointer was seen
  // is what this popout hovers on, and it is only ever *replaced*, never
  // retracted — no report means the cursor is still where it was, not that it
  // is gone. The panel's window spans the screen and every move the pointer
  // does make while it is up lands here, over the bar included; the seed at
  // open time covers the cursor that arrived and then stopped.
  HoverHandler {
    id: windowHover
    parent: root.dismissArea ? root.dismissArea : root
    enabled: root.dismissArea !== null && root.showing
  }

  readonly property point windowPoint: windowHover.point.position

  onWindowPointChanged: if (windowHover.hovered) publishPointer()

  // The panel's window spans the screen and the bar's window is flush against
  // one of its edges, so the two agree along the bar and differ by the bar's
  // own size across it. Same conversion the stock overlay uses to forward a
  // click through to a bar button.
  function publishPointer() {
    if (!host) return
    var x = windowPoint.x
    var y = windowPoint.y
    if (popup) {
      if (barPos === "bottom") y -= popup.screenH - popup.barH
      else if (barPos === "right") x -= popup.screenW - popup.barW
    }
    host.notePointer(root, x, y)
  }

  // The cursor is on this icon when a hover opens its panel, which is the one
  // moment nothing is going to report it: the panel window is not up yet and
  // the bar is about to stop being told. Seeding the icon's own centre is what
  // keeps the panel open under a cursor that arrived and stopped.
  function seedPointer() {
    if (!host || !anchor || !host.barWindow) return
    var pos = host.barWindow.itemPosition(anchor)
    if (!pos) return
    host.notePointer(root, pos.x + anchor.width / 2, pos.y + anchor.height / 2)
  }

  // Whether the remembered pointer is over this popout's own icon.
  readonly property bool pointerOnAnchor: {
    if (!host || !host.pointerKnown || !anchor || !host.barWindow) return false
    var pos = host.barWindow.itemPosition(anchor)
    if (!pos) return false
    return host.pointerBarX >= pos.x && host.pointerBarX <= pos.x + anchor.width
      && host.pointerBarY >= pos.y && host.pointerBarY <= pos.y + anchor.height
  }

  function openByHover() {
    if (!ready || popupOpen) return
    // Before the open, not after: `suppressPrime` has to be true by the time
    // the panel's window asks the compositor for keyboard focus.
    hoverOpened = true
    seedPointer()
    if (focusPrimable) popup.focusPrimed = true
    if (typeof anchor.hideOwnTooltip === "function") anchor.hideOwnTooltip()
    panel.open()
    if (host) host.log(slot.moduleName + ": hover open")
  }

  // Puts the keyboard-focus prime back on a panel that hover opened and a
  // click has now pinned, so the panel is reachable from the keyboard wherever
  // it was already reachable. Safe by then: a pinned panel does not close on
  // the cursor leaving, so the prime's pointer grab costs nothing.
  function reprimeFocus() {
    if (!focusPrimable || !popupOpen) return
    popup.focusPrimed = false
    if (typeof popup.beginFocusPrime === "function") popup.beginFocusPrime()
  }

  function closeByHover() {
    if (!ready || !popupOpen || pinned) return
    panel.close()
    if (host) host.log(slot.moduleName + ": hover close")
  }

  onHoveredChanged: {
    if (hovered) {
      closeTimer.stop()
      if (!popupOpen) openTimer.restart()
    } else {
      openTimer.stop()
      if (popupOpen && !pinned) closeTimer.restart()
    }
  }

  onPopupOpenChanged: {
    if (popupOpen) {
      // Opened by anything other than our own hover — a click, a keybinding,
      // a panel switch — counts as pinned, so it stays put.
      if (!hoverOpened) pinned = true
      seedReveal()
    } else {
      // Remember the size this panel had reached, before the roll-up eats it.
      // A panel switch closes the outgoing panel before the incoming one hears
      // about its own open, so the incoming panel cannot read it off the
      // outgoing object any more.
      if (host) {
        host.lastRevealed = revealed
        host.lastRevealedAt = Date.now()
      }
      pinnedAtLastClose = pinned
      pinned = false
      hoverOpened = false
    }
  }

  Timer {
    id: openTimer
    interval: host ? host.openDelay : 150
    onTriggered: if (root.hovered && !root.popupOpen) root.openByHover()
  }

  Timer {
    id: closeTimer
    interval: host ? host.closeDelay : 320
    onTriggered: if (!root.hovered && !root.pinned) root.closeByHover()
  }

  // Clicking the icon of a hover-opened panel would otherwise toggle it shut,
  // which reads as "the panel ran away from the click". The stock press
  // handler has already run by the time this fires, so the panel is closed
  // here: reopen it, pinned. A click on a panel that was pinned open is a
  // genuine close, and `pinnedAtLastClose` is what tells the two apart.
  Connections {
    target: root.ready && root.anchor && root.anchor.pressed !== undefined ? root.anchor : null
    ignoreUnknownSignals: true

    function onPressed(button) {
      if (button !== Qt.LeftButton) return
      if (!root.popupOpen && root.hovered && !root.pinnedAtLastClose) {
        root.pinned = true
        Qt.callLater(function() {
          if (root.ready && root.pinned && !root.popupOpen) root.panel.open()
        })
      } else {
        root.pinned = root.popupOpen
        if (root.pinned) root.reprimeFocus()
      }
    }
  }

  // --- attached look -------------------------------------------------------

  // Flush against the bar, square on the bar side, and no border of its own:
  // the outline below draws bar edge and panel as one continuous line, so the
  // panel reads as a piece of the bar that grew out of the icon.
  readonly property bool attached: !!host && host.attach && overlayPopup && card !== null

  // The panel is on screen whenever its card has any opacity — which outlasts
  // `opened` by the length of the stock fade-out. The bar's notch, the outline
  // and the clip frame all follow this, so none of them blink out from under
  // the fade.
  readonly property bool showing: attached && card.opacity > 0.02

  onShowingChanged: {
    if (!showing && host) host.forgetPointer(root)
    if (!host) return
    if (showing) host.attachedPopout = root
    else if (host.attachedPopout === root) host.attachedPopout = null
  }

  Binding {
    target: root.popup
    property: "gap"
    value: 0
    when: root.attached && root.gapPatchable
    restoreMode: Binding.RestoreBindingOrValue
  }

  // A few panels (omodoro, the clock, the weather) ask to be centered on the
  // bar rather than placed under their own icon. Centering is incompatible
  // with the attached look by construction: the notch, the fillets and the
  // panel's outline are all drawn from the card's position, so a centered card
  // hangs the panel out of the middle of the bar while its icon sits somewhere
  // else entirely. Attached panels grow out of the icon that opened them.
  Binding {
    target: root.popup
    property: "centerOnBar"
    value: false
    when: root.attached && root.centerPatchable
    restoreMode: Binding.RestoreBindingOrValue
  }

  // Per-corner radii (Qt 6.7+) square off the two corners that touch the bar
  // and leave the outer pair rounded like every other Omarchy surface.
  Binding {
    target: root.card
    property: root.barPos === "bottom" || root.barPos === "right" ? "bottomRightRadius" : "topLeftRadius"
    value: 0
    when: root.attached
    restoreMode: Binding.RestoreBindingOrValue
  }

  Binding {
    target: root.card
    property: root.barPos === "top" || root.barPos === "right" ? "topRightRadius" : "bottomLeftRadius"
    value: 0
    when: root.attached
    restoreMode: Binding.RestoreBindingOrValue
  }

  // The card's own four-sided border is dropped: it would double up with the
  // outline on three sides and draw a seam across the fourth. Zeroing the
  // popup's spec (rather than the card's) keeps the panel's content insets
  // consistent, since KeyboardPanel sizes its content from the same spec.
  Binding {
    target: root.popup
    property: "borderSpec"
    value: Border.none()
    when: root.attached
    restoreMode: Binding.RestoreBindingOrValue
  }

  // A KeyboardPanel primes keyboard focus on every open by taking
  // WlrKeyboardFocus.Exclusive for 75ms, which makes Hyprland route every
  // pointer event to that surface no matter which output the cursor is over.
  // That is the right trade for a panel summoned by keybinding, and the wrong
  // one for a panel the cursor opened: it lands mid-gesture, on the very
  // events the hover is made of. Telling the panel the prime is already done
  // leaves it on OnDemand.
  //
  // This has to survive `KeyboardPanel.onOpenChanged`, which clears the flag
  // itself on every open — an imperative write, so a declarative Binding on
  // the same property is destroyed rather than reasserted, and one that
  // activated on `showing` came a frame late in any case. Re-asserting from
  // the flag's own change signal is what makes it stick; the guard on `false`
  // stops it recursing.
  readonly property bool suppressPrime: focusPrimable && hoverOpened && !pinned

  Connections {
    target: root.suppressPrime ? root.popup : null
    ignoreUnknownSignals: true

    function onFocusPrimedChanged() {
      if (root.popup.focusPrimed === false) root.popup.focusPrimed = true
    }

    function onOpenChanged() { root.popup.focusPrimed = true }
    function onBackingWindowVisibleChanged() { root.popup.focusPrimed = true }
  }

  // --- reveal --------------------------------------------------------------

  // The panel keeps its natural size at all times and a clipping frame around
  // it grows instead, so the reveal costs one clip rectangle per frame rather
  // than a full relayout of the panel's contents. Driving the panel's own
  // `contentHeight` was the obvious way to do this and the wrong one: every
  // frame re-laid out several hundred rows of QML, which is what made the
  // unroll feel like it was dragging the panel down the screen.
  //
  // Because the frame clips, nothing is visible below the growing edge — the
  // panel's own content is not clipped by its card, so without this the whole
  // device list was readable long before the animation reached the bottom.
  readonly property bool animating: !!host && host.animate
  readonly property real naturalExtent: {
    if (!popup) return 0
    return verticalBar ? popup.contentWidth : popup.contentHeight
  }
  readonly property real crossExtent: {
    if (!popup) return 0
    return verticalBar ? popup.contentHeight : popup.contentWidth
  }

  // How much of the panel is currently uncovered, along the axis it grows on.
  property real revealed: 0

  // Keyed to `popupOpen`, not `showing`: `showing` outlasts the logical close
  // by the whole of the card's fade, so a collapse that waits for it plays
  // against an invisible card, behind a clip frame that is already hidden.
  // Rolling up while the card fades is what makes the close read as the mirror
  // of the open instead of the panel blinking out.
  readonly property real revealTarget: showing && popupOpen ? naturalExtent : 0

  // Every size change lands here, not just the open: a Bluetooth or Wi-Fi panel
  // grows as devices arrive, and animating that is the difference between the
  // panel settling and the panel lurching.
  onRevealTargetChanged: startReveal()

  function startReveal() {
    revealAnim.stop()
    if (!animating || !attached) {
      revealed = revealTarget
      return
    }
    // The roll-up is only visible while the card still has opacity, so it
    // runs on its own shorter duration; the unroll owns the open outright.
    revealAnim.duration = popupOpen
      ? (host ? host.revealDuration : 180)
      : (host ? host.collapseDuration : 110)
    revealAnim.from = revealed
    revealAnim.to = revealTarget
    revealAnim.start()
  }

  NumberAnimation {
    id: revealAnim
    target: root
    property: "revealed"
    easing.type: Easing.OutCubic
  }

  // Switching panels: seed the new panel's reveal from the size the outgoing
  // one had reached, so a hover that walks along the bar morphs one panel into
  // the next instead of collapsing each to nothing and unrolling it again.
  function seedReveal() {
    if (!animating || !attached || !host) return
    var previous = host.attachedPopout
    if (previous && previous !== root && previous.showing) {
      // A hand-over: the hole in the bar's hairline is already open at the
      // outgoing panel, so it slides over to this one.
      host.notchSliding = true
      revealed = Math.min(previous.revealed, naturalExtent)
      return
    }
    // A panel that just left the screen counts as the same gesture. The hole
    // has closed by now, so it opens here rather than sliding from there.
    if (Date.now() - host.lastRevealedAt < 250)
      revealed = Math.min(host.lastRevealed, naturalExtent)
  }

  readonly property real clipX: {
    if (!showing || !popup) return 0
    if (!verticalBar) return popup.cardOrigin.x
    return awayIsPositive ? popup.cardOrigin.x : popup.cardOrigin.x + crossExtent - revealed
  }
  readonly property real clipY: {
    if (!showing || !popup) return 0
    if (verticalBar) return popup.cardOrigin.y
    return awayIsPositive ? popup.cardOrigin.y : popup.cardOrigin.y + crossExtent - revealed
  }
  readonly property real clipWidth: verticalBar ? revealed : crossExtent
  readonly property real clipHeight: verticalBar ? crossExtent : revealed

  // The card sits at the frame's origin, except on a bar that grows the other
  // way, where its far edge is the one pinned to the bar.
  readonly property real cardOffset: awayIsPositive ? 0 : revealed - naturalExtent

  Item {
    id: clipFrame

    parent: root.popupContent ? root.popupContent : root
    visible: root.showing
    clip: true
    x: root.clipX
    y: root.clipY
    width: root.clipWidth
    height: root.clipHeight
    z: 900
  }

  Binding {
    target: root.card
    property: "parent"
    value: clipFrame
    when: root.showing && root.windowContent !== null
    restoreMode: Binding.RestoreBindingOrValue
  }

  Binding {
    target: root.card
    property: "x"
    value: root.verticalBar ? root.cardOffset : 0
    when: root.showing
    restoreMode: Binding.RestoreBindingOrValue
  }

  Binding {
    target: root.card
    property: "y"
    value: root.verticalBar ? 0 : root.cardOffset
    when: root.showing
    restoreMode: Binding.RestoreBindingOrValue
  }

  // --- outline -------------------------------------------------------------

  // One stroke for the bar edge, the two corners where the panel leaves the
  // bar, and the panel's three free sides. It lives in the panel's own
  // full-screen overlay window, which is stacked above the bar surface, so the
  // line can cross what would otherwise be a seam between two windows. The bar
  // widget notches its own hairline over exactly this span. Geometry comes from
  // the clipping frame, so the outline unrolls with the panel.
  readonly property real strokeWidth: host ? host.edgeThickness : 1
  readonly property real fillet: host ? host.fillet : 7
  readonly property real cardRadius: card ? Math.max(0, card.radius) : 0

  // Span along the bar that the outline covers, corners included, in the bar's
  // own coordinates. The panel's window spans the screen along the bar's axis
  // and so does the bar, so no mapping is needed.
  readonly property real notchFrom: {
    if (!showing) return 0
    var half = strokeWidth / 2
    return (verticalBar ? clipY : clipX) + half - fillet
  }
  readonly property real notchTo: {
    if (!showing) return 0
    var half = strokeWidth / 2
    var start = verticalBar ? clipY : clipX
    var extent = verticalBar ? clipHeight : clipWidth
    return start + extent - half + fillet
  }

  // Whether this panel is currently drawing the stretch of bar edge that the
  // bar's own hairline leaves out. The hole and the outline are the same
  // decision, so they read it from here and can never disagree: whichever
  // frame the outline stops, the hairline is whole again.
  readonly property bool notching: showing && outlinePath.length > 0

  // Path in (along-bar, away-from-bar) coordinates, then mapped to x/y. The
  // stroke is centered, so every edge is inset by half a stroke to sit on the
  // same pixels as the bar's hairline.
  readonly property string outlinePath: {
    if (!showing || !popupContent || revealed < 1) return ""
    var half = strokeWidth / 2
    var r = cardRadius
    var f = fillet
    var sign = awayIsPositive ? 1 : -1

    var a0, a1, edge, far
    if (verticalBar) {
      a0 = clipY + half
      a1 = clipY + clipHeight - half
      edge = awayIsPositive ? clipX - half : clipX + clipWidth + half
      far = awayIsPositive ? clipX + clipWidth - half : clipX + half
    } else {
      a0 = clipX + half
      a1 = clipX + clipWidth - half
      edge = awayIsPositive ? clipY - half : clipY + clipHeight + half
      far = awayIsPositive ? clipY + clipHeight - half : clipY + half
    }

    function pt(a, p) {
      return root.verticalBar ? (p + " " + a) : (a + " " + p)
    }

    return "M " + pt(a0 - f, edge)
      + " Q " + pt(a0, edge) + " " + pt(a0, edge + sign * f)
      + " L " + pt(a0, far - sign * r)
      + " Q " + pt(a0, far) + " " + pt(a0 + r, far)
      + " L " + pt(a1 - r, far)
      + " Q " + pt(a1, far) + " " + pt(a1, far - sign * r)
      + " L " + pt(a1, edge + sign * f)
      + " Q " + pt(a1, edge) + " " + pt(a1 + f, edge)
  }

  // Full opacity whenever it is drawn, deliberately not following the card's
  // fade. This is not decoration on the panel; over the notch span it *is* the
  // bar's edge, so a fade would leave the bar with an unstyled gap for as long
  // as the panel takes to roll up. The card fades, the panel folds back into
  // the bar, and the line stays solid until the hairline takes it back.
  Shape {
    parent: root.popupContent ? root.popupContent : root
    visible: root.notching
    width: root.popupContent ? root.popupContent.width : 0
    height: root.popupContent ? root.popupContent.height : 0
    preferredRendererType: Shape.CurveRenderer
    z: 1000

    // Widest first, so the halo sits under the hairline itself. Three cheap
    // strokes rather than a blurred layer: this is a full-screen surface and
    // an offscreen blur pass per frame is not worth a glow.
    ShapePath {
      strokeWidth: root.strokeWidth * 6
      strokeColor: Util.alpha(root.host.edgeColor, 0.05)
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathSvg { path: root.outlinePath }
    }

    ShapePath {
      strokeWidth: root.strokeWidth * 3
      strokeColor: Util.alpha(root.host.edgeColor, 0.11)
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathSvg { path: root.outlinePath }
    }

    ShapePath {
      strokeWidth: root.strokeWidth
      strokeColor: root.host.edgeColor
      fillColor: "transparent"
      capStyle: ShapePath.FlatCap
      PathSvg { path: root.outlinePath }
    }
  }
}
