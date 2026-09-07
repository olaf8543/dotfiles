import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Today's throughput for one provider, with the lifetime totals underneath.
UsageCard {
    id: root

    required property var record

    // Providers without transcript access report no prompt or session counts.
    readonly property bool showsPromptStats: root.record?.hasPromptStats !== false

    icon: "today"
    title: qsTr("Today")
    accent: Colours.palette.m3tertiary

    StyledText {
        text: AgentUsage.formatTokenCount(root.record?.todayTotalTokens ?? 0)
        font: Tokens.font.body.builders.large.size(28).weight(Font.DemiBold).build()
        color: root.accent
    }

    StyledText {
        Layout.topMargin: -Tokens.spacing.extraSmall
        text: qsTr("tokens")
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurfaceVariant
    }

    StyledText {
        Layout.topMargin: Tokens.spacing.small
        visible: root.showsPromptStats
        text: qsTr("%1 prompts · %2 sessions").arg(root.record?.todayPrompts ?? 0).arg(root.record?.todaySessions ?? 0)
        font: Tokens.font.body.medium
    }

    StyledText {
        visible: root.showsPromptStats
        text: qsTr("%1 prompts over %2 active days").arg(root.record?.totalPrompts ?? 0).arg(root.record?.activeDays ?? 0)
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.WordWrap
    }
}
