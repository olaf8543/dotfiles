import QtQuick.Layouts
import Caelestia.Config
import qs.services
import qs.modules.nexus.common

// The Google Messages panel.
//
// Pairing and the long poll belong to gmessagesd; this page owns the panel's
// width and how much of a thread the daemon is asked for. A changed count
// applies to the next fetch, which is the next time a thread is opened.
PageBase {
    id: root

    title: qsTr("Messages")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Panel
        SectionHeader {
            first: true
            text: qsTr("Panel")
        }

        StepperRow {
            first: true
            last: true
            label: qsTr("Width")
            subtext: qsTr("How wide the panel opens (pixels)")
            value: GlobalConfig.omarchy.messages.panelWidth
            from: 400
            to: 900
            stepSize: 20
            onMoved: v => GlobalConfig.omarchy.messages.panelWidth = v
        }

        // Fetching
        SectionHeader {
            text: qsTr("Fetching")
        }

        StepperRow {
            first: true
            label: qsTr("Conversations")
            subtext: qsTr("How many threads the list holds")
            value: GlobalConfig.omarchy.messages.conversationCount
            from: 10
            to: 200
            stepSize: 10
            onMoved: v => GlobalConfig.omarchy.messages.conversationCount = v
        }

        StepperRow {
            last: true
            label: qsTr("Messages per thread")
            subtext: qsTr("How far back a thread is read")
            value: GlobalConfig.omarchy.messages.messageCount
            from: 20
            to: 400
            stepSize: 20
            onMoved: v => GlobalConfig.omarchy.messages.messageCount = v
        }

        // Status
        SectionHeader {
            text: qsTr("Status")
        }

        InfoRow {
            first: true
            icon: Messages.ready ? "cloud_done" : "cloud_off"
            label: qsTr("Daemon")
            subtext: Messages.failure || qsTr("Held open by gmessagesd for the shell's lifetime")
            value: Messages.ready ? qsTr("Ready") : qsTr("Stopped")
        }

        InfoRow {
            last: true
            icon: "terminal"
            label: qsTr("Binary")
            subtext: qsTr("Override with GMESSAGESD_BIN")
            value: Messages.binary
        }
    }
}
