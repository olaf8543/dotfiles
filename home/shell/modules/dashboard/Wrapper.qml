pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ScreenState screenState

    // Whether the dashboard grows out of the centre tab (the tabs layout)
    // instead of sliding down out of the top border. It then starts as the
    // tab and grows in place, its top staying on the border, so this item is
    // the island as it stands, which its blob follows. The content holds
    // still inside it, at the size and place it comes to rest at, and is
    // never laid out at any other size: the island reveals it instead.
    property bool island
    // The rect it grows out of, in the parent's coordinates: the centre tab.
    property rect origin
    // The x its left edge comes to rest at, in the parent's coordinates.
    property real restingX

    readonly property real nonAnimHeight: (content.item as Content)?.nonAnimHeight ?? 0
    readonly property bool shouldBeActive: screenState.dashboard && Config.dashboard.enabled
    property real offsetScale: shouldBeActive ? 0 : 1
    // How far the island has grown, 0 as the tab and 1 as the dashboard. The
    // spatial curve carries it a little past 1 as it opens, which is the
    // spring it settles with, but never below 0: closing, it must not shrink
    // past the tab it turns back into.
    readonly property real progress: Math.max(0, 1 - offsetScale)
    // Whether any of it is out. Read this, not visible: the item stays
    // visible while closed (see the content loader below).
    readonly property bool shown: offsetScale < 1

    function grown(from: real, to: real): real {
        return from + (to - from) * progress;
    }

    // Warm the agent usage cache at startup, so both the dash card and the
    // Agents tab have data to paint the first time they open.
    Component.onCompleted: AgentUsage.refresh("limits")

    x: island ? grown(origin.x, restingX) : restingX
    y: island ? origin.y : (-implicitHeight - 5) * offsetScale
    width: island ? grown(origin.width, implicitWidth) : implicitWidth
    height: island ? grown(origin.height, implicitHeight) : implicitHeight
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 854 // Hard coded fallback for first open
    opacity: island ? 1 : 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    // A few frames, for the content's one faint draw (see content.warmed).
    FrameAnimation {
        running: !content.warmed && content.status === Loader.Ready
        onTriggered: {
            if (currentFrame >= 3)
                content.warmed = true;
        }
    }

    // What the island reveals the content through: the island, less the
    // padding the content keeps clear along its sides and bottom (the margins
    // in Content.qml). The cut edge then stays inside the island's rounded
    // corners as it grows, and at rest it hides nothing.
    Item {
        id: reveal

        readonly property real inset: root.island ? Tokens.padding.large : 0

        x: inset
        width: Math.max(0, root.width - inset * 2)
        height: Math.max(0, root.height - inset)
        clip: root.island

        Loader {
            id: content

            // Grown out of the tab, the content fades in over the second half
            // of the growth, once the island is most of the way to holding
            // it, and out over the first half of the shrink, before the
            // clock comes back.
            // Whether it has been drawn once. Until then it shows at an
            // opacity too faint to see but enough for the scene graph to
            // draw it: the first draw builds the view's texture and the
            // glyphs, and on the first open it stalled the growth by about
            // 100ms. Fully transparent, it would not be drawn at all.
            property bool warmed

            x: root.island ? root.restingX - root.x - reveal.x : (reveal.width - width) / 2
            y: root.island ? 0 : reveal.height - height
            opacity: root.island ? Math.max(warmed ? 0 : 0.002, CUtils.clamp(root.progress * 2 - 1, 0, 1)) : 1

            // Built once, with the shell, and kept while closed. Building it
            // on open stalled the first frame of the growth by about 440ms,
            // so the island froze and then jumped. It is built synchronously:
            // incubated in the background it came up with an empty tab strip
            // and the calendar rows piled up. Closed, it is disabled and fully
            // transparent rather than invisible, for the same reason: layouts
            // drop invisible children. Its live feeds and endless animations
            // key off enabled, so closed it neither polls nor repaints.
            enabled: root.shown
            active: Config.dashboard.enabled

            sourceComponent: Content {
                screenState: root.screenState
            }
        }
    }
}
