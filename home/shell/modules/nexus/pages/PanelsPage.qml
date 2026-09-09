import QtQuick.Layouts
import Caelestia.Config
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Panels")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: qsTr("Caelestia panels")
        }

        NavRow {
            first: true
            icon: "dashboard"
            text: qsTr("Dashboard")
            subtext: Config.dashboard.enabled ? qsTr("Enabled") : qsTr("Disabled")
            onClicked: root.nState.openSubPage(1)
        }

        NavRow {
            icon: "dock_to_bottom"
            text: qsTr("Taskbar")
            subtext: Config.bar.persistent ? qsTr("Always visible") : Config.bar.showOnHover ? qsTr("Reveal on hover") : qsTr("Reveal on drag")
            onClicked: root.nState.openSubPage(2)
        }

        NavRow {
            icon: "apps"
            text: qsTr("Launcher")
            subtext: Config.launcher.enabled ? qsTr("Enabled") : qsTr("Disabled")
            onClicked: root.nState.openSubPage(3)
        }

        NavRow {
            icon: "dock_to_right"
            text: qsTr("Sidebar")
            subtext: Config.sidebar.enabled ? qsTr("Enabled") : qsTr("Disabled")
            onClicked: root.nState.openSubPage(4)
        }

        NavRow {
            last: true
            icon: "construction"
            text: qsTr("Utilities")
            subtext: Config.utilities.enabled ? qsTr("Enabled") : qsTr("Disabled")
            onClicked: root.nState.openSubPage(5)
        }

        // Panels added on top of caelestia, each driven by a service of its own
        SectionHeader {
            text: qsTr("Added panels")
        }

        NavRow {
            first: true
            icon: "checklist"
            text: qsTr("Tasks")
            subtext: qsTr("Google Tasks board")
            onClicked: root.nState.openSubPage(11)
        }

        NavRow {
            icon: "sms"
            text: qsTr("Messages")
            subtext: qsTr("Google Messages")
            onClicked: root.nState.openSubPage(12)
        }

        NavRow {
            last: true
            icon: "calendar_month"
            text: qsTr("Calendar")
            subtext: qsTr("Month view and agenda")
            onClicked: root.nState.openSubPage(13)
        }
    }
}
