import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.modules.bar as Bar
import qs.modules.calendar as CalendarPanel
import qs.modules.dashboard as Dashboard
import qs.modules.launcher as Launcher
import qs.modules.menu as Menu
import qs.modules.notifications as Notifications
import qs.modules.osd as Osd
import qs.modules.pomodoro as PomodoroPanel
import qs.modules.session as Session
import qs.modules.sidebar as Sidebar
import qs.modules.tasks as TasksPanel
import qs.modules.messages as MessagesPanel
import qs.modules.utilities as Utilities
import qs.modules.bar.popouts as BarPopouts
import qs.modules.utilities.toasts as Toasts

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property Bar.BarWrapper bar
    required property Bar.TabBar tabs
    required property real borderThickness

    readonly property alias osd: osd
    readonly property alias osdWrapper: osdWrapper
    readonly property alias notifications: notifications
    readonly property alias session: session
    readonly property alias sessionWrapper: sessionWrapper
    readonly property alias launcher: launcher
    readonly property alias menu: menu
    readonly property alias dashboard: dashboard
    readonly property alias popouts: popoutsWrapper.content
    readonly property alias popoutsWrapper: popoutsWrapper
    readonly property alias utilities: utilities
    readonly property alias toasts: toasts
    readonly property alias sidebar: sidebar
    readonly property alias tasks: tasks
    readonly property alias messages: messages
    readonly property alias calendar: calendar
    readonly property alias pomodoro: pomodoro

    // Width the messages column currently occupies. It is the one panel that
    // owns a whole border for its full height, so it is the one a centred
    // panel has to be told about; every other panel on that border dodges by
    // height instead. Animates with the panel, which slides rather than
    // appears.
    readonly property real rightReserved: messages.width * (1 - messages.offsetScale)

    // The panels whose content paints above a popout's background but below
    // the popout's own content -- every panel declared ahead of the popout
    // layer below. Overlapping one of them is what leaves a popout sandwiched,
    // so these are the ones worth testing for it.
    readonly property list<Item> panelsUnderPopouts: [osdWrapper, notifications, sessionWrapper, launcher, menu, dashboard, tasks, calendar, pomodoro, messages]

    // Whether the bar popout has landed on one of them. A popout is anchored
    // to the bar wherever the pointer is and cannot dodge, so it takes a
    // ground of its own instead: see modules/bar/popouts/ClipWrapper.qml.
    readonly property bool popoutOverPanel: !popouts.isDetached && panelsUnderPopouts.some(p => root.overlaps(popoutsWrapper, p))

    // Empty counts as apart: a closed drawer on the right edge folds to no
    // width but stays visible, and a popout hanging from the right tab would
    // otherwise land on the OSD and the session drawer while both are shut.
    function overlaps(a: Item, b: Item): bool {
        const empty = item => !item.visible || item.width <= 0 || item.height <= 0;
        return !empty(a) && !empty(b) && a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
    }

    // The sideways dodge a centred panel takes to clear the reserved column:
    // half of it, so the panel's centre lands in the middle of what is left.
    // Clamped by the room the panel has to give, so one too wide for the free
    // space stays against the left border instead of sliding out past it.
    function centreDodge(panel: Item): real {
        return -Math.min(rightReserved, Math.max(0, width - panel.implicitWidth)) / 2;
    }

    anchors.fill: parent
    anchors.margins: borderThickness
    anchors.leftMargin: bar.implicitWidth
    // Below the tabs, in the tabs layout, so the notifications, the sidebar
    // and the messages column start under the right one instead of behind
    // it. The dashboard is the exception: it reaches back up to the border.
    anchors.topMargin: borderThickness + tabs.depth

    Item {
        id: osdWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sessionWrapper.anchors.rightMargin + session.width * (1 - session.offsetScale)
        clip: sidebar.visible || session.visible

        implicitWidth: osd.implicitWidth * (1 - osd.offsetScale)
        implicitHeight: osd.implicitHeight

        Osd.Wrapper {
            id: osd

            screen: root.screen
            screenState: root.screenState
            sidebarOrSessionVisible: sidebar.visible || session.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Notifications.Wrapper {
        id: notifications

        screenState: root.screenState
        sidebarPanel: sidebar
        osdPanel: osdWrapper
        sessionPanel: sessionWrapper
        utilitiesPanel: utilities

        anchors.top: parent.top
        anchors.right: parent.right

        // Stand off the messages panel, which takes this same border for its
        // whole height. Every other panel on this edge is dodged by height --
        // the sidebar starts below this column, the osd and the session are
        // clamped against it -- but a full-height column leaves no height to
        // dodge into, so a popup that arrives while it is open moves left of
        // it instead.
        anchors.rightMargin: root.rightReserved
    }

    Item {
        id: sessionWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sidebar.width * (1 - sidebar.offsetScale)
        clip: sidebar.visible

        implicitWidth: session.implicitWidth * (1 - session.offsetScale)
        implicitHeight: session.implicitHeight

        Session.Wrapper {
            id: session

            screenState: root.screenState
            sidebarVisible: sidebar.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Launcher.Wrapper {
        id: launcher

        screen: root.screen
        screenState: root.screenState
        panels: root

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.centreDodge(launcher)
        anchors.bottom: parent.bottom
    }

    Menu.Wrapper {
        id: menu

        screen: root.screen
        screenState: root.screenState

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.centreDodge(menu)
        anchors.bottom: parent.bottom
    }

    Dashboard.Wrapper {
        id: dashboard

        screenState: root.screenState
        // In the tabs layout the dashboard grows out of the centre tab rather
        // than dropping below it. The tab sits the tabs' depth above this
        // item, its top on the border, and the dashboard's top stays there.
        island: root.tabs.active
        origin: Qt.rect(root.tabs.centreTab.x - root.bar.implicitWidth, -root.tabs.depth, root.tabs.centreTab.width, root.tabs.depth)
        // Centred, dodging the messages column like every centred panel. In
        // the tabs layout a wide tab (media, performance) reaches over the
        // side tabs rather than pushing it off centre: it covers them until
        // it closes (see TabBar.underDashboard).
        restingX: Math.round((root.width - dashboard.implicitWidth) / 2 + root.centreDodge(dashboard))
    }

    TasksPanel.Wrapper {
        id: tasks

        screen: root.screen
        screenState: root.screenState
        availableWidth: root.width - root.rightReserved

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.centreDodge(tasks)
        anchors.bottom: parent.bottom
    }

    CalendarPanel.Wrapper {
        id: calendar

        screen: root.screen
        screenState: root.screenState
        availableWidth: root.width - root.rightReserved

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.centreDodge(calendar)
        anchors.bottom: parent.bottom
    }

    PomodoroPanel.Wrapper {
        id: pomodoro

        screenState: root.screenState

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.centreDodge(pomodoro)
        anchors.bottom: parent.bottom
    }

    MessagesPanel.Wrapper {
        id: messages

        screen: root.screen
        screenState: root.screenState

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
    }

    BarPopouts.ClipWrapper {
        id: popoutsWrapper

        screen: root.screen
        borderThickness: root.borderThickness
        overPanel: root.popoutOverPanel
        fromTop: root.tabs.active
        room: root.tabs.popoutRoom
    }

    Utilities.Wrapper {
        id: utilities

        screenState: root.screenState
        sidebar: sidebar
        popouts: popoutsWrapper.content

        anchors.bottom: parent.bottom
        anchors.right: parent.right
    }

    Toasts.Toasts {
        id: toasts

        anchors.bottom: sidebar.visible ? parent.bottom : utilities.top
        anchors.right: sidebar.left
        anchors.margins: Tokens.padding.medium
    }

    Sidebar.Wrapper {
        id: sidebar

        screenState: root.screenState

        anchors.top: notifications.bottom
        anchors.bottom: utilities.top
        anchors.right: parent.right
        anchors.topMargin: -notifications.anchors.topMargin
    }
}
