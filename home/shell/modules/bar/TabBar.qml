pragma ComponentBehavior: Bound

import "components"
import "components/tabs"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import qs.components
import qs.services
import qs.utils
import qs.modules.bar.popouts as BarPopouts

// The tabs layout (bar.layout: "tabs"): the bar's entries cut at its spacers
// into three tabs hanging from the top border, so the usual entries put the
// workspaces and minimised windows on the left, the clock in the centre and
// the rest on the right, with the wallpaper showing between them.
//
// One more tab comes and goes in a gap: the notification tab, centred
// between the clock and the right tab while a popup is up.
//
// This item lays the tabs out and routes hover and the wheel over them; it
// paints no background. ContentWindow draws each tab as a blob joined to the
// border, the same way it draws every drawer, which is what lets a popout or
// the dashboard drop out of a tab and stay joined to it.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts
    required property bool fullscreen

    readonly property bool disabled: Strings.testRegexList(Config.bar.excludedScreens, screen.name)
    readonly property bool active: Config.bar.layout === BarLayout.Tabs && !disabled

    // How far the tabs hang below the top border right now. Everything the
    // drawers anchor to the top sits this much lower (see Panels.qml), and it
    // folds to nothing with the tabs under a fullscreen window.
    property real depth: active && !fullscreen ? Tokens.sizes.bar.tabHeight : 0

    // How far the dashboard has grown out of the centre tab, 0 to 1 (see
    // modules/dashboard/Wrapper.qml). The tab's own entries fade out over the
    // first 40% of it, before the island has grown much past them, and so
    // come back over the last 40% of the shrink.
    property real dashboardProgress
    // The x range the dashboard rests over, start and end, in this item's
    // coordinates.
    property point dashboardSpan

    // How far the right tab reaches left right now, grown out over a wider
    // popout or the sidebar included (see ContentWindow's TabBg). The
    // notification tab folds away while it would run into it.
    property real rightReachEdge: width

    // The tab the open popout drops out of, and how wide that popout may
    // grow: its side of the screen, short of the centre tab by room enough
    // that the two blobs never meet in a fillet. Long audio device names are
    // what reach that far (see modules/bar/popouts/AudioPopout.qml).
    property Item popoutTab
    readonly property real popoutRoom: {
        if (!active || !popoutTab)
            return Infinity;
        const gap = Config.border.smoothing * 2;
        const centre = centreTab.visible;
        if (popoutTab === leftTab)
            return (centre ? centreTab.x - gap : width) - Config.border.thickness;
        return width - Config.border.thickness - (centre ? centreTab.x + centreTab.width + gap : 0);
    }

    // Windows keep clear of the whole strip the tabs hang in, not only of the
    // tabs: one maximised under the gap between two tabs would have its title
    // bar showing through it.
    readonly property int exclusiveZone: active ? Config.border.thickness + Tokens.sizes.bar.tabHeight : Config.border.thickness

    // bar.entries in order, cut at the first two spacers: what comes before
    // the first is the left tab, what comes between them the centre tab, and
    // the rest the right tab. Disabled entries go, and so does the active
    // window, which has no horizontal form. [[{id, enabled}], x3]
    readonly property var groups: {
        const groups = [[], [], []];
        if (!active)
            return groups;
        let group = 0;
        for (const entry of Config.bar.entries.values) {
            if (entry.id === "spacer") {
                group = Math.min(group + 1, 2);
                continue;
            }
            if (entry.enabled && entry.id !== "activeWindow")
                groups[group].push(entry);
        }
        return groups;
    }

    readonly property alias leftTab: leftTab
    readonly property alias centreTab: centreTab
    readonly property alias rightTab: rightTab
    readonly property alias notifTab: notifTab

    // A side tab's stretch under the open dashboard belongs to the dashboard,
    // so the pointer there neither opens a popout nor closes the dashboard.
    function inTab(tab: Item, x: real, y: real): bool {
        return tab.visible && y < height && x >= tab.x && x < tab.x + tab.width && (tab === centreTab || !underDashboard(x, x));
    }

    function inSideTab(x: real, y: real): bool {
        return inTab(leftTab, x, y) || inTab(rightTab, x, y);
    }

    function inAnyTab(x: real, y: real): bool {
        return inSideTab(x, y) || inTab(centreTab, x, y);
    }

    // Over the notification tab while it is out and the dashboard does not
    // cover it.
    function inNotifTab(x: real, y: real): bool {
        return notifTab.reveal > 0 && y < height && x >= notifTab.x && x < notifTab.x + notifTab.width && !underDashboard(x, x);
    }

    // Whether the open dashboard covers any of x0 to x1. It rests centred
    // whatever its width, so a wide one reaches over the side tabs. The
    // margin defaults to the fillet its blob draws where it meets a tab's.
    function underDashboard(x0: real, x1: real, margin = Config.border.smoothing): bool {
        return dashboardProgress > 0 && x0 < dashboardSpan.y + margin && x1 > dashboardSpan.x - margin;
    }

    // The entry under (x, y), or null over a tab's padding, a gap between two
    // entries, or the separator in front of an entry.
    function entryAt(x: real, y: real): TabEntry {
        for (const tab of [leftTab, centreTab, rightTab]) {
            if (!inTab(tab, x, y))
                continue;
            const row = tab.row;
            const entry = row.childAt(row.mapFromItem(root, x, 0).x, row.height / 2) as TabEntry;
            if (!entry || entry.mapFromItem(root, x, 0).x < entry.itemX)
                return null;
            return entry;
        }
        return null;
    }

    function entryItems(): list<TabEntry> {
        const list = [];
        for (const tab of [leftTab, centreTab, rightTab])
            for (let i = 0; i < tab.repeater.count; i++) {
                const entry = tab.repeater.itemAt(i) as TabEntry;
                if (entry)
                    list.push(entry);
            }
        return list;
    }

    function closeTray(): void {
        if (!Config.bar.tray.compact)
            return;
        for (const entry of entryItems()) {
            const tray = entry.item as TabTray;
            if (tray)
                tray.expanded = false;
        }
    }

    // Open or move the popout for whatever is under the pointer. The popout
    // drops out of the tab centred under the entry, so its centre is an x here
    // (see modules/bar/popouts/ClipWrapper.qml).
    function checkPopout(x: real, y: real): void {
        const entry = entryAt(x, y);

        if (entry?.entryId !== "tray")
            closeTray();

        if (!entry) {
            popouts.hasCurrent = false;
            return;
        }

        popoutTab = entry.owner;

        const id = entry.entryId;

        if (id === "statusIcons" && Config.bar.popouts.statusIcons) {
            const items = (entry.item as TabStatusIcons).items;
            const icon = items.childAt(items.mapFromItem(root, x, 0).x, items.height / 2);
            if (icon) {
                popouts.currentName = icon.name;
                popouts.currentCenter = Qt.binding(() => icon.mapToItem(root, icon.implicitWidth / 2, 0).x);
                popouts.hasCurrent = true;
            }
        } else if (id === "tray" && Config.bar.popouts.tray) {
            const tray = entry.item as TabTray;
            const overChevron = tray.expandIcon.contains(tray.expandIcon.mapFromItem(root, x, y));
            if (!Config.bar.tray.compact || (tray.expanded && !overChevron)) {
                const trayItem = tray.layout.childAt(tray.layout.mapFromItem(root, x, 0).x, tray.layout.height / 2) as TrayItem;
                let index = -1;
                for (let i = 0; i < tray.items.count; i++)
                    if (tray.items.itemAt(i) === trayItem)
                        index = i;
                if (index >= 0) {
                    popouts.currentName = `traymenu${index}`;
                    popouts.currentCenter = Qt.binding(() => trayItem.mapToItem(root, trayItem.implicitWidth / 2, 0).x);
                    popouts.hasCurrent = true;
                } else {
                    popouts.hasCurrent = false;
                }
            } else {
                popouts.hasCurrent = false;
                tray.expanded = true;
            }
        } else if (id === "minimized" || id === "pomodoro") {
            // No Config.bar.popouts key for these, as in the vertical bar.
            const item = entry.item;
            popouts.currentName = id;
            popouts.currentCenter = item.mapToItem(root, item.implicitWidth / 2, 0).x;
            popouts.hasCurrent = true;
        } else {
            popouts.hasCurrent = false;
        }
    }

    // The vertical bar splits the wheel between its halves; the tabs split it
    // between the screen's. Volume on the right, where the audio icons sit, and
    // brightness on the left, except over the workspaces, which it walks.
    function handleWheel(x: real, y: real, angleDelta: point): void {
        const entry = entryAt(x, y);
        if (entry?.entryId === "workspaces" && Config.bar.scrollActions.workspaces) {
            const workspaces = entry.item as TabWorkspaces;
            const specialWs = workspaces.specialName;
            if (specialWs.length > 0)
                Hypr.dispatch(Hypr.usingLua ? `hl.dsp.workspace.toggle_special("${specialWs.slice(8)}")` : `togglespecialworkspace ${specialWs.slice(8)}`);
            else
                workspaces.cycle(angleDelta.y > 0 ? -1 : 1);
        } else if (x >= width / 2 && Config.bar.scrollActions.volume) {
            if (angleDelta.y > 0)
                Audio.incrementVolume();
            else if (angleDelta.y < 0)
                Audio.decrementVolume();
        } else if (Config.bar.scrollActions.brightness) {
            const monitor = Brightness.getMonitorForScreen(screen);
            if (angleDelta.y > 0)
                monitor.setBrightness(monitor.brightness + GlobalConfig.services.brightnessIncrement);
            else if (angleDelta.y < 0)
                monitor.setBrightness(monitor.brightness - GlobalConfig.services.brightnessIncrement);
        }
    }

    visible: active
    clip: true
    implicitHeight: (fullscreen ? 0 : Config.border.thickness) + depth

    Tab {
        id: leftTab

        entries: root.groups[0]
        leading: Config.border.thickness + Tokens.padding.small
        trailing: Tokens.padding.large
    }

    Tab {
        id: centreTab

        x: Math.round((root.width - width) / 2)
        entries: root.groups[1]
        leading: Tokens.padding.extraLarge
        trailing: Tokens.padding.extraLarge
        fade: CUtils.clamp(root.dashboardProgress / 0.4, 0, 1)
    }

    Tab {
        id: rightTab

        x: root.width - width
        entries: root.groups[2]
        leading: Tokens.padding.large
        trailing: Config.border.thickness + Tokens.padding.small
    }

    GapTab {
        id: notifTab

        // The popup it shows, which trails Notifs.head: when the head moves
        // on, the tab folds away on the old one and drops back in with the
        // next, so one never turns into another in place.
        property NotifData notif
        readonly property bool critical: notif?.urgency === NotificationUrgency.Critical

        from: centreTab.x + centreTab.width
        to: rightTab.visible ? rightTab.x : root.width - Config.border.thickness
        toReach: root.rightReachEdge
        maxWidth: Tokens.sizes.bar.notifTabWidth
        contentWidth: notification.naturalWidth
        shown: notif !== null && notif === Notifs.head

        onRevealChanged: {
            if (reveal === 0)
                notif = Notifs.head;
        }
        Component.onCompleted: notif = Notifs.head

        TabNotification {
            id: notification

            anchors.fill: parent
            notif: notifTab.notif
        }
    }

    // The whole notification tab: hovering holds its expiry, a click runs
    // its default action, and one with none to run, or a right click,
    // dismisses it. Dismissed, it stays in the history, like an expired
    // popup.
    MouseArea {
        x: notifTab.x
        width: notifTab.width
        height: root.height
        enabled: notifTab.shown && notifTab.visible
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor

        onEntered: notifTab.notif?.timer.stop()
        onExited: {
            if (notifTab.notif && !notifTab.critical)
                notifTab.notif.timer.restart();
        }
        onClicked: event => {
            const notif = notifTab.notif;
            if (!notif)
                return;
            if (event.button !== Qt.LeftButton || !notif.invokeDefault())
                notif.popup = false;
        }
    }

    Connections {
        function onHeadChanged(): void {
            if (notifTab.reveal === 0)
                notifTab.notif = Notifs.head;
        }

        target: Notifs
    }

    Behavior on depth {
        Anim {}
    }

    // One tab: its entries in a row, inset by the padding on each side. The
    // side pressed against a screen edge also clears the border there.
    component Tab: Item {
        id: tab

        required property var entries
        required property real leading
        required property real trailing
        // How far the entries have faded out, 0 to 1: the centre tab's, while
        // the dashboard it grows into is out. Faded out, they also stop taking
        // the pointer from the dashboard drawn under them.
        property real fade

        readonly property alias row: row
        readonly property alias repeater: repeater

        // The entry that gets the tab's one separator: the second one showing,
        // so the separator sets the first entry off from the rest -- the
        // workspaces from the minimised windows, the tray from the status
        // icons.
        readonly property int separatorAt: {
            let seen = 0;
            for (let i = 0; i < repeater.count; i++) {
                const entry = repeater.itemAt(i) as TabEntry;
                if (entry?.shown && ++seen === 2)
                    return i;
            }
            return -1;
        }

        visible: entries.length > 0
        implicitWidth: visible ? leading + row.implicitWidth + trailing : 0
        implicitHeight: root.height

        RowLayout {
            id: row

            x: tab.leading
            // Centred in the whole tab as it shows, the border above it
            // included, and carried up out of the clip as the tabs fold.
            y: (Config.border.thickness + Tokens.sizes.bar.tabHeight - height) / 2 - (Tokens.sizes.bar.tabHeight - root.depth)
            spacing: Tokens.spacing.medium
            opacity: 1 - tab.fade
            enabled: tab.fade < 1

            Repeater {
                id: repeater

                model: ScriptModel {
                    values: tab.entries
                }

                DelegateChooser {
                    role: "id"

                    DelegateChoice {
                        roleValue: "logo"
                        delegate: TabEntry {
                            owner: tab

                            OsIcon {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "workspaces"
                        delegate: TabEntry {
                            owner: tab

                            TabWorkspaces {
                                screen: root.screen
                            }
                        }
                    }
                    DelegateChoice {
                        roleValue: "minimized"
                        delegate: TabEntry {
                            owner: tab
                            // Hidden rather than empty when nothing is
                            // minimised: an invisible layout child costs no
                            // space and no spacing.
                            shown: MinimizedWindows.count > 0

                            TabMinimized {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "clock"
                        delegate: TabEntry {
                            owner: tab

                            TabClock {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "pomodoro"
                        delegate: TabEntry {
                            owner: tab

                            TabPomodoro {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "tray"
                        delegate: TabEntry {
                            id: trayEntry

                            owner: tab
                            shown: ((trayEntry.item as TabTray)?.items.count ?? 0) > 0

                            TabTray {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "statusIcons"
                        delegate: TabEntry {
                            owner: tab

                            TabStatusIcons {}
                        }
                    }
                    DelegateChoice {
                        roleValue: "power"
                        delegate: TabEntry {
                            owner: tab

                            Power {
                                screenState: root.screenState
                            }
                        }
                    }
                }
            }
        }
    }

    // A tab standing alone in the gap between from and to, centred there. It
    // keeps clear of both neighbours by more than the blobs' smoothing, or
    // the shapes would melt together, so it is no wider than the room that
    // leaves, and folds away while there is too little or a neighbour grows
    // out into it. The open dashboard is such a neighbour: left standing
    // beside the island, or half under it, the tab would melt into it as a
    // bump on its side. It drops out of the border as it comes and goes.
    component GapTab: Item {
        id: gapTab

        required property real from
        required property real to
        // The width its content takes with nothing cut short.
        required property real contentWidth
        property real fromReach: from
        property real toReach: to
        property real maxWidth: Infinity
        property bool shown
        default property Item item

        readonly property real leading: Tokens.padding.large
        readonly property real trailing: Tokens.padding.large
        readonly property real clearance: Config.border.smoothing * 3
        readonly property real room: to - from - clearance * 2
        readonly property bool fits: room >= (leading + trailing) * 3 && fromReach <= x - clearance && toReach >= x + width + clearance
        readonly property bool nearDashboard: root.underDashboard(x, x + width, clearance)
        // How far it has dropped out of the border, 0 to 1.
        property real reveal: shown && fits && !nearDashboard && root.active ? 1 : 0

        visible: reveal > 0
        x: Math.round(from + (to - from - width) / 2)
        implicitWidth: Math.max(0, Math.min(maxWidth, room, leading + contentWidth + trailing))
        implicitHeight: root.height

        Behavior on reveal {
            Anim {}
        }

        Behavior on implicitWidth {
            Anim {}
        }

        Item {
            x: gapTab.leading
            // As the tab row, centred in the tab as it shows, carried up out
            // of the clip as it folds into the border.
            y: (Config.border.thickness + Tokens.sizes.bar.tabHeight - height) / 2 - (Tokens.sizes.bar.tabHeight - root.depth * gapTab.reveal)
            width: Math.max(0, gapTab.width - gapTab.leading - gapTab.trailing)
            height: gapTab.item?.implicitHeight ?? 0
            opacity: gapTab.reveal

            children: gapTab.item
        }
    }

    // One entry in a tab, with the separator in front of it when it is the
    // tab's second (see Tab.separatorAt).
    component TabEntry: Item {
        id: entry

        required property var modelData
        required property int index
        required property Tab owner
        default property Item item
        property bool shown: true

        readonly property string entryId: modelData.id
        readonly property bool separated: index === owner.separatorAt
        readonly property real itemX: holder.x

        // Under the open dashboard, which covers a side tab when it is wide:
        // faded out like the centre tab's entries, over the first 40% of
        // the growth, and out of the pointer's way. It eases rather than
        // snaps when switching dashboard tabs widens the dashboard over it.
        readonly property bool covered: {
            if (owner === root.centreTab)
                return false;
            const x0 = owner.x + owner.row.x + x;
            return root.underDashboard(x0, x0 + width);
        }
        property real coverFade: covered ? 1 : 0

        Layout.alignment: Qt.AlignVCenter

        visible: shown
        opacity: 1 - coverFade * CUtils.clamp(root.dashboardProgress / 0.4, 0, 1)
        enabled: !covered
        implicitWidth: holder.x + holder.implicitWidth
        implicitHeight: Math.max(holder.implicitHeight, separator.implicitHeight)

        Behavior on coverFade {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        StyledRect {
            id: separator

            anchors.verticalCenter: parent.verticalCenter
            visible: entry.separated
            implicitWidth: 1
            implicitHeight: Tokens.sizes.bar.tabHeight * 2 / 3
            color: Colours.palette.m3outlineVariant
        }

        Item {
            id: holder

            x: entry.separated ? separator.implicitWidth + entry.owner.row.spacing : 0
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: entry.item?.implicitWidth ?? 0
            implicitHeight: entry.item?.implicitHeight ?? 0

            children: entry.item
        }
    }
}
