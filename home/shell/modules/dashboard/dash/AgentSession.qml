pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// How much of one agent subscription's session window is spent, for the dash
// tab's wide card. Which subscription is a one line change: `providerId`, set
// from Dash.qml.
//
// Providers that report no session window (Fireworks meters nothing per
// session today) fall back to the day's prompt count.
Item {
    id: root

    // Any id under AgentUsage.agentIds, e.g. "claude" or "codex".
    property string providerId: "claude"

    readonly property var record: AgentUsage.records[providerId] ?? null
    readonly property var limit: AgentUsage.sessionLimit(record)

    // A limit's percent is utilization: the share of the window already spent.
    // The headline quotes it directly, so this card and the Agents tab never
    // disagree about a number.
    readonly property real used: limit ? Math.min(1, Math.max(0, limit.percent ?? 0)) : 0
    readonly property color meterColour: used >= 0.9 ? Colours.palette.m3error : Colours.palette.m3primary

    // Bumped by the timer so the "resets in" countdown re-evaluates.
    property int clockTick

    // What the card needs to show everything; Dash.qml hands this to the grid
    // so a taller theme grows the row instead of pushing the meter out the
    // bottom of the card.
    readonly property real contentHeight: layout.implicitHeight + anchors.margins * 2

    anchors.fill: parent
    anchors.margins: Tokens.padding.large

    Timer {
        interval: 30000
        running: root.visible && !!root.limit
        repeat: true
        onTriggered: root.clockTick++
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            MaterialShape {
                implicitSize: Tokens.sizes.dashboard.logoSize + Tokens.padding.extraSmall * 2
                shape: MaterialShape.Gem
                color: Colours.palette.m3tertiaryContainer

                Behavior on color {
                    CAnim {}
                }

                ProviderLogo {
                    id: mark

                    anchors.centerIn: parent
                    providerId: root.providerId
                    color: Colours.palette.m3tertiary
                    fontStyle: Tokens.font.icon.medium
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    visible: !mark.hasMark
                    text: AgentUsage.providerIcon(root.providerId)
                    color: Colours.palette.m3tertiary
                    fontStyle: Tokens.font.icon.medium
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: root.record?.name ?? root.providerId
                    font: Tokens.font.title.small
                    color: Colours.palette.m3tertiary
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: AgentUsage.providerMeta(root.record)
                    font: Tokens.font.body.small
                    color: root.record?.usageStatusText ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }
            }
        }

        // The headline row carries its own labels, so the meter below it stays a
        // bare bar: the card's slot is only as tall as the weather card beside
        // it, and a fourth stacked row spills out the bottom.
        RowLayout {
            Layout.fillWidth: true
            visible: !!root.limit
            spacing: Tokens.spacing.small

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: `${Math.round(root.used * 100)}%`
                font: Tokens.font.headline.small
                color: root.meterColour
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: qsTr("used")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: {
                    void root.clockTick;
                    return AgentUsage.formatResetsIn(root.limit?.resetsAt ?? "");
                }
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }
        }

        StyledProgressBar {
            Layout.fillWidth: true
            visible: !!root.limit
            // The dash tab is the first thing the drawer shows, so the meter is
            // built up front rather than left to the incubator.
            asynchronous: false
            value: root.used
            fgColour: root.meterColour
        }

        StyledText {
            Layout.fillWidth: true
            visible: !root.limit
            text: root.record ? qsTr("%1 prompts today").arg(root.record.todayPrompts ?? 0) : qsTr("No usage recorded yet")
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }
}
