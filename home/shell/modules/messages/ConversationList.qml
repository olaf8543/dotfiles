pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.containers
import qs.services

// The thread list, walked with j and k and opened with enter.
//
// The cursor is this view's own rather than the service's: which thread is
// under it is a question about what is on screen, and nothing outside the
// panel has to know the answer.
VerticalFadeListView {
    id: root

    required property int rowHeight
    required property int avatarSize

    // How many rows past the cursor stay in view when it moves, so the one it
    // lands on is never against the edge with nothing after it to read.
    readonly property int scrollOffRows: 2

    function moveCursor(delta: int): void {
        if (count === 0)
            return;
        currentIndex = Math.max(0, Math.min(count - 1, currentIndex + delta));
        revealCursor(delta);
    }

    // Show the row under the cursor, and the rows after it in the direction of
    // travel.
    //
    // Two positioning calls rather than one: `ListView.Contain` stops as soon
    // as the row is on screen, which leaves it against the edge it came in at.
    // Containing the row `scrollOffRows` further on first is what puts that
    // much of the list after the cursor, and containing the cursor itself
    // second is what keeps it in view when the two cannot both fit.
    function revealCursor(towards: int): void {
        positionViewAtIndex(Math.max(0, Math.min(count - 1, currentIndex + towards * scrollOffRows)), ListView.Contain);
        positionViewAtIndex(currentIndex, ListView.Contain);
    }

    function jumpToEnd(toBottom: bool): void {
        if (count === 0)
            return;
        currentIndex = toBottom ? count - 1 : 0;
        positionViewAtIndex(currentIndex, ListView.Contain);
    }

    function openCurrent(): void {
        const conversation = Messages.conversations[currentIndex];
        if (conversation)
            Messages.openConversation(conversation.id);
    }

    // Diffed into the list rather than assigned to it: a message arriving
    // rewrites the whole thread list, and assigning it would rebuild every row
    // for the one that moved.
    model: ScriptModel {
        values: Messages.conversations
    }

    currentIndex: 0
    spacing: Tokens.spacing.extraSmall
    clip: true

    // A refresh that drops the thread the cursor was on must not leave it
    // pointing past the end of the list.
    onCountChanged: currentIndex = Math.max(0, Math.min(count - 1, currentIndex))

    delegate: ConversationRow {
        required property int index
        required property var modelData

        width: root.width
        height: root.rowHeight

        conversation: modelData
        selected: index === root.currentIndex
        avatarSize: root.avatarSize

        onClicked: {
            root.currentIndex = index;
            root.openCurrent();
        }
    }
}
