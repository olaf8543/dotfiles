import QtQuick.Layouts
import Caelestia.Config
import qs.services
import qs.modules.nexus.common

// The Google Tasks board (SUPER+R).
//
// The board's behaviour belongs to gtasks -- which lists exist, what a key
// does, whether completed tasks show -- and is not settable from here. What
// this page owns is how much of the screen the panel takes.
PageBase {
    id: root

    title: qsTr("Tasks")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Board
        SectionHeader {
            first: true
            text: qsTr("Board")
        }

        StepperRow {
            first: true
            label: qsTr("Card width")
            subtext: qsTr("Width of one list card (pixels)")
            value: GlobalConfig.omarchy.tasks.cardWidth
            from: 240
            to: 520
            stepSize: 20
            onMoved: v => GlobalConfig.omarchy.tasks.cardWidth = v
        }

        StepperRow {
            label: qsTr("Cards at once")
            subtext: qsTr("Lists on screen before the row starts scrolling")
            value: GlobalConfig.omarchy.tasks.maxCards
            from: 1
            to: 6
            stepSize: 1
            onMoved: v => GlobalConfig.omarchy.tasks.maxCards = v
        }

        StepperRow {
            last: true
            label: qsTr("Height")
            subtext: qsTr("Share of the screen the board takes (%)")
            value: Math.round(GlobalConfig.omarchy.tasks.maxHeight * 100)
            from: 30
            to: 90
            stepSize: 5
            onMoved: v => GlobalConfig.omarchy.tasks.maxHeight = v / 100
        }

        // Status
        SectionHeader {
            text: qsTr("Status")
        }

        InfoRow {
            first: true
            icon: Tasks.ready ? "cloud_done" : "cloud_off"
            label: qsTr("Board")
            subtext: Tasks.failure || qsTr("Held open by gtasks for the shell's lifetime")
            value: Tasks.ready ? qsTr("Ready") : Tasks.running ? qsTr("Starting") : qsTr("Stopped")
        }

        InfoRow {
            icon: "list"
            label: qsTr("Task lists")
            value: `${Tasks.cards.length}`
        }

        InfoRow {
            last: true
            icon: "terminal"
            label: qsTr("Binary")
            subtext: qsTr("Override with GTASKS_BIN")
            value: Tasks.binary
        }
    }
}
