# oh.hover-popouts

Caelestia-style hover popouts for the Omarchy bar, without forking a single
Omarchy plugin.

Rest the cursor on a bar icon and its panel unrolls out of the bar; move onto
the panel and it stays open while you use it; leave both and it closes again. A
click still opens a panel and now also pins it, so a pinned panel ignores the
cursor and closes the way it always did.

An open panel is flush against the bar, square-cornered where the two meet, and
carries no border of its own. Instead one hairline is drawn for both: it runs
along the bar's inner edge, flares into the panel's sides through a pair of
concave fillets, and wraps its three free sides — so the panel reads as a piece
of the bar that grew out of the icon rather than a card floating under it.

## Install / remove

Add one entry to the bar layout in `~/.config/omarchy/shell.json` (any section —
the widget has zero size):

```json
{
  "id": "oh.hover-popouts",
  "openDelay": 80,
  "closeDelay": 320,
  "animate": true
}
```

`shell.json` and plugin code both hot-reload on save; a new QML _file_ needs
`omarchy restart shell`. Removing that entry removes every behavior described
here, and every panel goes back to exactly what Omarchy shipped.

Popup borders themselves are thinned natively, not by this plugin, in
`~/.config/omarchy/shell.toml`:

```toml
[popups]
border-width = 1
```

That file is Omarchy's machine-level override — watched live, layered over
whatever theme is active, so it survives theme switches.

## Settings

Every setting is optional; the entry above only spells out the ones worth tuning
first.

| Setting            | Default                            | Meaning                                                |
| ------------------ | ---------------------------------- | ------------------------------------------------------ |
| `openDelay`        | `80`                               | ms the cursor must rest on an icon before it opens     |
| `closeDelay`       | `320`                              | ms after the cursor leaves icon + panel before closing |
| `animate`          | `true`                             | unroll the panel out of the bar edge as it opens       |
| `revealDuration`   | `180`                              | ms that unroll takes                                   |
| `collapseDuration` | `110`                              | ms the panel takes to roll back up when it closes      |
| `attach`           | `true`                             | flush, square-cornered, one continuous outline         |
| `fillet`           | corner radius + 5                  | radius of the curve where the panel leaves the bar     |
| `edge`             | `true`                             | hairline along the bar's inner edge                    |
| `edgeThickness`    | `1`                                | thickness of that hairline and of a panel's outline    |
| `edgeColor`        | `Color.popups.border`              | color of both                                          |
| `edgeGlow`         | `true`                             | soft halo around the hairline and the outline          |
| `notch`            | `true`                             | open the hairline where a panel is attached            |
| `prewarm`          | `true`                             | scan Bluetooth while the cursor is on the bar          |
| `prewarmWifi`      | `false`                            | scan Wi-Fi too — it stalls the shell, see below        |
| `prewarmScan`      | `4000`                             | ms of scanning per visit to the bar                    |
| `prewarmLinger`    | `5000`                             | ms the warm window lasts after the cursor leaves       |
| `exclude`          | `["omarchy.menu", "omarchy.tray"]` | module ids left click-only                             |
| `debug`            | `false`                            | log discovery and every hover transition               |

Turning `attach` off restores the stock floating card (its own gap, its own
border, all four corners rounded) and hover still works. `animate: false` keeps
the card's stock opacity fade and nothing else.

With `debug` on, `qs -p /usr/share/omarchy/shell log | grep hover-popouts`
prints one line per widget saying whether hover is wired up, plus each open and
close.

Widgets currently driven on this bar: audio, network, bluetooth, monitor, power,
weather, agents, notification-center, omodoro, calendar. Widgets with no panel
(indicators, keyboard-layout, system-update) and widgets whose popup already
runs on hover (window-shelf, per-monitor-workspaces) are skipped automatically.

## Warming Bluetooth and Wi-Fi

Both panels only scan while they are open — the right call for a click-driven
panel, but with hover-open it means the first second of every open is spent
watching an empty list fill in. `Prewarm.qml` treats the cursor arriving
anywhere on the bar as a signal that a panel may be coming, and turns on
Bluetooth discovery for one bounded burst (`prewarmScan`) per visit. Whatever
the scan finds stays in Quickshell's own device models, so the panel opens onto
a populated list.

The Wi-Fi half is behind `prewarmWifi` and off by default. Turning
NetworkManager's scanner on blocks the shell's QML thread — measured at ~400ms
on this machine — and the prewarm fires exactly when the cursor reaches the bar,
so that stall lands on top of the open delay of whichever panel the cursor was
actually heading for. With `openDelay` at 150, hover-to-open measured 157ms with
the Wi-Fi scan off and 550-650ms with it on; that 0.5s of dead bar was most of
what made hover feel unreactive. Bluetooth discovery costs nothing measurable
and stays on.

