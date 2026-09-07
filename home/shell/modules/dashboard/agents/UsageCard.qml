import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// One section of the Agents tab: header row, then the caller's content.
StyledRect {
    id: root

    required property string icon
    required property string title

    // Each section owns an accent, so the tab reads as a set of cards instead
    // of one wall of primary. Cards that carry no meaning in colour keep the
    // default.
    property color accent: Colours.palette.m3primary

    default property alias content: contentColumn.data

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    implicitWidth: layout.implicitWidth + Tokens.padding.large * 2
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2

    ColumnLayout {
        id: layout

        // No bottom anchor: the card's height follows this layout, so binding
        // the layout back to the card's height would be circular.
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: root.icon
                color: root.accent
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: root.title
                font: Tokens.font.title.medium
            }
        }

        ColumnLayout {
            id: contentColumn

            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall
        }
    }
}
