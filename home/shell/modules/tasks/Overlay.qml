pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

// Whatever the board is currently asking, drawn over it.
//
// The board blocks while a question is open -- the same way the TUI blocks
// while its form is on screen -- so exactly one of these is ever up, and the
// keyboard belongs to it until it is answered.
Item {
    id: root

    readonly property var request: Tasks.request
    readonly property bool active: request !== null

    // What the open question needs, so the panel can grow to hold it rather
    // than letting a form hang off the top of the board.
    readonly property real sheetWidth: sheet.item?.implicitWidth ?? 0
    readonly property real sheetHeight: sheet.item?.implicitHeight ?? 0

    signal closed

    visible: opacity > 0
    opacity: active ? 1 : 0

    onActiveChanged: if (!active)
        closed()

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    // Clicking past a question must not reach the board behind it.
    MouseArea {
        anchors.fill: parent
    }

    // A sheet is lifted off the board by its own shadow rather than by a
    // scrim over everything behind it: the panel is a window the size of the
    // board, so a scrim would dim that rectangle of the desktop and stop dead
    // at its edges.
    Elevation {
        anchors.fill: sheet

        radius: Tokens.rounding.extraLarge
        level: 5
    }

    Loader {
        id: sheet

        anchors.centerIn: parent

        active: root.active
        sourceComponent: {
            const type = root.request?.type ?? "";
            if (type === "form")
                return formSheet;
            if (type === "prompt")
                return promptSheet;
            if (type === "confirm")
                return confirmSheet;
            if (type === "help")
                return helpSheet;
            return noteSheet;
        }

        onLoaded: item.forceActiveFocus()
    }

    Component {
        id: promptSheet

        PromptSheet {
            request: root.request
        }
    }

    Component {
        id: confirmSheet

        ConfirmSheet {
            request: root.request
        }
    }

    Component {
        id: formSheet

        TaskForm {
            request: root.request
        }
    }

    Component {
        id: helpSheet

        HelpSheet {}
    }

    Component {
        id: noteSheet

        NoteSheet {}
    }
}
