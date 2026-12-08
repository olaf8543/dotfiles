import QtQuick
import QtQuick.Controls
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.bar as Bar
import qs.modules.bar.popouts as BarPopouts

CustomMouseArea {
    id: root

    required property ShellScreen screen
    required property BarPopouts.Wrapper popouts
    required property ScreenState screenState
    required property Panels panels
    required property Bar.BarWrapper bar
    required property Bar.TabBar tabs
    required property real borderThickness
    required property bool fullscreen

    property point dragStart
    property bool dashboardShortcutActive
    property bool osdShortcutActive
    property bool utilitiesShortcutActive
    property bool calendarShortcutActive
    property bool pomodoroShortcutActive

    function withinPanelHeight(panel: Item, x: real, y: real): bool {
        const panelY = root.borderThickness + tabs.depth + panel.y;
        return y >= panelY - Config.border.rounding && y <= panelY + panel.height + Config.border.rounding;
    }

    function withinPanelWidth(panel: Item, x: real, y: real): bool {
        const panelX = bar.implicitWidth + panel.x;
        return x >= panelX - Config.border.rounding && x <= panelX + panel.width + Config.border.rounding;
    }

    function inLeftPanel(panel: Item, x: real, y: real): bool {
        return x < bar.implicitWidth + panel.x + panel.width && withinPanelHeight(panel, x, y);
    }

    function inRightPanel(panel: Item, x: real, y: real): bool {
        return x > Math.min(width - Config.border.minThickness, bar.implicitWidth + panel.x) && withinPanelHeight(panel, x, y);
    }

    function inTopPanel(panel: Item, x: real, y: real): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        return y < Math.max(Config.border.minThickness, Config.border.thickness + panelHeight) && withinPanelWidth(panel, x, y);
    }

    // The dashboard's hover area. Sliding out of the top border, that is the
    // border along its width and the dashboard as it stands. Grown out of the
    // centre tab (the tabs layout), only the tab itself opens it, so the
    // pointer pushed up against the border beside the clock does not. Once
    // out, the island as it stands keeps it open, border above it included.
    function inDashboard(x: real, y: real): bool {
        const dashboard = panels.dashboard;
        if (!dashboard.island)
            return inTopPanel(dashboard, x, y);
        if (!dashboard.shown)
            return tabs.inTab(tabs.centreTab, x, y);
        return y <= root.borderThickness + tabs.depth + dashboard.y + dashboard.height + Config.border.rounding && withinPanelWidth(dashboard, x, y);
    }

    // Hover region that opens the notification sidebar, `sidebar.minHoverThreshold`
    // px in from the right edge: the top border strip, or in the tabs layout the
    // bottom one, since the right tab sits over the top-right corner with the
    // battery and power right under it. It stays clear of the centred
    // dashboard's top-edge region and the launcher's bottom one.
    function inSidebarTrigger(x: real, y: real): bool {
        const edge = Math.max(Config.border.minThickness, root.borderThickness);
        return x > width - Config.sidebar.minHoverThreshold && (tabs.active ? y > height - edge : y < edge);
    }

    function inBottomPanel(panel: Item, x: real, y: real, isCorner = false): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        return y > height - Math.max(Config.border.minThickness, Config.border.thickness + panelHeight) - (isCorner ? Config.border.rounding : 0) && withinPanelWidth(panel, x, y);
    }

    // Whether the pointer is inside the messages panel, which owns the right
    // edge while it is up. The hover triggers for the notification sidebar,
    // the OSD and the quick toggles all sit under it, and would otherwise open
    // over the panel the pointer is aiming at.
    function overMessagesPanel(x: real): bool {
        return screenState.messages && x > bar.implicitWidth + panels.messages.x;
    }

    // Whether the pointer is over the popout as it hangs from a tab: it spans
    // from the tab down, so the tab's own strip counts as part of it.
    function inTabPopout(x: real, y: real): bool {
        const popout = panels.popoutsWrapper;
        return y < root.borderThickness + tabs.depth + popout.y + popout.height + Config.border.rounding && withinPanelWidth(popout, x, y);
    }

    // Open or close the bar's popouts for wherever the pointer now is. They
    // follow it everywhere, including into a panel that owns the rest of the
    // screen.
    function trackPopouts(x: real, y: real): void {
        if (tabs.active ? tabs.inAnyTab(x, y) : x < bar.implicitWidth) {
            if (tabs.active)
                tabs.checkPopout(x, y);
            else
                bar.checkPopout(y);
            return;
        }
        const inPopout = tabs.active ? inTabPopout(x, y) : inLeftPanel(panels.popoutsWrapper, x, y);
        if ((!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) && !inPopout) {
            popouts.hasCurrent = false;
            bar.closeTray();
            tabs.closeTray();
        }
    }

    function onWheel(event: WheelEvent): void {
        if (fullscreen)
            return;
        if (tabs.active) {
            if (tabs.inAnyTab(event.x, event.y))
                tabs.handleWheel(event.x, event.y, event.angleDelta);
        } else if (event.x < bar.implicitWidth) {
            bar.handleWheel(event.y, event.angleDelta);
        }
    }

    anchors.fill: parent
    acceptedButtons: fullscreen ? Qt.NoButton : Qt.AllButtons
    hoverEnabled: true

    onPressed: event => dragStart = Qt.point(event.x, event.y)
    onContainsMouseChanged: {
        if (!containsMouse) {
            // Only hide if not activated by shortcut
            if (!osdShortcutActive && !screenState.osdEqualiser) {
                screenState.osd = false;
                root.panels.osd.hovered = false;
            }

            if (!dashboardShortcutActive)
                screenState.dashboard = false;

            if (!calendarShortcutActive)
                screenState.calendar = false;

            if (!pomodoroShortcutActive)
                screenState.pomodoro = false;

            if (!utilitiesShortcutActive)
                screenState.utilities = false;

            if (!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) {
                popouts.hasCurrent = false;
                bar.closeTray();
                tabs.closeTray();
            }

            if (Config.bar.showOnHover)
                bar.isHovered = false;

            if (Config.sidebar.showOnHover)
                screenState.sidebar = false;
        }
    }

    onPositionChanged: event => {
        if (popouts.isDetached)
            return;

        const x = event.x;
        const y = event.y;
        const dragX = x - dragStart.x;
        const dragY = y - dragStart.y;

        if (fullscreen) {
            root.panels.osd.hovered = inRightPanel(panels.osdWrapper, x, y);
            return;
        }

        // Show bar in non-exclusive mode on hover
        if (!screenState.bar && Config.bar.showOnHover && x < bar.clampedWidth)
            bar.isHovered = true;

        // Show/hide bar on drag
        if (pressed && dragStart.x < bar.clampedWidth) {
            if (dragX > Config.bar.dragThreshold)
                screenState.bar = true;
            else if (dragX < -Config.bar.dragThreshold)
                screenState.bar = false;
        }

        if (overMessagesPanel(x)) {
            // The OSD and the quick toggles open from the strips the panel now
            // covers, so one already up gets out of its way rather than being
            // left drawn across it. A shortcut put either there deliberately.
            if (!osdShortcutActive && !screenState.osdEqualiser) {
                screenState.osd = false;
                root.panels.osd.hovered = false;
            }
            if (!utilitiesShortcutActive)
                screenState.utilities = false;
            trackPopouts(x, y);
            return;
        }

        if (panels.sidebar.offsetScale === 1) {
            // Show osd on hover
            const showOsd = inRightPanel(panels.osdWrapper, x, y);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive && !screenState.osdEqualiser) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (showOsd) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            const showSidebar = pressed && dragStart.x > Math.min(width - Config.border.minThickness, bar.implicitWidth + panels.sidebar.x);

            // Show sidebar on hover (top edge, right side)
            if (Config.sidebar.showOnHover && inSidebarTrigger(x, y))
                screenState.sidebar = true;

            // Show/hide session on drag
            if (pressed && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    screenState.session = true;
                else if (dragX > Config.session.dragThreshold)
                    screenState.session = false;

                // Show sidebar on drag if in session area and session is nearly fully visible
                if (showSidebar && panels.session.offsetScale <= 0 && dragX < -Config.sidebar.dragThreshold)
                    screenState.sidebar = true;
            } else if (showSidebar && dragX < -Config.sidebar.dragThreshold) {
                // Show sidebar on drag if not in session area
                screenState.sidebar = true;
            }
        } else {
            const outOfSidebar = x < width - panels.sidebar.width * (1 - panels.sidebar.offsetScale);
            // Show osd on hover
            const showOsd = outOfSidebar && inRightPanel(panels.osdWrapper, x, y);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive && !screenState.osdEqualiser) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (showOsd) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            // Show/hide session on drag
            if (pressed && outOfSidebar && inRightPanel(panels.sessionWrapper, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    screenState.session = true;
                else if (dragX > Config.session.dragThreshold)
                    screenState.session = false;
            }

            // Show/hide sidebar on hover
            if (Config.sidebar.showOnHover && !pressed) {
                if (inSidebarTrigger(x, y)) {
                    screenState.sidebar = true;
                } else {
                    // The utilities panel slides up with the sidebar and is
                    // welded to its bottom edge (utilities/Wrapper.qml), so it
                    // is sidebar area: moving into the quick toggles must not
                    // close the notification history.
                    const inSidebarArea = inRightPanel(panels.sidebar, x, y) || inRightPanel(panels.sessionWrapper, x, y) || inBottomPanel(panels.utilities, x, y, true);
                    if (!inSidebarArea)
                        screenState.sidebar = false;
                }
            }

            // Hide sidebar on drag
            if (pressed && inRightPanel(panels.sidebar, dragStart.x, 0) && dragX > Config.sidebar.dragThreshold)
                screenState.sidebar = false;
        }

        // Show launcher on hover, or show/hide on drag if hover is disabled
        if (Config.launcher.showOnHover) {
            // The tasks board, the calendar and the pomodoro rise from this
            // same strip in this same slot, so while one is up the strip
            // belongs to it. The messages column is dodged rather than waited
            // out.
            if (!screenState.launcher && !screenState.tasks && !screenState.calendar && !screenState.pomodoro && inBottomPanel(panels.launcher, x, y))
                screenState.launcher = true;
        } else if (pressed && inBottomPanel(panels.launcher, dragStart.x, dragStart.y) && withinPanelWidth(panels.launcher, x, y)) {
            if (dragY < -Config.launcher.dragThreshold)
                screenState.launcher = true;
            else if (dragY > Config.launcher.dragThreshold)
                screenState.launcher = false;
        }

        // The calendar never opens on hover -- the bottom strip belongs to the
        // launcher -- but it closes like the dashboard does once the pointer
        // has been on it. Until then it was summoned by its key with the
        // pointer somewhere else, and moving that pointer must not dismiss
        // what the user just asked for.
        if (screenState.calendar) {
            const overCalendar = inBottomPanel(panels.calendar, x, y);
            if (calendarShortcutActive) {
                if (overCalendar)
                    calendarShortcutActive = false;
            } else if (!overCalendar) {
                screenState.calendar = false;
            }
        }

        // The pomodoro drawer follows the calendar's rules exactly.
        if (screenState.pomodoro) {
            const overPomodoro = inBottomPanel(panels.pomodoro, x, y);
            if (pomodoroShortcutActive) {
                if (overPomodoro)
                    pomodoroShortcutActive = false;
            } else if (!overPomodoro) {
                screenState.pomodoro = false;
            }
        }

        // Show dashboard on hover. A side tab reaching into the border along
        // the dashboard's width keeps its own hover, and so does the
        // notification tab.
        const showDashboard = Config.dashboard.showOnHover && inDashboard(x, y) && !tabs.inSideTab(x, y) && !tabs.inNotifTab(x, y);

        // Always update visibility based on hover if not in shortcut mode
        if (!dashboardShortcutActive) {
            screenState.dashboard = showDashboard;
        } else if (showDashboard) {
            // If hovering over dashboard area while in shortcut mode, transition to hover control
            dashboardShortcutActive = false;
        }

        // Show/hide dashboard on drag (for touchscreen devices)
        if (pressed && inDashboard(dragStart.x, dragStart.y) && withinPanelWidth(panels.dashboard, x, y)) {
            if (dragY > Config.dashboard.dragThreshold)
                screenState.dashboard = true;
            else if (dragY < -Config.dashboard.dragThreshold)
                screenState.dashboard = false;
        }

        // Show utilities on hover
        const showUtilities = inBottomPanel(panels.utilities, x, y, true);

        // Always update visibility based on hover if not in shortcut mode
        if (!utilitiesShortcutActive) {
            screenState.utilities = showUtilities;
        } else if (showUtilities) {
            // If hovering over utilities area while in shortcut mode, transition to hover control
            utilitiesShortcutActive = false;
        }

        // Show popouts on hover
        trackPopouts(x, y);
    }

    // Monitor individual visibility changes
    Connections {
        function onLauncherChanged() {
            // If launcher is hidden, clear shortcut flags for dashboard and OSD
            if (!root.screenState.launcher) {
                root.dashboardShortcutActive = false;
                root.osdShortcutActive = false;
                root.utilitiesShortcutActive = false;

                // Also hide dashboard and OSD if they're not being hovered
                const inDashboardArea = root.inDashboard(root.mouseX, root.mouseY);
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY);

                if (!inDashboardArea) {
                    root.screenState.dashboard = false;
                }
                // The equaliser is exempt: it is opened from the keyboard and
                // the pointer is usually nowhere near the OSD strip, so this
                // would shut it the moment the launcher closes.
                if (!inOsdArea && !root.screenState.osdEqualiser) {
                    root.screenState.osd = false;
                    root.panels.osd.hovered = false;
                }
            }
        }

        function onDashboardChanged() {
            if (root.screenState.dashboard) {
                // Dashboard became visible, immediately check if this should be shortcut mode
                const inDashboardArea = root.inDashboard(root.mouseX, root.mouseY);
                if (!inDashboardArea) {
                    root.dashboardShortcutActive = true;
                } else {
                    // It opened under the pointer, so it is a hover dashboard
                    // whatever asked for it: it must not take the keyboard.
                    root.screenState.dashboardKeyboard = false;
                }
            } else {
                // Dashboard hidden, clear shortcut flag
                root.dashboardShortcutActive = false;
                root.screenState.dashboardKeyboard = false;
            }
        }

        function onCalendarChanged() {
            if (root.screenState.calendar) {
                // Summoned with the pointer elsewhere, so the pointer does not
                // own it yet and must not close it on the way past.
                root.calendarShortcutActive = !root.inBottomPanel(root.panels.calendar, root.mouseX, root.mouseY);
            } else {
                root.calendarShortcutActive = false;
            }
        }

        function onPomodoroChanged() {
            if (root.screenState.pomodoro)
                root.pomodoroShortcutActive = !root.inBottomPanel(root.panels.pomodoro, root.mouseX, root.mouseY);
            else
                root.pomodoroShortcutActive = false;
        }

        function onOsdChanged() {
            if (root.screenState.osd) {
                // OSD became visible, immediately check if this should be shortcut mode
                const inOsdArea = root.inRightPanel(root.panels.osdWrapper, root.mouseX, root.mouseY);
                if (!inOsdArea) {
                    root.osdShortcutActive = true;
                }
            } else {
                // OSD hidden, clear shortcut flag
                root.osdShortcutActive = false;
            }
        }

        function onUtilitiesChanged() {
            if (root.screenState.utilities) {
                // Utilities became visible, immediately check if this should be shortcut mode
                const inUtilitiesArea = root.inBottomPanel(root.panels.utilities, root.mouseX, root.mouseY);
                if (!inUtilitiesArea) {
                    root.utilitiesShortcutActive = true;
                }
            } else {
                // Utilities hidden, clear shortcut flag
                root.utilitiesShortcutActive = false;
            }
        }

        target: root.screenState
    }
}
