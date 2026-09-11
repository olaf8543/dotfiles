import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services

// One row of the Omarchy menu.
//
// The glyph is Omarchy's own: every item in omarchy-menu.jsonc carries a Nerd
// Font codepoint, so the icon column is mono-font text rather than a
// MaterialIcon. App rows carry a desktop icon instead and draw that.
Item {
    id: root

    required property var modelData
    required property var list

    readonly property bool isPage: root.modelData?.kind === "menu" || root.modelData?.kind === "link"
    readonly property bool isApp: root.modelData?.kind === "app"

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.list.activate(root.modelData)
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        Item {
            id: icon

            anchors.verticalCenter: parent.verticalCenter

            implicitWidth: parent.height * 0.8
            implicitHeight: parent.height * 0.8

            IconImage {
                anchors.centerIn: parent

                asynchronous: true
                visible: root.isApp
                implicitSize: parent.height
                source: root.isApp ? Quickshell.iconPath(root.modelData?.appIcon, "image-missing") : ""
            }

            StyledText {
                anchors.centerIn: parent

                visible: !root.isApp
                text: root.modelData?.icon ?? ""
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.mono.builders.large.scale(1.15).build()
            }
        }

        Item {
            anchors.left: icon.right
            anchors.right: trailing.left
            anchors.leftMargin: Tokens.spacing.medium
            anchors.rightMargin: Tokens.spacing.medium
            anchors.verticalCenter: icon.verticalCenter

            implicitHeight: label.implicitHeight + (detail.visible ? detail.implicitHeight : 0)

            StyledText {
                id: label

                anchors.left: parent.left
                anchors.right: parent.right

                text: root.modelData?.label ?? ""
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            StyledText {
                id: detail

                anchors.top: label.bottom
                anchors.left: parent.left
                anchors.right: parent.right

                text: root.modelData?.detail ?? ""
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                visible: text.length > 0
                elide: Text.ElideRight
            }
        }

        // How many rows a page holds, and the arrow saying it opens one.
        Row {
            id: trailing

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            spacing: Tokens.spacing.small
            visible: root.isPage

            StyledText {
                anchors.verticalCenter: parent.verticalCenter

                // A page whose rows are enumerated on demand counts nothing
                // until it has been opened, and a bare "0" reads as empty.
                text: root.modelData?.childCount ?? 0
                visible: (root.modelData?.childCount ?? 0) > 0
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
            }

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter

                text: "chevron_right"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }
        }
    }
}
