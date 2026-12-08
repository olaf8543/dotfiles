import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The right tab's pomodoro: the session's icon, and the time left as mm:ss
// once one is underway. Clicking starts or pauses; hovering opens the full
// timer (the "pomodoro" popout).
Item {
    id: root

    readonly property color colour: {
        if (!PomodoroTimer.running)
            return Colours.palette.m3onSurfaceVariant;
        // A focus session counts down in the theme's yellow, its ANSI colour
        // three: Material has no yellow role, and the tab wants it to stand
        // out from the muted status icons beside it.
        return PomodoroTimer.mode === "work" ? Colours.palette.term3 : Colours.palette.m3tertiary;
    }

    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    StateLayer {
        // Cursed workaround to make the hit area larger than the parent
        anchors.fill: undefined
        anchors.centerIn: parent
        implicitWidth: root.implicitWidth + Tokens.padding.small
        implicitHeight: root.implicitHeight + Tokens.padding.extraSmall
        radius: Tokens.rounding.full
        onClicked: PomodoroTimer.toggle()
    }

    RowLayout {
        id: content

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            Layout.alignment: Qt.AlignVCenter

            text: PomodoroTimer.modeIcon
            color: root.colour
            fill: PomodoroTimer.running ? 1 : 0
        }

        // Sized for "00:00" rather than for the text it shows, so the tab
        // does not change width, and move every blob beside it, once a second.
        Item {
            Layout.alignment: Qt.AlignVCenter

            visible: PomodoroTimer.active
            implicitWidth: widest.width
            implicitHeight: remaining.implicitHeight

            StyledText {
                id: remaining

                anchors.centerIn: parent
                text: PomodoroTimer.format(PomodoroTimer.remainingMs)
                color: root.colour
            }

            TextMetrics {
                id: widest

                font: remaining.font
                text: "00:00"
            }
        }
    }
}
