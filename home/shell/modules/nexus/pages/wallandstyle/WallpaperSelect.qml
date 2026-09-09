pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

// The omarchy backgrounds, the active theme's first and every other theme's
// behind a tile of its own.
//
// A background belonging to another theme is applied with that theme, so the
// palette on screen and the picture behind it come from the same place -- see
// OmarchyTheme.apply(). Nothing here goes through caelestia's own wallpaper
// command, which would write a palette of its own.
PageBase {
    id: root

    readonly property ThemeBackgrounds currentWalls: ThemeBackgrounds {
        theme: OmarchyTheme.themeName
    }

    readonly property list<var> otherThemes: OmarchyTheme.themes.filter(t => t.name !== OmarchyTheme.themeName)

    // Empty tiles keep the last row of a grid the same width as a full one.
    function padded(list: list<var>): list<var> {
        const padded = [...list];
        while (padded.length < Config.nexus.wallpapersPerRow)
            padded.push(null);
        return padded;
    }

    title: qsTr("Wallpapers")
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
                icon: "photo_library"
                text: qsTr("Browse")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: browseDialog.open()

                FileDialog {
                    id: browseDialog

                    title: qsTr("Select an image")
                    filterLabel: qsTr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: path => {
                        OmarchyTheme.setBackground(path);
                        root.nState.closeSubPage();
                    }
                }
            }

            IconTextButton {
                icon: "skip_next"
                text: qsTr("Next")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                onClicked: OmarchyTheme.nextBackground()
            }
        }

        StyledText {
            text: qsTr("%1 backgrounds").arg(OmarchyTheme.themeLabel)
            font: Tokens.font.title.small
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.currentWalls.backgrounds.length > 0

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                model: root.padded(root.currentWalls.backgrounds)

                WallItem {
                    required property var modelData

                    // Empty placeholders for sizing
                    opacity: modelData ? 1 : 0
                    enabled: modelData

                    source: String(modelData?.path ?? "")
                    text: modelData ? OmarchyTheme.backgroundLabelFor(modelData.path) : ""
                    onClicked: {
                        OmarchyTheme.setBackground(modelData.path);
                        root.nState.closeSubPage();
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true

            asynchronous: true
            active: root.currentWalls.backgrounds.length === 0
            visible: active

            sourceComponent: StyledRect {
                color: Colours.tPalette.m3surfaceContainer
                radius: Tokens.rounding.extraLarge
                implicitHeight: noWallsLayout.implicitHeight + Tokens.padding.extraExtraLarge * 2

                ColumnLayout {
                    id: noWallsLayout

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("This theme ships no backgrounds")
                        color: Colours.palette.m3outline
                        font: Tokens.font.title.small
                    }
                }
            }
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.large
            text: qsTr("Other themes")
            font: Tokens.font.title.small
        }

        StyledText {
            Layout.bottomMargin: Tokens.spacing.extraSmall
            text: qsTr("Picking one of their backgrounds switches to that theme")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }

        GridLayout {
            Layout.fillWidth: true

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                model: root.padded(root.otherThemes)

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
                        root.nState.selectedTheme = modelData.name;
                        root.nState.openSubPage(2); // Theme backgrounds page
                    }
                }
            }
        }
    }
}
