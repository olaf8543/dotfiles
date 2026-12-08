import "agents"
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// AI agent subscription usage: one card per section, all showing the provider
// picked in the top card. Data comes from the AgentUsage service, which holds
// it for the shell's lifetime so this tab paints immediately on open.
Item {
    id: root

    // Matches the weather tab so the drawer barely resizes between the two.
    readonly property real cardsWidth: 840

    property int selectedIndex: 0

    // Falls back to the first provider whenever the selection goes away, e.g.
    // a provider losing its credentials.
    readonly property int shownIndex: selectedIndex < AgentUsage.providers.length ? selectedIndex : 0

    // The provider every card below shows.
    readonly property var provider: AgentUsage.providers[shownIndex] ?? null

    implicitWidth: placeholder.active ? Tokens.sizes.dashboard.perfPlaceholderWidth : cardsWidth
    implicitHeight: placeholder.active ? placeholder.implicitHeight + Tokens.padding.extraLarge * 2 : content.implicitHeight

    // Limits go stale fastest, and the probe is cheap and rate limited.
    onEnabledChanged: {
        if (enabled)
            AgentUsage.refresh("limits");
    }

    Loader {
        id: placeholder

        anchors.centerIn: parent
        active: AgentUsage.providers.length === 0
        asynchronous: true

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "smart_toy"
                fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.topMargin: -Tokens.spacing.small
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("No AI coding subscriptions found")
                font: Tokens.font.title.large
                color: Colours.palette.m3onSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Usage appears once an agent CLI has been used")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium
        visible: !placeholder.active

        ProviderPicker {
            Layout.fillWidth: true

            providers: AgentUsage.providers
            selectedIndex: root.shownIndex
            record: root.provider

            onProviderSelected: index => root.selectedIndex = index
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            LimitsCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                record: root.provider
            }

            TodayCard {
                Layout.fillHeight: true
                record: root.provider
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            DayTokensCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                record: root.provider
            }

            ModelTokensCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                record: root.provider
            }
        }
    }
}
