pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// What omarchy and pacman have waiting, and the one button that installs it.
//
// The update runs in omarchy's floating terminal rather than here: it asks for
// sudo, prints as it goes, and can stop to ask a question. A settings page is
// the wrong place to hide that behind a spinner.
PageBase {
    id: root

    readonly property bool available: OmarchyUpdates.available

    function timestamp(date: var): string {
        return date ? Qt.formatDateTime(date, "d MMM, hh:mm") : qsTr("Never");
    }

    title: qsTr("Updates")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Component.onCompleted: OmarchyUpdates.check(false)

        StyledRect {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.medium

            implicitHeight: statusLayout.implicitHeight + Tokens.padding.extraExtraLarge * 2
            color: root.available ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.extraLarge

            ColumnLayout {
                id: statusLayout

                anchors.centerIn: parent
                width: parent.width - Tokens.padding.extraLarge * 2
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.available ? "system_update" : "check_circle"
                    color: root.available ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3outline
                    fontStyle: Tokens.font.icon.extraLarge
                    animate: true
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.available ? qsTr("Updates available") : qsTr("Everything is up to date")
                    color: root.available ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3outline
                    font: Tokens.font.title.large
                    animate: true
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    text: {
                        if (OmarchyUpdates.checking)
                            return qsTr("Checking...");
                        const packages = OmarchyUpdates.packages.length;
                        if (!root.available)
                            return qsTr("Checked %1").arg(root.timestamp(OmarchyUpdates.lastCheck ? new Date(OmarchyUpdates.lastCheck) : null));
                        if (packages === 0)
                            return qsTr("Omarchy itself has an update waiting");
                        return qsTr("%n package(s) to upgrade", "", packages);
                    }
                    color: root.available ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3outline
                    font: Tokens.font.body.large
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    animate: true
                }

                ButtonRow {
                    Layout.topMargin: Tokens.spacing.medium
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Tokens.spacing.small

                    IconTextButton {
                        icon: "refresh"
                        text: qsTr("Check now")
                        font: Tokens.font.body.large
                        isRound: true
                        shapeMorph: true
                        type: IconTextButton.Tonal
                        horizontalPadding: Tokens.padding.extraLarge
                        verticalPadding: Tokens.padding.medium
                        disabled: OmarchyUpdates.checking
                        onClicked: OmarchyUpdates.check(true)
                    }

                    IconTextButton {
                        visible: root.available
                        icon: "download"
                        text: qsTr("Update now")
                        font: Tokens.font.body.large
                        isRound: true
                        shapeMorph: true
                        horizontalPadding: Tokens.padding.extraLarge
                        verticalPadding: Tokens.padding.medium
                        onClicked: OmarchyUpdates.update()
                    }
                }
            }
        }

        // Omarchy
        SectionHeader {
            first: true
            visible: OmarchyUpdates.notes.length > 0
            text: qsTr("Omarchy")
        }

        Repeater {
            model: OmarchyUpdates.notes

            InfoRow {
                required property string modelData
                required property int index

                first: index === 0
                last: index === OmarchyUpdates.notes.length - 1
                icon: "rocket_launch"
                label: modelData
            }
        }

        // Packages
        SectionHeader {
            visible: OmarchyUpdates.packages.length > 0
            text: qsTr("Packages")
        }

        Repeater {
            model: OmarchyUpdates.packages

            InfoRow {
                required property var modelData
                required property int index

                first: index === 0
                last: index === OmarchyUpdates.packages.length - 1
                icon: "package_2"
                label: modelData.name
                subtext: modelData.from
                value: modelData.to
            }
        }

        // Checking
        SectionHeader {
            text: qsTr("Checking")
        }

        ToggleRow {
            first: true
            text: qsTr("Check automatically")
            subtext: qsTr("Look for updates in the background")
            checked: GlobalConfig.omarchy.updates.autoCheck
            onToggled: GlobalConfig.omarchy.updates.autoCheck = checked
        }

        StepperRow {
            label: qsTr("Check every")
            subtext: qsTr("Hours between automatic checks")
            value: GlobalConfig.omarchy.updates.checkInterval / 3600000
            from: 1
            to: 48
            stepSize: 1
            onMoved: v => GlobalConfig.omarchy.updates.checkInterval = Math.round(v * 3600000)
        }

        InfoRow {
            icon: "history"
            label: qsTr("Last checked")
            value: root.timestamp(OmarchyUpdates.lastCheck ? new Date(OmarchyUpdates.lastCheck) : null)
        }

        InfoRow {
            last: true
            icon: "deployed_code_history"
            label: qsTr("Last system upgrade")
            subtext: qsTr("As pacman's own log records it")
            value: root.timestamp(OmarchyUpdates.lastUpgrade)
        }
    }
}
