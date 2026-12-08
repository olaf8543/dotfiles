pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// One thread in the list: who it is with, what was last said in it, and when.
StyledRect {
    id: root

    // Shape: {id, name, snippet, timestamp, unread, pinned, group, readOnly,
    //         kind, latestMessageId, avatarPath, avatarColour, avatarPeople}
    required property var conversation
    required property bool selected
    required property int avatarSize

    // Somebody typing displaces the snippet, in the accent colour so the row
    // reads as happening now rather than as a new last message. It is the
    // whole of how a thread that is not open says anybody is typing in it.
    readonly property string typingLabel: Messages.typingLabel(conversation)

    signal clicked

    color: selected ? Colours.palette.m3secondaryContainer : "transparent"
    radius: Tokens.rounding.small

    StateLayer {
        radius: root.radius
        onClicked: root.clicked()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        spacing: Tokens.spacing.small

        Avatar {
            implicitHeight: root.avatarSize

            conversation: root.conversation
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            // A row is one line of name over one line of snippet, and each
            // stays one line: a name or a snippet with a newline in it draws
            // as two, out of a row whose height is fixed and over the row
            // below it.
            StyledText {
                Layout.fillWidth: true
                text: root.conversation.name
                font: root.conversation.unread ? Tokens.font.body.builders.medium.weight(Font.Medium).build() : Tokens.font.body.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                Layout.fillWidth: true
                text: root.typingLabel || root.conversation.snippet
                font: Tokens.font.label.small
                color: root.typingLabel ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }

        MaterialIcon {
            visible: root.conversation.pinned
            text: "keep"
            fontStyle: Tokens.font.icon.small
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            text: Messages.timeLabel(root.conversation.timestamp)
            font: Tokens.font.label.small
            color: root.conversation.unread ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
        }
    }
}