Both are driven through a `Binding`, so the value the panel had set is restored
when the burst ends, and nothing scans while the cursor is away from the bar — a
radio scanning on a laptop is not free. Verify it with
`bluetoothctl show | grep Discovering` while the cursor sits on the bar.

## How it stays update-proof

Nothing under `/usr/share/omarchy` is touched and no plugin is cloned, so
first-party panels keep receiving Omarchy's updates. Everything is driven from
outside through the bar's own contracts:

- `bar.moduleSlots`, `slot.moduleName`, `slot.activeItem`, `bar.slotWindow()` —
  how the bar already enumerates its widgets, one set per monitor.
- `open()` / `close()` / `opened` on a widget root — the contract
  `Bar.findPanelWidget` already requires of every panel widget, which is what
  makes `SUPER+SHIFT+A` and friends work.
- `anchorItem` on a popup — the panel's own trigger item, so the hover target is
  never a guess about which child is the button.
- `Quickshell.Bluetooth` and `Quickshell.Networking` for the warming, which are
  Quickshell's APIs rather than Omarchy's.

Seven assumptions reach past that, all in `HoverPopout.qml`. Every property this
plugin overrides is written through a `Binding` with `RestoreBindingOrValue`, so
removing the plugin puts each panel back exactly as Omarchy wrote it; the two
that only read (the pointer, the card) leave nothing behind at all:

1. **The card** is the popup's first `BorderSurface`-shaped child (it has
   `borderSpec`, `contentTopInset`, `radius`). Hover-on-the-panel, the outline
   geometry, and the reveal all come from it.
2. **The pointer.** `Ui/KeyboardPanel.qml` is a full-screen overlay-layer window
   stacked over the bar, and about 190ms after one maps, the compositor drops
   pointer focus over the bar strip: measured here, neither the bar's icons nor
   the panel's own dismissal `MouseArea` hears anything more about a cursor that
   has stopped moving, and neither hears again until it moves. Punching the bar
   strip out of the panel's input mask does not buy the bar its input back — the
   pointer is not handed down through the hole — so the stock mask is left
   alone.

   Instead the pointer is remembered. A `HoverHandler` on the panel's dismissal
   `MouseArea` (found by its own `hoveringBar` property) publishes every
   position it sees, an open seeds the icon it was opened from, and the position
   is only ever replaced, never retracted: silence means the cursor has not
   moved, not that it is gone. Each icon then hit-tests itself against that
   remembered point. Without this, a panel closed under the motionless cursor
   that opened it, its window unmapped, the icon reported itself hovered again
   and the panel reopened — the flicker.

3. **The attached look** overrides the popup's `gap` to `0`, two of the card's
   per-corner radii (`topLeftRadius`/`topRightRadius` for a top bar) to `0`, and
   the popup's `borderSpec` to `Border.none()` — the outline replaces it.
4. **The outline** is a `Shape` parented into the panel window's content item,
   which is reached as `card.parent` because `KeyboardPanel` shadows
   `contentItem` with a default alias to its content holder's children. That
   window is stacked above the bar surface, which is what lets one stroke cross
   what would otherwise be a seam between two windows. The glow is three stacked
   strokes rather than a blurred layer: this is a full-screen surface, and an
   offscreen blur pass per frame is not worth a halo.

   It is drawn at full opacity whenever it is drawn at all, and deliberately
   does not follow the card's fade. Over the notch span this stroke is not
   decoration on the panel, it _is_ the bar's edge, and the hairline is notched
   out from under it. One flag decides both, so the hairline comes back in the
   same frame the outline stops.

5. **The reveal** reparents the card into a clipping frame of ours, pinning it
   at the frame's origin, and grows the frame instead of the panel. Driving the
   panel's own `contentHeight` was the obvious way to animate this and the wrong
   one: it re-laid out several hundred rows of QML per frame, which is what made
   the unroll feel like it was dragging the panel down the screen. A clip
   rectangle costs nothing, and it is also what stops a Wi-Fi or Bluetooth list
   from being readable below the growing edge — a panel's content is not clipped
   by its own card.

   Two more things ride on the same frame. Its size animates on _every_ change,
   not just the open, so a panel that grows as devices arrive settles instead of
   lurching. And a panel opening within 250ms of another one closing starts from
   the size that one had reached, so a hover walking along the bar morphs one
   panel into the next rather than collapsing each to nothing.

   The close is the same motion in reverse, and it has to fit inside a window it
   does not own: Omarchy fades the card out over 140ms (`Ui/KeyboardPanel.qml`),
   and the frame is only on screen while the card has opacity. So the roll-up
   starts on the logical close rather than at the end of the fade, and
   `collapseDuration` is 110ms by default -- raising it past the fade buys
   nothing, because the last of it plays against an invisible panel. The
   hairline's gap is a step, not a slide: it stays open for the whole roll-up,
   where the panel's own outline -- still at full opacity -- flattens back onto
   the bar edge, and closes in one frame once there is no outline left to draw
   it. The gap slides along the bar only when one panel hands over to the next,
   where there is a panel at both ends of the slide.

