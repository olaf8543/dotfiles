pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The pomodoro clock: the session's name, the wavy ring with the time left
// and the cycle dots, and the four controls under it. Both the bar's hover
// popout and the SUPER+P drawer show this, and it only ever calls into
// PomodoroTimer, so the two can never disagree.
ColumnLayout {
    id: root

    // The control the drawer's keyboard cursor is on, drawn with a ring. -1
    // draws none, which is all the popout ever asks for: it cannot take keys.
    property int selectedControl: -1

    readonly property color accent: PomodoroTimer.mode === "work" ? Colours.palette.m3primary : Colours.palette.m3tertiary

    readonly property int controlCount: 4

    // By position in the row, left to right, so a cursor index and a click
    // reach the same action.
    function activate(index: int): void {
        if (index === 0)
            PomodoroTimer.reset();
        else if (index === 1)
            PomodoroTimer.toggle();
        else if (index === 2)
            PomodoroTimer.addMinutes(1);
        else if (index === 3)
            PomodoroTimer.skip();
    }

    spacing: Tokens.spacing.medium

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: PomodoroTimer.modeLabel
            font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
        }

        StyledText {
            text: qsTr("%n today", "", PomodoroTimer.doneOn(Time.format("yyyy-MM-dd")))
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
        }
    }

    CircularProgress {
        Layout.alignment: Qt.AlignHCenter
        implicitSize: face.implicitHeight + thickness + Tokens.padding.largeIncreased * 4

        fgColour: root.accent
        value: PomodoroTimer.progress
        wavy: true
        wavePaused: !PomodoroTimer.running

        Behavior on clampedVal {
            Anim {}
        }

        ColumnLayout {
            id: face

            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: PomodoroTimer.modeIcon
                color: root.accent
                fill: PomodoroTimer.running ? 1 : 0
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: PomodoroTimer.format(PomodoroTimer.remainingMs)
                font: Tokens.font.title.builders.large.width(90).build()
                color: root.accent
            }

            // Progress through the cycle: one dot per focus session before the
            // long break, filled as they are finished.
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: PomodoroTimer.longBreakEvery

                    StyledRect {
                        required property int index

                        implicitWidth: Tokens.padding.small
                        implicitHeight: Tokens.padding.small
                        radius: Tokens.rounding.full
                        color: index < PomodoroTimer.cycleDone ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
                    }
                }
            }
        }
    }

    ButtonRow {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        Control {
            index: 0
            type: IconButton.Tonal
            icon: "restart_alt"
        }

        Control {
            index: 1
            fillWidth: true
            icon: PomodoroTimer.running ? "pause" : "play_arrow"
            checked: PomodoroTimer.running
        }

        Control {
            index: 2
            type: IconButton.Tonal
            icon: "more_time"
        }

        Control {
            index: 3
            type: IconButton.Tonal
            icon: "skip_next"
        }
    }

    component Control: IconButton {
        required property int index

        isRound: true
        shapeMorph: true
        border.width: index === root.selectedControl ? 2 : 0
        border.color: Colours.palette.m3onSurface
        onClicked: root.activate(index)

        Behavior on border.width {
            Anim {}
        }
    }
}
