pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// One thread's messages, oldest at the top, newest in view.
//
// The reply box below has the keyboard, so this view is scrolled by the panel
// calling in rather than by keys of its own. What the pointer does to a bubble
// is raised back to the panel for the same reason: the panel owns the actions,
// whichever way they were asked for.
VerticalFadeListView {
    id: root

    // Whether the view follows the newest message. Only a scroll away from the
    // end clears it: a message that arrives while the end is in view keeps the
    // view there, and one that arrives while the user has scrolled back leaves
    // them where they were reading.
    //
    // Held rather than read off the scroll position on demand, because the
    // question it answers is what the reader was doing before the list changed
    // shape, which the position after the change no longer says.
    property bool pinnedToBottom: true

    // Which message the panel's cursor is on, -1 for none. This view owns it
    // rather than the service, for the same reason the thread list owns its
    // own: which message is under the cursor is a question about what is on
    // screen, and nothing outside the panel has to know the answer.
    property int selectedIndex: -1

    readonly property var selectedMessage: selectedIndex >= 0 ? (Messages.messages[selectedIndex] ?? null) : null
    readonly property bool hasSelection: selectedMessage !== null

    // How many messages past the cursor stay in view when it moves, so the
    // one it lands on is never against the edge with nothing after it to read.
    readonly property int scrollOffMessages: 2

    // How far in from the edge the cursor lands after a scroll by screens, for
    // the same reason: a message flush against the edge it arrived at is half
    // out of view.
    readonly property real scrollOffPixels: height * 0.15

    // What the pointer asks of the panel, which owns these actions. `index` is
    // the message's own place in the thread.
    signal reactRequested(index: int)
    signal reactionClicked(index: int, emoji: string)

    // Whether the newest message is in view.
    //
    // Asked of the message rather than of the scroll position: a list of
    // varying-height delegates estimates the ones it has not measured, so it
    // moves its own content origin as it learns their heights, and a position
    // compared against a content height says nothing reliable. An unrealised
    // last message is one that is not on screen.
    function atEnd(): bool {
        if (count === 0)
            return true;
        const last = itemAtIndex(count - 1);
        return last !== null && last.y + last.height <= contentY + height + 1;
    }

    // The scroll positions the view may take, which start at the content's own
    // origin rather than at zero.
    function nearestScroll(): real {
        return originY;
    }

    function furthestScroll(): real {
        return originY + Math.max(0, contentHeight - height);
    }

    // Put the newest message at the bottom of the view.
    //
    // Positioned on that message rather than on the end of the content:
    // `positionViewAtEnd` aims at a content height that is part estimate while
    // the messages above are still unmeasured, and lands the view in blank
    // space past the last bubble.
    function scrollToEnd(): void {
        if (count === 0)
            return;
        forceLayout();
        positionViewAtIndex(count - 1, ListView.End);
        pinnedToBottom = true;
    }

    // Keep the end in view, once the list has finished changing shape.
    //
    // Deferred, and reading the flag when it runs rather than when it was
    // asked for: scrolling up creates the delegates above, which moves the
    // content height, which asks for this -- and by the time it runs the view
    // is no longer meant to be following the end.
    function followEnd(): void {
        if (pinnedToBottom)
            scrollToEnd();
    }

    // Move by screens, the way page keys move any other list. Positive is
    // towards the newest message, and a fraction is a fraction of a screen.
    //
    // The cursor comes along, onto whichever message is now at the edge the
    // view moved towards. A cursor left behind up the history is what makes
    // the next move jump the view back to it.
    function scrollBy(pages: real): void {
        contentY = Math.max(nearestScroll(), Math.min(furthestScroll(), contentY + pages * height));
        pinnedToBottom = atEnd();
        const edge = pages < 0 ? contentY + scrollOffPixels : contentY + height - 1 - scrollOffPixels;
        takeCursorTo(edge, pages < 0 ? 1 : -1);
    }

    // Move the cursor by whole messages. The first move from nothing selected
    // starts at the newest message, which is the one next to the reply box.
    function moveSelection(delta: int): void {
        if (count === 0)
            return;
        if (selectedIndex < 0) {
            selectMessage(count - 1, 1);
            return;
        }
        selectMessage(Math.max(0, Math.min(count - 1, selectedIndex + delta)), delta);
    }

    // Put the cursor on one message and bring it into view. `towards` is which
    // way the cursor is travelling, and 0 for a message that was clicked,
    // which needs no room made after it: it is already on screen.
    function selectMessage(index: int, towards: int): void {
        selectedIndex = index;
        revealMessage(index, towards);
        pinnedToBottom = atEnd();
    }

    // Show the message, and the ones after it in the direction of travel.
    //
    // Two positioning calls rather than one: `ListView.Contain` stops as soon
    // as the message is on screen, which leaves it against the edge it came
    // in at. Containing the message `scrollOffMessages` further on first is
    // what puts that much of the thread after the cursor, and containing the
    // cursor itself second is what keeps it in view when the two cannot both
    // fit.
    function revealMessage(index: int, towards: int): void {
        if (towards !== 0)
            positionViewAtIndex(Math.max(0, Math.min(count - 1, index + towards * scrollOffMessages)), ListView.Contain);
        positionViewAtIndex(index, ListView.Contain);
    }

    function clearSelection(): void {
        selectedIndex = -1;
    }

    // Put the cursor on the message at a content position, having scrolled
    // there. `step` is which way to look for one when the position lands in
    // the gap between two delegates, where nothing answers.
    function takeCursorTo(contentPosition: real, step: int): void {
        for (let probe = 0; probe <= spacing + 1; probe++) {
            const index = indexAt(width / 2, contentPosition + probe * step);
            if (index >= 0) {
                selectedIndex = index;
                return;
            }
        }
    }

    // Diffed into the list rather than assigned to it. The service hands out a
    // new array for every change -- a message, a delivery status, a reaction --
    // and assigning one destroys and rebuilds every delegate, which drops the
    // view to the top and repaints the whole thread. `ScriptModel` keeps the
    // delegates whose message did not change.
    model: ScriptModel {
        values: Messages.messages
    }

    spacing: Tokens.spacing.small
    clip: true

    // A drag or a flick is the other way the view leaves the end.
    onMovementEnded: pinnedToBottom = atEnd()

    // A delegate settling on its height moves the end of the list, and a new
    // message moves it too.
    onContentHeightChanged: Qt.callLater(followEnd)

    // So does the view itself getting shorter, which is what the typing bubble
    // appearing below it does: the content stays where it is while the bottom
    // edge comes up over the newest message.
    onHeightChanged: Qt.callLater(followEnd)
    onCountChanged: {
        Qt.callLater(followEnd);
        // A deleted message, or a refresh that returned fewer, must not leave
        // the cursor pointing past the end.
        if (selectedIndex >= count)
            selectedIndex = count - 1;
    }

    Component.onCompleted: scrollToEnd()

    delegate: MessageRow {
        required property int index
        required property var modelData

        width: root.width

        message: modelData
        selected: index === root.selectedIndex

        // The pointer addresses a message by being over it, the way the
        // keyboard addresses one with the cursor: the keys that act on a
        // message act on whichever one the pointer is on. Only the arrival
        // counts, so a letter typed with the pointer sitting still takes the
        // cursor off and stays off.
        onHoveredChanged: {
            if (hovered)
                root.selectMessage(index, 0);
        }

        onClicked: root.selectMessage(index, 0)
        onReactRequested: root.reactRequested(index)
        onReactionClicked: emoji => root.reactionClicked(index, emoji)
    }

    Loader {
        // A Flickable puts declared children inside the part that scrolls, so
        // the indicator has to name the view as its parent to stay put.
        parent: root
        anchors.centerIn: parent

        active: Messages.loadingMessages && root.count === 0

        sourceComponent: LoadingIndicator {
            implicitSize: Tokens.sizes.dashboard.logoSize * 2
        }
    }

    Loader {
        // Same reason as the indicator above: a declared child of a Flickable
        // scrolls with the content.
        parent: root
        anchors.centerIn: parent
        width: parent.width - Tokens.padding.extraLarge * 2

        // A thread with nothing in it is either empty or broken, and an empty
        // view alone does not say which.
        active: !Messages.loadingMessages && root.count === 0

        sourceComponent: StyledText {
            horizontalAlignment: Text.AlignHCenter
            text: Messages.threadFailure || qsTr("No messages in this thread")
            font: Tokens.font.body.medium
            color: Messages.threadFailure ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }
}
