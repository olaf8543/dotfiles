pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// One task: its mark, its name, and its due date against the right edge.
// A subtask is indented under its parent; Google allows no deeper nesting.
//
// The fields arrive one at a time rather than as a row object because the list
// behind this is a ListModel: it is what lets the view tell an inserted task
// from a removed one, and a ListModel carries roles, not objects.
StyledRect {
    id: root

    required property string title
    required property string notes
    required property string dueLabel
    required property bool done
    required property int depth
    required property bool selected

    // A row on its way out of the list. Its model entry is already gone -- the
    // delegate outlives it for the length of the departure -- so nothing here
    // may read the model again, and it must stop reading as the cursor's row.
    property bool leaving

    // Whether that departure was the task being completed, which is the one
    // exit worth showing: the mark ticks over before the row goes.
    property bool completing

    // What the mark shows. A task ticked while completed tasks are hidden is
    // gone from the next view, so the tick it never got to draw is drawn on
    // the way out instead.
    readonly property bool marked: done || completing

    // Whether this row was on screen before the mark changed. A list that
    // opens on tasks already ticked is not a list of tasks just ticked, and
    // only the second deserves the pop.
    property bool settled

    readonly property bool overdue: dueLabel.endsWith("overdue")
    readonly property bool dueToday: dueLabel === "today"

    readonly property color dueColour: {
        if (overdue)
            return Colours.palette.m3error;
        if (dueToday)
            return Colours.palette.m3primary;
        return Colours.palette.m3onSurfaceVariant;
    }

    signal clicked

    color: selected && !leaving ? Colours.palette.m3secondaryContainer : "transparent"
    radius: Tokens.rounding.small

    Component.onCompleted: settled = true
    onMarkedChanged: if (settled && marked)
        pop.restart()

    StateLayer {
        radius: root.radius
        onClicked: root.clicked()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.small + root.depth * Tokens.padding.large
        anchors.rightMargin: Tokens.padding.small
        spacing: Tokens.spacing.small

        MaterialIcon {
            id: mark

            text: root.marked ? "check_circle" : "radio_button_unchecked"
            fill: root.marked ? 1 : 0
            fontStyle: Tokens.font.icon.small

            // A tick drawn on the way out is a confirmation, so it keeps the
            // colour an unfinished task has; one that is simply already done
            // stays out of the way.
            color: root.marked && !root.completing ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3primary

            Behavior on fill {
                Anim {
                    type: Anim.FastEffects
                }
            }

            SequentialAnimation {
                id: pop

                Anim {
                    target: mark
                    property: "scale"
                    to: 1.3
                    type: Anim.FastEffects
                }

                Anim {
                    target: mark
                    property: "scale"
                    to: 1
                    type: Anim.DefaultEffects
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: root.title || qsTr("(untitled)")
            font: Tokens.font.body.medium
            color: root.done ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        MaterialIcon {
            visible: root.notes.length > 0
            text: "notes"
            fontStyle: Tokens.font.icon.small
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            visible: root.dueLabel.length > 0
            text: root.dueLabel
            font: Tokens.font.label.small
            color: root.dueColour
        }
    }
}
