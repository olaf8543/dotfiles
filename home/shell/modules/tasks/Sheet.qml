pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The surface every question is drawn on: a heading, the caller's content,
// and a line of the keys that answer it.
//
// Opaque on purpose. The rest of the shell is see-through, but a form drawn
// over a board of tasks has to be readable, and the board showing through the
// title field is what makes it unreadable.
StyledRect {
    id: root

    required property string heading

    // The field the keyboard belongs to while the sheet is up. The overlay
    // hands focus to the sheet, so a sheet with fields in it passes focus on
    // rather than holding it where nothing can be typed.
    property Item focusField

    property string keyHints
    property int contentWidth: 460

    default property alias content: contentColumn.data

    readonly property int padding: Tokens.padding.extraLarge

    color: Colours.palette.m3surfaceContainerHigh
    radius: Tokens.rounding.extraLarge

    implicitWidth: contentWidth + padding * 2
    implicitHeight: layout.implicitHeight + padding * 2

    onActiveFocusChanged: if (activeFocus && focusField)
        focusField.forceActiveFocus()

    StyledRect {
        anchors.fill: parent
        radius: parent.radius
        color: "transparent"
        border.width: 1
        border.color: Colours.palette.m3outlineVariant
    }

    ColumnLayout {
        id: layout

        // No bottom anchor: the sheet's height follows this layout, so binding
        // the layout back to the sheet's height would be circular.
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.padding

        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            text: root.heading
            font: Tokens.font.title.medium
        }

        ColumnLayout {
            id: contentColumn

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.keyHints.length > 0
            text: root.keyHints
            font: Tokens.font.label.small
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }
    }
}
