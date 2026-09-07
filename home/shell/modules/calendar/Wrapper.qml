pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// The calendar panel, rising from the bottom border like the tasks board.
//
// The dashboard owns the top edge and opens on hover, so a calendar hung there
// would fight it for the same strip; the bottom edge already holds the
// launcher and the board, which take turns by closing each other.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    // How much of the panel area is clear of the panels that own a border for
    // their full height. The panel centres in it (modules/drawers/Panels.qml)
    // and gets no wider than it, so a screen too narrow for both shrinks the
    // calendar rather than running it under the column beside it.
    required property real availableWidth

    readonly property bool shouldBeActive: screenState.calendar

    readonly property real maxHeight: screen.height * 0.55
    readonly property real maxWidth: availableWidth - Tokens.padding.extraExtraLarge * 2

    property real offsetScale: shouldBeActive ? 0 : 1

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 700 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    onShouldBeActiveChanged: {
        if (!shouldBeActive)
            return;
        // Everything else that rises from this edge would be drawn through.
        screenState.launcher = false;
        screenState.tasks = false;
    }

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        // The launcher and the board are each reached by their own key from
        // anywhere, so they are the ones that take the edge back.
        function onLauncherChanged(): void {
            if (root.screenState.launcher)
                root.screenState.calendar = false;
        }

        function onTasksChanged(): void {
            if (root.screenState.tasks)
                root.screenState.calendar = false;
        }

        target: root.screenState
    }

    Connections {
        // A click outside the panel clears its focus grab and closes it, but a
        // window taking focus from the keyboard does not clear the grab, so
        // the panel would sit over the window now being typed in.
        function onActiveToplevelChanged(): void {
            root.screenState.calendar = false;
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
            maxHeight: root.maxHeight
            maxWidth: root.maxWidth
        }
    }
}
