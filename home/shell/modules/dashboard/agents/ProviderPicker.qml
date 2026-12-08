pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// Which provider the rest of the tab shows, and that provider's identity.
// One chip per configured provider, so a newly set up provider appears on its
// own (see AgentUsage.isConfigured).
StyledRect {
    id: root

    required property var providers
    required property int selectedIndex
    required property var record

    readonly property font headerIconFont: Tokens.font.icon.builders.extraLarge.scale(1.2).build()

    readonly property string statusText: record?.usageStatusText ?? ""
    readonly property string authHelpText: record?.authHelpText ?? ""

    signal providerSelected(index: int)

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    implicitWidth: layout.implicitWidth + Tokens.padding.large * 2
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2

    ColumnLayout {
        id: layout

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            ProviderLogo {
                id: headerLogo

                providerId: root.record?.id ?? ""
                fontStyle: root.headerIconFont
            }

            MaterialIcon {
                visible: !headerLogo.hasMark
                text: AgentUsage.providerIcon(root.record?.id ?? "")
                color: Colours.palette.m3primary
                fontStyle: root.headerIconFont
            }

            ColumnLayout {
                spacing: 0

                StyledText {
                    text: root.record?.name ?? root.record?.id ?? ""
                    font: Tokens.font.title.large
                }

                StyledText {
                    text: AgentUsage.providerMeta(root.record)
                    font: Tokens.font.body.small
                    color: root.statusText ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                }
            }

            Item {
                Layout.fillWidth: true
            }

            // Keyed by id, so a usage file reloading rebuilds no chips.
            Repeater {
                model: ScriptModel {
                    values: root.providers.map(provider => provider.id)
                }

                delegate: IconTextButton {
                    id: chip

                    required property int index
                    required property string modelData
                    readonly property var provider: root.providers[index] ?? null

                    type: ButtonBase.Tonal
                    checked: chip.index === root.selectedIndex
                    // Selected reads as primary, the same as every other
                    // selected control (media play/pause, nexus toggles);
                    // Tonal's own secondary green is the odd one out.
                    activeColour: Colours.palette.m3primary
                    activeOnColour: Colours.palette.m3onPrimary
                    icon: AgentUsage.providerIcon(chip.modelData)
                    text: chip.provider?.name ?? chip.modelData
                    visible: root.providers.length > 1

                    // A provider with a brand mark shows it instead of `icon`.
                    iconItem: ProviderLogo {
                        providerId: chip.modelData
                        color: chip.onColour
                        fontStyle: chip.iconLabel.font
                    }

                    onClicked: root.providerSelected(chip.index)
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            visible: root.statusText.length > 0 && root.authHelpText.length > 0

            color: Colours.palette.m3errorContainer
            radius: Tokens.rounding.medium

            implicitHeight: helpText.implicitHeight + Tokens.padding.medium * 2

            StyledText {
                id: helpText

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                text: root.authHelpText
                font: Tokens.font.body.small
                color: Colours.palette.m3onErrorContainer
                wrapMode: Text.WordWrap
            }
        }
    }
}
