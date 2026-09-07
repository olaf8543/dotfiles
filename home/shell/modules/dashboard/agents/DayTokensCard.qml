pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Last seven days of token throughput, bars scaled to the week's peak.
UsageCard {
    id: root

    required property var record

    readonly property real dayLabelWidth: 44
    readonly property real dayCountWidth: 52

    // recentDays is [{date: "2026-09-03", messageCount: 457923713}, ...];
    // messageCount is a TOKEN total (legacy field name from omarchy's sync
    // snapshot format), not a message count.
    readonly property var recentDays: record?.recentDays ?? []
    readonly property real peakDayTokens: recentDays.reduce((peak, day) => Math.max(peak, day.messageCount ?? 0), 0)

    icon: "bar_chart"
    title: qsTr("Tokens by day")
    accent: Colours.palette.m3secondary

    StyledText {
        Layout.fillWidth: true
        visible: root.peakDayTokens <= 0
        text: qsTr("No token activity in the last seven days")
        font: Tokens.font.body.medium
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: root.peakDayTokens > 0 ? root.recentDays : []

        delegate: RowLayout {
            id: dayRow

            required property var modelData

            readonly property real tokens: modelData.messageCount ?? 0

            // The week's busiest day, picked out so the bars have a reference
            // point. Ties highlight every day that reached the peak.
            readonly property bool peak: tokens > 0 && tokens >= root.peakDayTokens
            readonly property color barColour: peak ? Colours.palette.m3tertiary : root.accent

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.preferredWidth: root.dayLabelWidth
                text: AgentUsage.dayLabel(dayRow.modelData.date)
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: Tokens.padding.small

                StyledRect {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: parent.width * (root.peakDayTokens > 0 ? dayRow.tokens / root.peakDayTokens : 0)
                    implicitHeight: parent.height
                    radius: Tokens.rounding.full
                    color: dayRow.barColour
                }
            }

            StyledText {
                Layout.preferredWidth: root.dayCountWidth
                horizontalAlignment: Text.AlignRight
                text: AgentUsage.formatTokenCount(dayRow.tokens)
                font: Tokens.font.body.small
                color: dayRow.peak ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
            }
        }
    }
}
