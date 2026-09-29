pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// The pomodoro drawer, rising from the bottom border like the calendar and
// the tasks board. SUPER+P opens it; the bar entry's hover popout is the
// quick look and has no settings.
Item {
    id: root

    required property ScreenState screenState

    readonly property bool shouldBeActive: screenState.pomodoro

    property real offsetScale: shouldBeActive ? 0 : 1

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 400 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    onShouldBeActiveChanged: {
        if (!shouldBeActive)
            return;
        // Everything else that rises from this edge would be drawn through.
        screenState.launcher = false;
        screenState.tasks = false;
        screenState.calendar = false;
    }

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        // Each of these is reached by its own key from anywhere, so any of
        // them takes the edge back.
        function onLauncherChanged(): void {
            if (root.screenState.launcher)
                root.screenState.pomodoro = false;
        }

        function onTasksChanged(): void {
            if (root.screenState.tasks)
                root.screenState.pomodoro = false;
        }

        function onCalendarChanged(): void {
            if (root.screenState.calendar)
                root.screenState.pomodoro = false;
        }

        target: root.screenState
    }

    Connections {
        // A click outside the panel clears its focus grab and closes it, but a
        // window taking focus from the keyboard does not clear the grab, so
        // the panel would sit over the window now being typed in.
        function onActiveToplevelChanged(): void {
            root.screenState.pomodoro = false;
        }

        target: Hypr
        enabled: root.shouldBeActive
    }

    Loader {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top

        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            screenState: root.screenState
        }
    }
}
