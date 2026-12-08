pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// Rate limit windows for one provider, or the prepaid balance for providers
// that meter money instead (see AgentUsage for the record shape).
UsageCard {
    id: root

    required property var record

    // Bumped by the timer so the "resets in" countdowns re-evaluate.
    property int clockTick

    readonly property var limits: record?.limits ?? []
    readonly property var balance: record?.balance ?? null
    readonly property bool hasMeters: limits.length > 0 || balance !== null

    icon: "speed"
    title: qsTr("Limits")
    accent: Colours.palette.m3primary

    Timer {
        interval: 30000
        running: root.enabled && root.limits.length > 0
        repeat: true
        onTriggered: root.clockTick++
    }

    StyledText {
        Layout.fillWidth: true
        visible: !root.hasMeters
        text: root.record?.usageStatusText || qsTr("No limit data for this provider")
        font: Tokens.font.body.medium
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        id: balanceMeter

        readonly property real remainingRatio: root.balance && root.balance.funded > 0 ? root.balance.remaining / root.balance.funded : 0
        readonly property color meterColour: remainingRatio <= 0.1 ? Colours.palette.m3error : root.accent

        Layout.fillWidth: true
        visible: root.balance !== null
        spacing: Tokens.spacing.extraSmall

        StyledText {
            readonly property var balance: root.balance
            readonly property string prefix: balance ? AgentUsage.currencyPrefix(balance.currency ?? "") : ""

            text: balance ? qsTr("%1%2 left of %3%4%5").arg(prefix).arg((+balance.remaining).toFixed(2)).arg(prefix).arg((+balance.funded).toFixed(2)).arg(balance.estimated ? qsTr(" · estimated") : "") : ""
            font: Tokens.font.body.medium
        }

        StyledProgressBar {
            Layout.fillWidth: true
            value: balanceMeter.remainingRatio
            fgColour: balanceMeter.meterColour
        }
    }

    Repeater {
        model: root.limits

        delegate: ColumnLayout {
            id: limitRow

            required property var modelData

            readonly property real percent: modelData.percent ?? 0
            readonly property bool alarming: percent >= 0.9
            readonly property color meterColour: alarming ? Colours.palette.m3error : root.accent

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            spacing: Tokens.spacing.extraSmall

            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: AgentUsage.limitLabel(limitRow.modelData)
                    font: Tokens.font.body.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    text: `${Math.round(limitRow.percent * 100)}%`
                    font: Tokens.font.body.medium
                    color: limitRow.meterColour
                }
            }

            StyledProgressBar {
                Layout.fillWidth: true
                value: limitRow.percent
                fgColour: limitRow.meterColour
            }

            StyledText {
                text: {
                    void root.clockTick;
                    return AgentUsage.formatResetsIn(limitRow.modelData.resetsAt ?? "");
                }
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
                visible: text.length > 0
            }
        }
    }
}
