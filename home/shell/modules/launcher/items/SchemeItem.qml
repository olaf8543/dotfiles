import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.components.images
import qs.services
import qs.modules.launcher.services

// One card in the launcher's theme carousel: the wallpaper the theme would
// apply, with the theme's name under it.
Item {
    id: root

    required property Schemes.Theme modelData
    required property ScreenState screenState

    // The picture size, handed down by SchemeList so the card, the carousel
    // slot and the panel are all sized from one number.
    required property int pictureWidth
    required property int pictureHeight

    // Which of the theme's wallpapers to draw. Only the centred card follows
    // it; the rest keep to the wallpaper picking the theme would apply.
    required property int wallpaperIndex

    // qmllint disable missing-property
    readonly property string picture: {
        const walls = root.modelData.wallpapers;
        if (walls.length === 0)
            return root.modelData.preview;

        const index = root.PathView.isCurrentItem ? Math.min(root.wallpaperIndex, walls.length - 1) : 0;
        return walls[index];
    }

    readonly property bool showsWallpaperCount: root.PathView.isCurrentItem && root.modelData.wallpapers.length > 1
    // qmllint enable missing-property

    scale: 0.5
    opacity: 0
    z: PathView.z ?? 0 // qmllint disable missing-property

    Component.onCompleted: {
        scale = Qt.binding(() => PathView.isCurrentItem ? 1 : PathView.onPath ? 0.8 : 0);
        opacity = Qt.binding(() => PathView.onPath ? 1 : 0);
    }

    implicitWidth: image.width + Tokens.padding.medium * 2
    implicitHeight: image.height + Tokens.padding.large + Tokens.padding.medium

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: {
            Schemes.apply(root.modelData, root.picture);
            root.screenState.launcher = false;
        }
    }

    Elevation {
        anchors.fill: image
        radius: image.radius
        opacity: root.PathView.isCurrentItem ? 1 : 0
        level: 4

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    StyledClippingRect {
        id: image

        anchors.horizontalCenter: parent.horizontalCenter
        y: Tokens.padding.large
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.large

        implicitWidth: root.pictureWidth
        implicitHeight: root.pictureHeight

        MaterialIcon {
            anchors.centerIn: parent
            text: "palette"
            color: Colours.tPalette.m3outline
            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).weight(Font.DemiBold).build()
        }

        CachingImage {
            anchors.fill: parent
            path: root.picture
            smooth: !root.PathView.view.moving
            sourceSize: {
                const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                return Qt.size(image.implicitWidth * dpr, image.implicitHeight * dpr);
            }
        }

        // The name sits over the picture rather than under it. The centred card
        // grows over its neighbours, and a label below the picture is the first
        // thing that overlap eats.
        StyledRect {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            implicitHeight: label.implicitHeight + Tokens.padding.small * 2
            color: Qt.alpha(Colours.palette.m3surface, 0.85)

            StyledText {
                id: label

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small

                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                renderType: Text.QtRendering
                text: root.modelData.label
                font: Tokens.font.label.medium
            }

            // How many wallpapers this theme has and which one is showing, so
            // the up and down keys have something to aim at.
            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: Tokens.padding.small
                anchors.verticalCenter: parent.verticalCenter

                visible: root.showsWallpaperCount
                text: `${Math.min(root.wallpaperIndex, root.modelData.wallpapers.length - 1) + 1}/${root.modelData.wallpapers.length}`
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }
        }
    }

    // The theme in use, badged so it stays findable once the carousel has been
    // scrolled away from the card it opened on.
    Loader {
        id: current

        asynchronous: true
        active: root.modelData.name === Schemes.currentTheme

        anchors.top: image.top
        anchors.right: image.right
        anchors.margins: Tokens.padding.small

        sourceComponent: StyledRect {
            color: Colours.palette.m3primary
            radius: Tokens.rounding.full

            implicitWidth: check.implicitHeight + Tokens.padding.extraSmall * 2
            implicitHeight: implicitWidth

            MaterialIcon {
                id: check

                anchors.centerIn: parent

                text: "check"
                color: Colours.palette.m3onPrimary
                fontStyle: Tokens.font.icon.small
            }
        }
    }

    Behavior on scale {
        Anim {}
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
