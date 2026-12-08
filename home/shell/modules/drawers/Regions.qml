pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.modules.bar as Bar

Region {
    id: root

    required property Bar.BarWrapper bar
    required property Bar.TabBar tabs
    required property Panels panels
    required property var win

    readonly property real borderThickness: win.contentItem.Config.border.thickness
    readonly property real clampedThickness: win.contentItem.Config.border.clampedThickness

    x: bar.clampedWidth + win.dragMaskPadding
    y: clampedThickness + win.dragMaskPadding
    width: win.width - bar.clampedWidth - clampedThickness - win.dragMaskPadding * 2
    height: win.height - clampedThickness * 2 - win.dragMaskPadding * 2
    intersection: Intersection.Xor

    R {
        panel: root.panels.dashboard
        y: 0
        // Grown out of the centre tab, it is the island as it stands, from the
        // border it hangs from down. Closed, that is the tab, which takes
        // input anyway.
        height: root.panels.dashboard.island ? root.borderThickness + panel.height : panel.height * (1 - root.panels.dashboard.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.launcher
        y: root.win.height - height
        height: panel.height * (1 - root.panels.launcher.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.menu
        y: root.win.height - height
        height: panel.height * (1 - root.panels.menu.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.tasks
        y: root.win.height - height
        height: panel.height * (1 - root.panels.tasks.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.calendar
        y: root.win.height - height
        height: panel.height * (1 - root.panels.calendar.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.pomodoro
        y: root.win.height - height
        height: panel.height * (1 - root.panels.pomodoro.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.messages
        x: root.win.width - width
        width: panel.width * (1 - root.panels.messages.offsetScale) + root.borderThickness
    }

    R {
        id: sessionRegion

        panel: root.panels.sessionWrapper
        x: root.win.width - width
        width: panel.width * (1 - root.panels.session.offsetScale) + root.borderThickness + sidebarRegion.width
    }

    R {
        id: sidebarRegion

        panel: root.panels.sidebar
        x: root.win.width - width
        width: panel.width * (1 - root.panels.sidebar.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.osdWrapper
        x: root.win.width - width
        width: panel.width * (1 - root.panels.osd.offsetScale) + root.borderThickness + sessionRegion.width
    }

    R {
        panel: root.panels.notifications
        y: 0
        // Empty, the column claims nothing: under the tabs layout its width of
        // the top strip would otherwise swallow the gap left of the right tab.
        height: panel.height > 0 ? panel.height + root.borderThickness + root.tabs.depth : 0
    }

    R {
        panel: root.panels.utilities
        y: root.win.height - height
        height: panel.height * (1 - root.panels.utilities.offsetScale) + root.borderThickness
    }

    R {
        panel: root.panels.popoutsWrapper
        width: panel.width * (1 - root.panels.popoutsWrapper.offsetScale)
    }

    // The tabs take input like the border they hang from; the gaps between
    // them stay the desktop's.
    TabRegion {
        tab: root.tabs.leftTab
    }

    TabRegion {
        tab: root.tabs.centreTab
    }

    TabRegion {
        tab: root.tabs.rightTab
    }

    TabRegion {
        tab: root.tabs.notifTab
    }

    component R: Region {
        required property Item panel

        x: panel.x + root.bar.implicitWidth
        y: panel.y + root.borderThickness + root.tabs.depth
        width: panel.width
        height: panel.height
        intersection: Intersection.Subtract
    }

    component TabRegion: Region {
        required property Item tab

        x: tab.x
        y: 0
        width: tab.visible ? tab.width : 0
        height: tab.height
        intersection: Intersection.Subtract
    }
}
