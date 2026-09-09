pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// One omarchy theme's backgrounds, reached from a theme tile on the wallpapers
// page. Choosing one switches to the theme it belongs to and sets it.
PageBase {
    id: root

    readonly property string theme: root.nState.selectedTheme

    readonly property ThemeBackgrounds walls: ThemeBackgrounds {
        theme: root.theme
    }

    title: OmarchyTheme.labelFor(root.theme)
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.medium
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "palette"
                text: qsTr("Use this theme")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                onClicked: {
                    OmarchyTheme.setTheme(root.theme);
                    root.nState.closeSubPage();
                    root.nState.closeSubPage();
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                model: {
                    const walls = [...root.walls.backgrounds];
                    while (walls.length < Config.nexus.wallpapersPerRow)
                        walls.push(null);
                    return walls;
                }

                WallItem {
                    required property var modelData

                    // Empty placeholders for sizing
                    opacity: modelData ? 1 : 0
                    enabled: modelData

                    source: String(modelData?.path ?? "")
                    text: modelData ? OmarchyTheme.backgroundLabelFor(modelData.path) : ""
                    onClicked: {
                        OmarchyTheme.apply(root.theme, modelData.path);
                        root.nState.closeSubPage();
                        root.nState.closeSubPage();
                    }
                }
            }
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.medium
            Layout.fillWidth: true
            visible: root.walls.backgrounds.length === 0
            text: qsTr("This theme ships no backgrounds")
            color: Colours.palette.m3outline
            font: Tokens.font.body.large
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
