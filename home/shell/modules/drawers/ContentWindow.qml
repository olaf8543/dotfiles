pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia
import Caelestia.Blobs
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services
import qs.modules.bar

StyledWindow {
    id: root

    readonly property alias bar: bar
    readonly property alias tabs: tabs
    readonly property alias interactionWrapper: interactions

    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool hasSpecialWorkspace: (monitor?.lastIpcObject.specialWorkspace?.name.length ?? 0) > 0
    readonly property bool hasFullscreenOnNormalWs: monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false
    readonly property bool hasFullscreen: {
        if (hasSpecialWorkspace) {
            const specialName = monitor?.lastIpcObject.specialWorkspace?.name;
            if (!specialName)
                return false;
            const specialWs = Hypr.workspaces.values.find(ws => ws.name === specialName);
            return specialWs?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
        }
        return hasFullscreenOnNormalWs;
    }

    // The dashboard joins the keyboard-taking drawers only when it was opened
    // deliberately (see ScreenState.dashboardKeyboard) — a dashboard that
    // drifts open under the pointer must not swallow keystrokes.
    readonly property bool dashboardHasKeyboard: (screenState?.dashboard ?? false) && screenState.dashboardKeyboard && contentItem.Config.dashboard.enabled

    property real fsTransitionProg: hasFullscreen ? 1 : 0
    readonly property real sdfBorderOffset: 2 * fsTransitionProg // SDFs joins are not exact, so offset by 2px to ensure nothing shows
    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg)
    readonly property real borderRounding: contentItem.Config.border.rounding * (1 - fsTransitionProg)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness

    property color surfaceColour: Colours.tPalette.m3surface

    readonly property int dragMaskPadding: {
        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        // Without a monitor there is no way to tell whether this screen is
        // empty, and the padding is an input frame around the whole window:
        // claim nothing rather than swallow clicks meant for what is under it.
        if (!monitor)
            return 0;

        if (monitor.lastIpcObject.specialWorkspace?.name || monitor.activeWorkspace?.lastIpcObject.windows > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        screenState.menu = false;
        screenState.session = false;
        screenState.dashboard = false;
        screenState.tasks = false;
        screenState.messages = false;
        screenState.calendar = false;
        screenState.pomodoro = false;
        panels.popouts.close();
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (hasSpecialWorkspace && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: screenState.launcher || screenState.menu || screenState.session || screenState.tasks || screenState.messages || screenState.calendar || screenState.pomodoro || screenState.osdEqualiser || dashboardHasKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: hasFullscreen ? emptyRegion : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on fsTransitionProg {
        Anim {}
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + bar.implicitWidth
        y: panels.notifications.y + root.borderThickness + tabs.depth
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width
            y: panels.osdWrapper.y + root.borderThickness + tabs.depth
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + root.borderThickness
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        tabs: tabs
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled))
                return true;
            if (s.menu)
                return true;
            if (s.tasks || s.messages || s.calendar || s.pomodoro)
                return true;
            if (!conf.dashboard.showOnHover && s.dashboard && conf.dashboard.enabled)
                return true;
            if (root.dashboardHasKeyboard)
                return true;
            // The equaliser face of the OSD is driven from the keyboard, so it
            // needs the grab that actually routes keys to this window. The
            // OSD's other faces do not: they are pointer and hover driven.
            if (s.osdEqualiser)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            return false;
        }
        windows: [root]
        onCleared: {
            root.screenState.launcher = false;
            root.screenState.menu = false;
            root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            root.screenState.dashboardKeyboard = false;
            root.screenState.tasks = false;
            root.screenState.messages = false;
            root.screenState.calendar = false;
            root.screenState.pomodoro = false;
            // OSD before the face, so the exit keeps the face it had.
            root.screenState.osd = false;
            root.screenState.osdEqualiser = false;
            panels.popouts.hasCurrent = false;
            bar.closeTray();
            tabs.closeTray();
        }
    }

    Connections {
        function onPopoutToggleRequested(mode: string): void {
            const popouts = panels.popouts;
            // detachedMode must be checked ("any" = a nexus page): queuedMode
            // goes stale after close() and is never set by a "winfo" detach.
            // Known limit: navigating inside the open nexus does not update
            // queuedMode, so toggling the originally opened mode still closes.
            const alreadyShowingMode = popouts.detachedMode === "any" && popouts.queuedMode === mode;
            if (alreadyShowingMode)
                popouts.close();
            else
                popouts.detach(mode);
        }

        target: root.screenState
    }

    StyledRect {
        anchors.fill: parent
        opacity: (root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Colours.palette.m3scrim

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.surfaceColour.a
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            blurMax: 15
            shadowColor: Qt.alpha(Colours.palette.m3shadow, Math.max(0, root.shadowOpacity))
        }

        BlobGroup {
            id: blobGroup

            color: root.surfaceColour
            smoothing: root.contentItem.Config.border.smoothing
        }

        BlobInvertedRect {
            anchors.fill: parent
            anchors.margins: -50 // Make border thicker to smooth out bulge from closed drawers
            group: blobGroup
            radius: root.borderRounding
            borderLeft: bar.implicitWidth - anchors.margins - root.sdfBorderOffset
            borderRight: root.borderThickness - anchors.margins - root.sdfBorderOffset
            borderTop: root.borderThickness - anchors.margins - root.sdfBorderOffset
            borderBottom: root.borderThickness - anchors.margins - root.sdfBorderOffset
        }

        TabBg {
            id: leftTabBg

            tab: tabs.leftTab
            hanging: tabs.popoutTab === tab ? [popoutBg] : []
        }

        // The dashboard grows out of this tab and draws itself from the tab's
        // own rect onwards (see modules/dashboard/Wrapper.qml), so this one
        // steps aside while it is out: two blobs there would meet in a fillet
        // of their own instead of reading as one shape.
        TabBg {
            id: centreTabBg

            tab: tabs.centreTab
            aside: panels.dashboard.island && panels.dashboard.shown
        }

        TabBg {
            id: rightTabBg

            tab: tabs.rightTab
            hanging: tabs.popoutTab === tab ? [popoutBg, sidebarBg, notifsBg, messagesBg] : [sidebarBg, notifsBg, messagesBg]
        }

        TabBg {
            id: notifTabBg

            tab: tabs.notifTab
            reveal: tabs.notifTab.reveal
        }

        PanelBg {
            id: dashBg

            panel: panels.dashboard
            // Grown out of the centre tab, it grows in place rather than
            // travelling, and stretching it as its centre moves down would
            // read as a wobble.
            deformAmount: panels.dashboard.island ? 0 : 0.1

            // Closed, the dashboard still stands as the centre tab's rect, and
            // drawn there over the tab's own blob the two would meet in a
            // fillet that bulges the tab. So it draws nothing until it opens,
            // when the tab's blob steps aside, and starts at the tab's
            // rounding so the hand-over does not show.
            implicitWidth: !panels.dashboard.island || panels.dashboard.shown ? panel.width : 0
            radius: panels.dashboard.island ? Tokens.rounding.large + (Tokens.rounding.extraLarge - Tokens.rounding.large) * panels.dashboard.progress : Tokens.rounding.extraLarge
        }

        PanelBg {
            id: launcherBg

            panel: panels.launcher
            deformAmount: 0.1
        }

        PanelBg {
            id: menuBg

            panel: panels.menu
            deformAmount: 0.1
        }

        PanelBg {
            id: tasksBg

            panel: panels.tasks
            deformAmount: 0.1
        }

        PanelBg {
            id: messagesBg

            panel: panels.messages
            deformAmount: 0.1
            joined: rightTabBg.joinGrown(messagesBg)
            topLeftRadius: rightTabBg.leftReach?.bg === messagesBg ? radius * (1 - joined) : -1
        }

        PanelBg {
            id: calendarBg

            panel: panels.calendar
            deformAmount: 0.1
        }

        PanelBg {
            id: pomodoroBg

            panel: panels.pomodoro
            deformAmount: 0.1
        }

        PanelBg {
            id: sessionBg

            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.session.x + bar.implicitWidth
            implicitWidth: panels.session.width
        }

        PanelBg {
            id: sidebarBg

            panel: panels.sidebar
            deformAmount: 0.03
            joined: rightTabBg.joinGrown(sidebarBg)
            topLeftRadius: rightTabBg.leftReach?.bg === sidebarBg ? radius * (1 - joined) : -1
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2 + joinOverlap
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [utilsBg]
            bottomLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            id: osdBg

            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.osd.x + bar.implicitWidth
            implicitWidth: panels.osd.width
        }

        PanelBg {
            id: notifsBg

            panel: panels.notifications
            joined: rightTabBg.joinGrown(notifsBg)
            topLeftRadius: rightTabBg.leftReach?.bg === notifsBg ? radius * (1 - joined) : -1
        }

        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
        }

        PanelBg {
            id: popoutBg

            // Extra width to prevent vertical movement deformation partially detaching panel from bar.
            // None under a tab: reaching sideways there would only reach into the gap beside it.
            property real extraWidth: panels.popouts.isDetached || tabs.active ? 0 : 0.2

            panel: panels.popoutsWrapper
            deformAmount: panels.popouts.isDetached ? 0.05 : panels.popouts.hasCurrent ? 0.15 : 0.1
            joined: Math.max(leftTabBg.joinGrown(popoutBg), rightTabBg.joinGrown(popoutBg))
            topLeftRadius: rightTabBg.leftReach?.bg === popoutBg ? radius * (1 - joined) : -1
            topRightRadius: leftTabBg.rightReach?.bg === popoutBg ? radius * (1 - joined) : -1
            spanX: panels.popoutsWrapper.x + panels.popouts.x + bar.implicitWidth - panels.popouts.width * extraWidth
            spanWidth: panels.popouts.width * (1 + extraWidth)
            clampLeft: rightTabBg.leftReach?.bg === popoutBg ? rightTabBg.leftReach.clampEdge : -Infinity
            clampRight: leftTabBg.rightReach?.bg === popoutBg ? leftTabBg.rightReach.clampEdge : Infinity

            Behavior on extraWidth {
                Anim {}
            }
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        tabs: tabs
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            tabs: tabs
            borderThickness: root.borderThickness

            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            // The popout shows only as much of itself as its background,
            // trimmed to the tab it drops out of (see PanelBg.clampLeft).
            popoutsWrapper.insetLeft: popoutBg.x - popoutBg.spanX
            popoutsWrapper.insetRight: popoutBg.spanX + popoutBg.spanWidth - popoutBg.x - popoutBg.width
            utilities.deformMatrix: utilsBg.rawDeformMatrix

            dashboard.transform: Matrix4x4 {
                matrix: dashBg.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: launcherBg.deformMatrix
            }
            menu.transform: Matrix4x4 {
                matrix: menuBg.deformMatrix
            }
            tasks.transform: Matrix4x4 {
                matrix: tasksBg.deformMatrix
            }
            messages.transform: Matrix4x4 {
                matrix: messagesBg.deformMatrix
            }
            calendar.transform: Matrix4x4 {
                matrix: calendarBg.deformMatrix
            }
            pomodoro.transform: Matrix4x4 {
                matrix: pomodoroBg.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: notifsBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            anchors.top: parent.top
            anchors.bottom: parent.bottom

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
        }

        TabBar {
            id: tabs

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts
            dashboardProgress: panels.dashboard.island ? panels.dashboard.progress : 0
            dashboardSpan: Qt.point(bar.implicitWidth + panels.dashboard.restingX, bar.implicitWidth + panels.dashboard.restingX + panels.dashboard.implicitWidth)
            rightReachEdge: rightTabBg.width > 0 ? rightTabBg.x : width

            fullscreen: root.hasFullscreen
        }
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15
        // How far it runs on as one shape with the tab it drops out of, 0 to
        // 1 (see TabBg.leftReach). Joined, its top corner on that side
        // squares off and it reaches up into the tab: two shapes that stop
        // blending and only touch would show a faint seam where their edges
        // meet.
        property real joined
        readonly property real joinOverlap: Math.min(radius, tabs.depth) * joined
        // The panel's span along x, before the tab it drops out of trims it.
        property real spanX: panel.x + bar.implicitWidth
        property real spanWidth: panel.width
        // How far out the tab has grown over the panel on each side (see
        // TabBg.leftReach). A panel wider than its tab reaches no further
        // than the tab does: while it is shallower than its own corners, the
        // part past the tab would hang in the gap beside it as a dark sliver,
        // with nothing above it to join.
        property real clampLeft: -Infinity
        property real clampRight: Infinity

        group: blobGroup
        x: Math.max(spanX, clampLeft)
        y: panel.y + root.borderThickness + tabs.depth - joinOverlap
        implicitWidth: Math.max(0, Math.min(spanX + spanWidth, clampRight) - x)
        implicitHeight: panel.height + joinOverlap
        radius: Tokens.rounding.extraLarge
        // Joined, it holds its shape: the tab runs straight on into its edge
        // and does not stretch with it, so a squash would step that edge in
        // from the tab's.
        deformScale: (deformAmount * Config.appearance.deformScale) / 10000 * (1 - joined)
    }

    // A tab's background: the part of the tab below the border, which the
    // frame does not already draw. It starts at the frame's inner edge like
    // every panel background does, so it joins the border the same way, and
    // stays inside the side borders it is pressed against.
    component TabBg: BlobRect {
        required property Item tab
        // How far the tab has dropped out of the border, 0 to 1: the gap
        // tabs come and go this way (see TabBar.GapTab).
        property real reveal: 1
        // Whether another blob is drawing this tab for now. Gone rather than
        // hidden: a hidden blob still melds into its neighbours.
        property bool aside
        // The backgrounds of the panels that drop out of this tab: its
        // popouts, and under the right tab the sidebar and the notification
        // popups.
        property list<PanelBg> hanging
        // The panel reaching furthest past the tab on each side. A panel
        // wider than the tab would leave its top corner hanging in the gap
        // beside it, so the tab grows out over it. {bg, past, joined, grown,
        // edge, clampEdge}
        //
        // - joined: 0 to 1, how far the two run on as one shape at that
        //   edge: the tab's bottom corner and the panel's top corner square
        //   off, and at 1 they stop blending. It follows how far the panel
        //   reaches past the tab, over a couple of corners: a panel sliding
        //   in sideways (messages, the sidebar) blends with the tab like any
        //   two blobs until its edge is well clear, and one dropping out
        //   much wider (most popouts) is joined from its first frame.
        // - grown: 0 to 1, how far the tab has grown out over the panel. A
        //   dropping panel grows it as it deepens, fully once a couple of
        //   corners deep, the way the centre tab grows into the dashboard.
        // - clampEdge: the furthest the panel itself shows (see
        //   PanelBg.clampLeft), so a shallow panel never pokes out past the
        //   tab into the gap.
        //
        // Only the part of a panel inside the walls counts: one still sliding
        // in from off screen does not reach past a tab pressed against that
        // wall.
        readonly property var leftReach: reachPast(true)
        readonly property var rightReach: reachPast(false)

        function reachPast(left: bool): var {
            const low = bar.implicitWidth;
            const high = root.width - root.borderThickness;
            const tabLeft = Math.max(tab.x, low);
            const tabRight = Math.min(tab.x + tab.width, high);
            let best = null;
            for (const bg of hanging) {
                const panel = bg.panel;
                if (!panel.visible || panel.width <= 0 || panel.height <= 0 || panel.y > 1)
                    continue;
                const past = left ? tabLeft - Math.max(bg.spanX, low) : Math.min(bg.spanX + bg.spanWidth, high) - tabRight;
                if (past <= 0 || (best && past <= best.past))
                    continue;
                const deep = CUtils.clamp(panel.height / (bg.radius * 2), 0, 1);
                const joined = CUtils.clamp(past / (bg.radius * 2), 0, 1);
                const grown = Math.min(deep, joined);
                best = {
                    bg: bg,
                    past: past,
                    joined: joined,
                    grown: grown,
                    edge: left ? tabLeft - past * grown : tabRight + past * grown,
                    clampEdge: left ? tabLeft - past * deep : tabRight + past * deep
                };
            }
            return best;
        }

        // How far the panel `bg` runs on as one shape with this tab, 0 to 1,
        // from either side.
        function joinGrown(bg: PanelBg): real {
            return Math.max(leftReach?.bg === bg ? leftReach.joined : 0, rightReach?.bg === bg ? rightReach.joined : 0);
        }

        group: blobGroup
        x: Math.max(leftReach?.edge ?? tab.x, bar.implicitWidth)
        y: root.borderThickness
        implicitWidth: tab.visible && !aside ? Math.max(0, Math.min(rightReach?.edge ?? tab.x + tab.width, root.width - root.borderThickness) - x) : 0
        // Square over a panel's edge once grown out to it, as is the
        // panel's top corner under it (PanelBg.joined), so the two edges run
        // on as one. They then stop blending as well: a smooth union of two
        // edges in line bulges out where they meet.
        bottomLeftRadius: leftReach ? radius * (1 - leftReach.grown) : -1
        bottomRightRadius: rightReach ? radius * (1 - rightReach.grown) : -1
        exclude: [leftReach, rightReach].filter(reach => reach && reach.joined >= 1).map(reach => reach.bg)
        implicitHeight: tabs.depth * reveal
        radius: Tokens.rounding.large
        // Where a side tab's bottom edge meets a side wall, the corner is one
        // of the frame's own inner corners, so it takes the frame's rounding
        // (the window rounding) rather than the wide fillet the tabs drop out
        // of the top border with.
        sideWallSmoothing: root.borderRounding
        deformScale: 0
    }
}
