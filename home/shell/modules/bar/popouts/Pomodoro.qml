pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The full pomodoro timer, opened by hovering its bar entry. A view only:
// every control calls into PomodoroTimer, and the settings it edits are
// the ones in ~/.config/caelestia/pomodoro.json.
ColumnLayout {
    id: root

    // Same width as the minimised-windows popout, for the same reason: a size
    // token of its own would need a plugin rebuild (see tokens.hpp).
    readonly property int popoutWidth: 320
    readonly property color accent: PomodoroTimer.mode === "work" ? Colours.palette.m3primary : Colours.palette.m3tertiary

    width: popoutWidth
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

        IconButton {
            type: IconButton.Tonal
            icon: "restart_alt"
            isRound: true
            shapeMorph: true
            onClicked: PomodoroTimer.reset()
        }

        IconButton {
            fillWidth: true
            icon: PomodoroTimer.running ? "pause" : "play_arrow"
            isRound: true
            shapeMorph: true
            checked: PomodoroTimer.running
            onClicked: PomodoroTimer.toggle()
        }

        IconButton {
            type: IconButton.Tonal
            icon: "more_time"
            isRound: true
            shapeMorph: true
            onClicked: PomodoroTimer.addMinutes(1)
        }

        IconButton {
            type: IconButton.Tonal
            icon: "skip_next"
            isRound: true
            shapeMorph: true
            onClicked: PomodoroTimer.skip()
        }
    }

    StyledText {
        Layout.topMargin: Tokens.spacing.small
        text: qsTr("Durations")
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Stepper {
        label: qsTr("Focus (min)")
        value: PomodoroTimer.workMinutes
        to: 180
        onMoved: v => PomodoroTimer.setMinutes("work", v)
    }

    Stepper {
        label: qsTr("Short break (min)")
        value: PomodoroTimer.shortBreakMinutes
        to: 60
        onMoved: v => PomodoroTimer.setMinutes("shortBreak", v)
    }

    Stepper {
        label: qsTr("Long break (min)")
        value: PomodoroTimer.longBreakMinutes
        to: 120
        onMoved: v => PomodoroTimer.setMinutes("longBreak", v)
    }

    Stepper {
        label: qsTr("Long break every")
        value: PomodoroTimer.longBreakEvery
        to: 12
        onMoved: v => PomodoroTimer.setOption("longBreakEvery", v)
    }

    StyledText {
        Layout.topMargin: Tokens.spacing.small
        text: qsTr("Behaviour")
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Toggle {
        label: qsTr("Start breaks automatically")
        checked: PomodoroTimer.autoStartBreaks
        toggle.onToggled: PomodoroTimer.setOption("autoStartBreaks", checked)
    }

    Toggle {
        label: qsTr("Start focus automatically")
        checked: PomodoroTimer.autoStartWork
        toggle.onToggled: PomodoroTimer.setOption("autoStartWork", checked)
    }

    Toggle {
        label: qsTr("Notify when time is up")
        checked: PomodoroTimer.notify
        toggle.onToggled: PomodoroTimer.setOption("notify", checked)
    }

    Toggle {
        label: qsTr("Chime when time is up")
        checked: PomodoroTimer.sound
        toggle.onToggled: PomodoroTimer.setOption("sound", checked)
    }

    // Not editable by typing: a bar popout never takes the keyboard, so the
    // buttons (hold to repeat) are the only way in.
    component Stepper: RowLayout {
        id: stepper

        property alias label: text.text
        property alias value: spin.value
        property alias to: spin.to

        signal moved(value: int)

        Layout.fillWidth: true
        spacing: Tokens.spacing.medium

        StyledText {
            id: text

            Layout.fillWidth: true
            elide: Text.ElideRight
        }

        StyledSpinBox {
            id: spin

            from: 1
            stepSize: 1
            editable: false
            onValueModified: stepper.moved(spin.value)
        }
    }

    component Toggle: RowLayout {
        property alias label: text.text
        property alias checked: toggle.checked
        property alias toggle: toggle

        Layout.fillWidth: true
        Layout.rightMargin: Tokens.padding.extraSmall
        spacing: Tokens.spacing.medium

        StyledText {
            id: text

            Layout.fillWidth: true
            elide: Text.ElideRight
        }

        StyledSwitch {
            id: toggle
        }
    }
}
