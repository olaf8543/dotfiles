pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// The tasks panel, hanging from the top border like the dashboard.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    // How much of the panel area is clear of the panels that own a border for
    // their full height. The board centres in it (modules/drawers/Panels.qml)
    // and gets no wider than it, so it gives up cards rather than running
    // under the column beside it.
    required property real availableWidth

    readonly property bool shouldBeActive: screenState.tasks

    // A board is a board, not a strip: it takes most of the screen and the
    // cards scroll inside whatever it gets.
    readonly property real maxHeight: screen.height * Config.omarchy.tasks.maxHeight
    readonly property real maxWidth: availableWidth - Tokens.padding.extraExtraLarge * 2

    property real offsetScale: shouldBeActive ? 0 : 1

    onShouldBeActiveChanged: {
        if (shouldBeActive) {
            Tasks.ensureRunning();
            // The launcher rises from the same bottom edge and would be drawn
            // through this one.
            screenState.launcher = false;
        } else if (Tasks.request) {
            // The board blocks while it waits on an answer, so a panel that
            // closes mid-question backs out of it rather than wedging.
            Tasks.answer(null);
        }
    }

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 1050 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        // The launcher is reached by its own key from anywhere, so it is the
        // one that has to be able to take the bottom edge back.
        function onLauncherChanged(): void {
            if (root.screenState.launcher)
                root.screenState.tasks = false;
        }

        target: root.screenState
    }

    Connections {
        // A click outside the panel clears its focus grab and closes it, but
        // a window taking focus from the keyboard does not clear the grab, so
        // the board would sit over the window now being typed in.
        function onActiveToplevelChanged(): void {
            root.screenState.tasks = false;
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
