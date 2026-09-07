pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// The reactions Google carries, offered for the message under the cursor,
// with a last cell that opens the full emoji list for anything else.
//
// It takes the keyboard while it is up, so the reply box cannot type over the
// keys that walk it.
StyledRect {
    id: root

    // The message being reacted to. Shape: {id, reactions}.
    required property var message

    // The emoji this account already put on the message, "" for none. Picking
    // it again is what takes it back.
    readonly property string mine: (message.reactions ?? []).find(reaction => reaction.mine)?.emoji ?? ""

    // Every emoji Google has a name for, in the order its own picker offers
    // them. Anything else is a custom reaction, which SMS threads cannot
    // carry.
    // Keep in sync with third_party/mautrix-gmessages/pkg/libgm/gmproto/emojitype.go.
    readonly property var emojis: ["👍", "❤️", "😂", "😮", "😥", "😠", "👎", "🤔", "😢", "😡", "😍"]

    property int currentIndex: Math.max(0, emojis.indexOf(mine))

    // The cells the cursor walks: every offered emoji, then one more that
    // hands over to the full list.
    readonly property int cellCount: emojis.length + 1
    readonly property bool onMoreCell: currentIndex >= emojis.length

    signal picked(emoji: string, remove: bool)
    signal moreRequested
    signal cancelled

    function pickCurrent(): void {
        if (onMoreCell) {
            moreRequested();
            return;
        }
        const emoji = emojis[currentIndex];
        picked(emoji, emoji === mine);
    }

    function moveCursor(delta: int): void {
        currentIndex = Math.max(0, Math.min(cellCount - 1, currentIndex + delta));
    }

    // Handle one keypress, and report whether it was this picker's.
    function handleKey(event: var): bool {
        if (event.key === Qt.Key_Escape) {
            cancelled();
            return true;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            pickCurrent();
            return true;
        }
        if (event.key === Qt.Key_L || event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
            moveCursor(1);
            return true;
        }
        if (event.key === Qt.Key_H || event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
            moveCursor(-1);
            return true;
        }
        // The full list is a search, so it answers to the key a search
        // answers to everywhere else.
        if (event.key === Qt.Key_Slash) {
            moreRequested();
            return true;
        }
        return numberedKey(event);
    }

    // 1 to 9 reach the first nine outright, which is faster than walking to
    // one.
    function numberedKey(event: var): bool {
        if (event.key < Qt.Key_1 || event.key > Qt.Key_9)
            return false;
        const index = event.key - Qt.Key_1;
        if (index >= emojis.length)
            return false;
        currentIndex = index;
        pickCurrent();
        return true;
    }

    implicitHeight: row.implicitHeight + Tokens.padding.small * 2

    color: Colours.palette.m3surfaceContainer
    radius: Tokens.rounding.large

    focus: true
    Keys.onPressed: event => {
        event.accepted = root.handleKey(event);
    }

    Component.onCompleted: forceActiveFocus()

    Row {
        id: row

        anchors.centerIn: parent

        spacing: Tokens.spacing.extraSmall

        Repeater {
            model: root.emojis

            // One offered emoji. The one already sent is marked, so it is
            // clear that picking it takes it back rather than repeats it.
            StyledRect {
                id: option

                required property int index
                required property string modelData

                readonly property bool current: index === root.currentIndex

                implicitWidth: implicitHeight
                implicitHeight: label.implicitHeight + Tokens.padding.small * 2

                color: current ? Colours.palette.m3primaryContainer : "transparent"
                radius: Tokens.rounding.full
                border.width: root.mine === option.modelData ? 2 : 0
                border.color: Colours.palette.m3primary

                StateLayer {
                    radius: option.radius
                    onClicked: {
                        root.currentIndex = option.index;
                        root.pickCurrent();
                    }
                }

                StyledText {
                    id: label

                    anchors.centerIn: parent

                    text: option.modelData
                    font: Tokens.font.body.medium
                }
            }
        }

        // Everything Google's own picker does not offer. An emoji from here
        // goes out as a custom reaction, which an RCS thread carries and an
        // SMS thread refuses.
        StyledRect {
            id: more

            implicitWidth: implicitHeight
            implicitHeight: moreIcon.implicitHeight + Tokens.padding.small * 2

            color: root.onMoreCell ? Colours.palette.m3primaryContainer : "transparent"
            radius: Tokens.rounding.full

            StateLayer {
                radius: more.radius
                onClicked: root.moreRequested()
            }

            MaterialIcon {
                id: moreIcon

                anchors.centerIn: parent

                text: "add_reaction"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
