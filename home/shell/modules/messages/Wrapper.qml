pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// The messages panel, a full-height column against the right border.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    readonly property bool shouldBeActive: screenState.messages

    // Wide enough for a name and a time beside it in the list, and for a
    // sentence to sit in a bubble without wrapping every few words; narrow
    // enough that the screen it covers stays usable.
    readonly property int panelWidth: Math.min(Config.omarchy.messages.panelWidth, screen.width - Tokens.padding.extraExtraLarge * 2)

    property real offsetScale: shouldBeActive ? 0 : 1

    onShouldBeActiveChanged: {
        if (shouldBeActive) {
            Messages.ensureRunning();
            // The two drawers that take this same border and cannot dodge
            // it. The centred panels can, and do (see rightReserved in
            // modules/drawers/Panels.qml), so they are left alone.
            screenState.sidebar = false;
            screenState.session = false;
        } else {
            // A panel that closes goes back to the thread list, so the next
            // open starts where the panel itself does. What was half typed
            // into the thread is not lost by that: it is kept as the thread's
            // draft and comes back with the thread.
            Messages.closeConversation();
        }
    }

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5) * offsetScale
    implicitWidth: panelWidth
    opacity: 1 - offsetScale

    // The daemon is held open for the shell's lifetime rather than from the
    // first time the panel is opened, so a text that arrives while the panel
    // is shut is still announced. Cheap to ask for on every screen: the
    // service starts one process for the shell.
    Component.onCompleted: Messages.ensureRunning()

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        // The sidebar takes this same border and is reached by a hover from
        // anywhere, so it is the one that has to be able to take it back.
        function onSidebarChanged(): void {
            if (root.screenState.sidebar)
                root.screenState.messages = false;
        }

        target: root.screenState
    }

    Connections {
        // A click outside the panel clears its focus grab and closes it, but
        // a window taking focus from the keyboard does not clear the grab, so
        // the panel would sit over the window now being typed in.
        function onActiveToplevelChanged(): void {
            root.screenState.messages = false;
        }

        target: Hypr
        enabled: root.shouldBeActive
    }

    Loader {
        id: content

        anchors.fill: parent

        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            screenState: root.screenState
        }
    }
}
