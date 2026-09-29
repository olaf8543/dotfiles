import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The pomodoro's bar entry: the session's icon, and the minutes left once one
// is underway. Clicking starts or pauses; hovering opens the full timer (the
// "pomodoro" popout).
Item {
    id: root

    readonly property color colour: {
        if (!PomodoroTimer.running)
            return PomodoroTimer.active ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface;
        return PomodoroTimer.mode === "work" ? Colours.palette.m3primary : Colours.palette.m3tertiary;
    }

    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    StateLayer {
        // Cursed workaround to make the hit area larger than the parent
        anchors.fill: undefined
        anchors.centerIn: parent
        implicitWidth: root.implicitWidth + Tokens.padding.small
        implicitHeight: root.implicitHeight + Tokens.padding.small
        radius: Tokens.rounding.full
        onClicked: PomodoroTimer.toggle()
    }

    ColumnLayout {
        id: content

        anchors.centerIn: parent
        spacing: 0

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter

            text: PomodoroTimer.modeIcon
            color: root.colour
            fill: PomodoroTimer.running ? 1 : 0
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter

            visible: PomodoroTimer.active
            animate: true
            // Whole minutes, rounded up: "25" for a fresh session, "1" for
            // its last minute. The popout has the seconds.
            text: Math.ceil(PomodoroTimer.remainingMs / 60000)
            color: root.colour
            font: Tokens.font.body.small
        }
    }
}
