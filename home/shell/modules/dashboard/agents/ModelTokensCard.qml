pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Heaviest models for one provider, by total tokens across every kind.
UsageCard {
    id: root

    required property var record

    readonly property int shownModels: 5
    readonly property var topModels: AgentUsage.modelsByTokens(record).slice(0, shownModels)

    icon: "layers"
    title: qsTr("Tokens by model")

    StyledText {
        Layout.fillWidth: true
        visible: root.topModels.length === 0
        text: qsTr("No model usage recorded yet")
        font: Tokens.font.body.medium
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: root.topModels

        delegate: RowLayout {
            id: modelRow

            required property int index
            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: modelRow.modelData.name
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            StyledText {
                text: AgentUsage.formatTokenCount(modelRow.modelData.tokens)
                font: Tokens.font.body.medium
                color: modelRow.index === 0 ? root.accent : Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
