pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// The omarchy theme picker.
//
// Omarchy owns colour: `omarchy-theme-set` retints every themed app, and its
// theme-set hook rewrites the scheme this shell watches, so the bar and the
// nexus follow within the same second. There is deliberately no light/dark
// switch and no palette editor here -- the theme decides both, and a second
// answer to the same question would only disagree with the first.
PageBase {
    id: root

    readonly property ThemeBackgrounds currentWalls: ThemeBackgrounds {
        theme: OmarchyTheme.themeName
    }

    readonly property list<var> otherThemes: OmarchyTheme.themes.filter(t => t.name !== OmarchyTheme.themeName)

    title: qsTr("Colours")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledClippingRect {
            id: previewWrapper

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: {
                const screen = root.nState.screen;
                return implicitHeight / screen.height * screen.width;
            }
            implicitHeight: {
                const screen = root.nState.screen;
                const cWidth = root.cappedWidth;
                return Math.min(Math.round(cWidth * 0.4), cWidth / screen.width * screen.height);
            }

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.large

            Image {
                anchors.fill: parent
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                source: root.currentWalls.preview
                sourceSize: Qt.size(previewWrapper.width, previewWrapper.height)
                retainWhileLoading: true
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall / 2

            InfoRow {
                first: true
                icon: "palette"
                label: qsTr("Theme")
                subtext: OmarchyTheme.currentTheme?.userInstalled ? qsTr("Installed by you") : qsTr("Ships with omarchy")
                value: OmarchyTheme.themeLabel
            }

            InfoRow {
                icon: Colours.light ? "light_mode" : "dark_mode"
                label: qsTr("Mode")
                subtext: qsTr("Follows the theme, not a switch of its own")
                value: Colours.light ? qsTr("Light") : qsTr("Dark")
            }

            InfoRow {
                last: true
                icon: "image"
                label: qsTr("Background")
                subtext: qsTr("%1 to choose from").arg(root.currentWalls.backgrounds.length)
                value: OmarchyTheme.backgroundLabel
            }
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "refresh"
                text: qsTr("Reapply theme")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: OmarchyTheme.reapply()
            }
        }

        StyledText {
            text: qsTr("All themes")
            font: Tokens.font.title.small
        }

        GridLayout {
            Layout.fillWidth: true

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                model: {
                    const themes = [...root.otherThemes];
                    while (themes.length < Config.nexus.wallpapersPerRow)
                        themes.push(null);
                    return themes;
                }

                WallItem {
                    id: themeItem

                    required property var modelData

                    readonly property ThemeBackgrounds walls: ThemeBackgrounds {
                        theme: themeItem.modelData?.name ?? ""
                    }

                    // Empty placeholders for sizing
                    opacity: modelData ? 1 : 0
                    enabled: modelData

                    source: walls.preview
                    text: modelData?.label ?? ""
                    onClicked: {
                        OmarchyTheme.setTheme(modelData.name);
                        root.nState.closeSubPage();
                    }
                }
            }
        }
    }
}