6. **The focus prime.** `KeyboardPanel` takes `WlrKeyboardFocus.Exclusive` for
   75ms on every open, which makes Hyprland route every pointer event to that
   surface regardless of which output the cursor is over. That is the right
   trade for a keybinding summon and the wrong one for a hover: it lands
   mid-gesture, on the very events the hover is made of. A hover-opened panel is
   told the prime is already done, so it stays on `OnDemand`; a click (which
   pins) hands the prime back, so keyboard navigation still works where it is
   reachable.

   The flag has to be set before `panel.open()`, and re-set from its own change
   signal afterwards: `KeyboardPanel.onOpenChanged` clears it imperatively on
   every open, which destroys a declarative `Binding` on the same property
   rather than being overridden by it.

7. **Where the panel opens.** A few panels (omodoro, the clock, the weather) ask
   for `centerOnBar`. Centering is incompatible with the attached look by
   construction — the notch, the fillets and the outline are all drawn from the
   card's position, so a centered card hangs the panel out of the middle of the
   bar while its icon sits somewhere else — so while `attach` is on the flag is
   forced off and every panel grows out of its own icon.

If Omarchy changes any of them, hover degrades to click-only or the outline
stops drawing, and the debug log says which piece went missing.

Known limitation, and it is the compositor's: while a panel is open, a click on
a bar icon is lost unless the cursor moved at least a pixel first, because the
pointer focus the compositor dropped is only restored by motion. Measured with a
synthetic mouse — click at rest does nothing, jiggle-then-click pins the panel
as intended. In practice a hand on a mouse supplies that motion; a hand that has
come completely to rest has to nudge it.

## If a future Omarchy update breaks this

Check, in order:

1. `qs -p /usr/share/omarchy/shell log | grep hover-popouts` with `debug: true`.
   `click only (panel …, popup …, anchor …)` names the piece that stopped being
   found.
2. `grep -n 'anchorItem\|owner\|hoveringBar\|cardOrigin\|gap\|borderSpec\|centerOnBar' /usr/share/omarchy/shell/Ui/KeyboardPanel.qml`
   and the same for `Ui/PopupCard.qml`. The predicates to re-align live in
   `HoverPopout.qml` — `isPopup()`, `isCard()`, `isPanelWidget()`.
3. If `Ui/KeyboardPanel.qml` ever grows real hover support (its header already
   lists `triggerMode: "hover"` and `containsMouse` as "missing on purpose"),
   delete this plugin and use that instead.

Fallback if the outside-in approach stops working: clone the panels and patch
them directly, accepting that a clone freezes at the version it was cloned from.

```bash
omarchy plugin clone omarchy.audio   # -> ~/.config/omarchy/plugins/<user>.audio
```

Then, in the clone's `Panel.qml`, wire hover onto the existing button and panel:

```qml
  BarIconButton {
    id: button
    // ... stock contents unchanged ...
  }

  // Hover open: the bar button already publishes a hover flag.
  Timer {
    id: hoverOpenTimer
    interval: 150
    onTriggered: if (button.tooltipHovered && !root.opened) root.open()
  }

  Timer {
    id: hoverCloseTimer
    interval: 320
    onTriggered: if (!button.tooltipHovered && !panelHover.hovered) root.close()
  }

  onOpenedChanged: if (!opened) hoverCloseTimer.stop()

  Connections {
    target: button
    function onTooltipHoveredChanged() {
      if (button.tooltipHovered) { hoverCloseTimer.stop(); hoverOpenTimer.restart() }
      else { hoverOpenTimer.stop(); if (root.opened) hoverCloseTimer.restart() }
    }
  }

  KeyboardPanel {
    id: panel
    gap: 0                  // flush against the bar
    // ... stock contents unchanged ...

    // Keeps the panel open while the cursor is on it.
    HoverHandler { id: panelHover }

    // And this is what a clone still has to solve: while the panel is up, the
    // compositor stops reporting a motionless cursor over the bar, so
    // `button.tooltipHovered` goes false under a cursor that never left and
    // `hoverCloseTimer` closes the panel. A mask hole over the bar strip does
    // not fix it. Read the pointer off this window's own dismissal MouseArea
    // and remember the last position instead, the way `HoverPopout.qml` does.
  }
```

That snippet is the idea in miniature; the outline, the warming, and the
remembered pointer are the rest of it.
