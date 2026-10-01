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
// Older pages load on their own: whenever the oldest loaded message comes into
// view, however it got there, the view asks the service for the page above
// it, and keeps the reader where they were while it goes in.
//
// The panel owns the keyboard in both of a thread's modes, so this view is
// scrolled and walked by the panel calling in rather than by keys of its own.
// What the pointer does to a bubble is raised back to the panel for the same
// reason: the panel owns the actions and the mode, whichever way they were
// asked for.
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

    // Whether the view has been put at the newest message since the thread
    // last had none. The messages are not drawn until it has. A thread's first
    // page goes in at the top of the list and is moved to the end a moment
    // later, and a frame drawn in between shows the oldest loaded messages,
    // which on a busy thread was several frames of the wrong messages.
    property bool positioned: false

    // Whether the message cursor exists, which is whether the thread is in
    // Normal mode. In Insert no bubble is outlined, whatever is held below.
    property bool cursorShown: false

    // Which message the panel's cursor is on, "" for none. This view owns it
    // rather than the service, for the same reason the thread list owns its
    // own: which message is under the cursor is a question about what is on
    // screen, and nothing outside the panel has to know the answer.
    //
    // Held by id rather than by place in the thread: an older page put in
    // above, or a message deleted further up, moves every place after it, and
    // a cursor held by place would end up on a different message.
    property string selectedId: ""

    // Where the cursor's message last was, for the one case an id cannot
    // answer: the message has gone, and the cursor moves to whichever took
    // its place.
    property int lastSelectedIndex: -1

    // A `k` on the oldest loaded message, waiting for the page above it to
    // land so the cursor can step onto the message just above. The id it was
    // pressed on, "" for none.
    property string stepUpFrom: ""

    // Where the reader was when an older page started going in: the first
    // message in view and how far below the top of the view it sat. Shape:
    // {id, offset}, or null.
    property var readingPlace: null

    readonly property int selectedIndex: selectedId ? Messages.messages.findIndex(message => message.id === selectedId) : -1
    readonly property var selectedMessage: cursorShown && selectedIndex >= 0 ? Messages.messages[selectedIndex] : null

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
    signal attachmentClicked(index: int, attachment: int)

    // A bubble was clicked. The panel enters Normal mode with the cursor
    // there; the view does not decide the mode itself.
    signal messageClicked(index: int)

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
        positioned = true;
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

    // Move the view by screens and nothing else, the way the wheel does.
    // Positive is towards the newest message, and a fraction is a fraction of
    // a screen. Insert mode scrolls with this, because a cursor that appeared
    // under a scroll would be a cursor in a mode that has none.
    function scrollViewBy(pages: real): void {
        contentY = Math.max(nearestScroll(), Math.min(furthestScroll(), contentY + pages * height));
        pinnedToBottom = atEnd();
    }

    // Move by screens with the cursor along, which is Normal mode's scroll.
    //
    // The cursor lands on whichever message is now at the edge the view moved
    // towards. A cursor left behind up the history is what makes the next
    // move jump the view back to it.
    function scrollBy(pages: real): void {
        scrollViewBy(pages);
        const edge = pages < 0 ? contentY + scrollOffPixels : contentY + height - 1 - scrollOffPixels;
        takeCursorTo(edge, pages < 0 ? 1 : -1);
    }

    // Move the cursor by whole messages. A cursor the wheel left off screen is
    // brought back on the way: the message it lands on is revealed, and that
    // message is next to the one it left.
    //
    // Up from the oldest loaded message is up into the page above it, which
    // is loaded first and stepped into when it lands.
    function moveSelection(delta: int): void {
        if (count === 0)
            return;
        if (selectedIndex < 0) {
            selectNewest();
            return;
        }
        if (delta < 0 && selectedIndex === 0 && Messages.hasOlder) {
            revealMessage(0, 0);
            stepUpFrom = selectedId;
            Messages.loadOlder();
            return;
        }
        selectMessage(Math.max(0, Math.min(count - 1, selectedIndex + delta)), delta);
    }

    // Whether the oldest loaded message is on screen, which is when the page
    // above it is wanted. An unrealised first message is not on screen.
    function oldestInView(): bool {
        const first = itemAtIndex(0);
        return first !== null && first.y + first.height > contentY;
    }

    function loadOlderIfAtTop(): void {
        if (count > 0 && Messages.hasOlder && !Messages.loadingOlder && oldestInView())
            Messages.loadOlder();
    }

    // Note the reader's place before an older page goes in above it.
    //
    // By message and offset rather than by scroll position, for the reason
    // atEnd() gives: delegates of varying height move the content's origin as
    // they are measured, so a position from before the page means nothing
    // after it.
    function holdReadingPlace(): void {
        const index = indexAt(width / 2, contentY + 1);
        const item = index >= 0 ? itemAtIndex(index) : null;
        readingPlace = item && Messages.messages[index] ? {
            id: Messages.messages[index].id,
            offset: item.y - contentY
        } : null;
        // A thread short enough to fit is at its end as well as its top, and
        // following the end would scroll the reader away from the page they
        // asked for.
        pinnedToBottom = false;
    }

    // Put the reader back where holdReadingPlace() found them, and take a
    // pending `k` up into the page that has just landed.
    function restoreReadingPlace(): void {
        const place = readingPlace;
        readingPlace = null;
        if (place) {
            const index = Messages.messages.findIndex(message => message.id === place.id);
            if (index >= 0) {
                forceLayout();
                positionViewAtIndex(index, ListView.Beginning);
                const item = itemAtIndex(index);
                if (item)
                    contentY = item.y - place.offset;
            }
        }
        pinnedToBottom = atEnd();
        if (stepUpFrom) {
            const from = Messages.messages.findIndex(message => message.id === stepUpFrom);
            stepUpFrom = "";
            if (from > 0)
                selectMessage(from - 1, -1);
        }
    }

    // The newest message is the one next to the reply box, and where the
    // cursor starts whenever it has nowhere better to be.
    //
    // The view follows the end afterwards whatever `atEnd()` says. A thread
    // that has just loaded has not measured its delegates yet, and would
    // otherwise stop following just before the state line or the typing
    // bubble shortens the view.
    function selectNewest(): void {
        if (count === 0)
            return;
        selectMessage(count - 1, 1);
        pinnedToBottom = true;
    }

    function selectOldest(): void {
        if (count > 0)
            selectMessage(0, -1);
    }

    // Put the cursor on one message and bring it into view. `towards` is which
    // way the cursor is travelling, and 0 for a message that was clicked,
    // which needs no room made after it: it is already on screen.
    function selectMessage(index: int, towards: int): void {
        const message = Messages.messages[index];
        if (!message)
            return;
        selectedId = message.id;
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
        selectedId = "";
        lastSelectedIndex = -1;
    }

    // Normal mode always has a message under the cursor, unless the thread is
    // empty. A thread that opened in Normal before its messages arrived, and a
    // cursor whose message was deleted, both come through here.
    function ensureCursor(): void {
        if (!cursorShown || count === 0 || selectedIndex >= 0)
            return;
        if (selectedId && lastSelectedIndex >= 0)
            selectMessage(Math.min(lastSelectedIndex, count - 1), 0);
        else
            selectNewest();
    }

    // Put the cursor on the message at a content position, having scrolled
    // there. `step` is which way to look for one when the position lands in
    // the gap between two delegates, where nothing answers.
    function takeCursorTo(contentPosition: real, step: int): void {
        for (let probe = 0; probe <= spacing + 1; probe++) {
            const index = indexAt(width / 2, contentPosition + probe * step);
            if (index >= 0 && Messages.messages[index]) {
                selectedId = Messages.messages[index].id;
                return;
            }
        }
    }

    // Diffed into the list rather than assigned to it. The service hands out a
    // new array for every change -- a message, a delivery status, a reaction --
    // and assigning one destroys and rebuilds every delegate, which drops the
    // view to the top and repaints the whole thread.
    //
    // Matched by message id. Without a key `ScriptModel` compares rows by
    // content, so a message whose status or attachment state moved counted as
    // a different row: its delegate was removed and a new one put in. When
    // that was every message, as when Google's newest page replaced the
    // store's, the view dropped to the top for a few frames. Keyed, a changed
    // message keeps its delegate, which repaints from the new `modelData`.
    model: ScriptModel {
        values: Messages.messages
        objectProp: "id"
    }

    spacing: Tokens.spacing.small
    clip: true
    contentItem.opacity: positioned ? 1 : 0

    // A drag or a flick is the other way the view leaves the end.
    onMovementEnded: pinnedToBottom = atEnd()

    // The wheel, a drag, `k`, ctrl+u, ctrl+b and page up all move the view
    // the same way, so this is where all of them reach the top of what is
    // loaded.
    onContentYChanged: Qt.callLater(loadOlderIfAtTop)

    // A delegate settling on its height moves the end of the list, and a new
    // message moves it too.
    onContentHeightChanged: Qt.callLater(followEnd)

    // So does the view itself getting shorter, which is what the typing bubble
    // appearing below it does: the content stays where it is while the bottom
    // edge comes up over the newest message.
    onHeightChanged: Qt.callLater(followEnd)
    onCountChanged: {
        // An empty thread is at its end, so whatever fills it next is put
        // there, and drawn once it is.
        if (count === 0) {
            pinnedToBottom = true;
            positioned = false;
        }
        Qt.callLater(followEnd);
        Qt.callLater(loadOlderIfAtTop);
        ensureCursor();
    }

    onCursorShownChanged: ensureCursor()
    onSelectedIndexChanged: {
        // Deferred: moving the cursor from inside this handler writes the
        // id that `selectedIndex` is still being worked out from.
        if (selectedIndex >= 0)
            lastSelectedIndex = selectedIndex;
        else if (selectedId)
            Qt.callLater(ensureCursor);
    }

    Component.onCompleted: scrollToEnd()

    delegate: MessageRow {
        required property int index
        required property var modelData

        width: root.width

        message: modelData
        selected: root.cursorShown && modelData.id === root.selectedId

        // Hover moves nothing. The reply box growing with a long draft slides
        // the list under a pointer that has not moved, and a cursor that
        // followed hover would land on whichever bubble came up under it.
        onClicked: root.messageClicked(index)
        onReactRequested: root.reactRequested(index)
        onReactionClicked: emoji => root.reactionClicked(index, emoji)
        onAttachmentClicked: attachment => root.attachmentClicked(index, attachment)
    }

    // An older page going in, or the first paint giving way to Google's
    // newest page, either of which may be what makes the top of a short
    // thread want loading.
    Connections {
        function onOlderPageLanding(): void {
            root.holdReadingPlace();
        }

        function onOlderPageLanded(): void {
            root.restoreReadingPlace();
        }

        function onLoadingOlderChanged(): void {
            // A page that failed never lands, and leaves nothing to step
            // into.
            if (!Messages.loadingOlder)
                root.stepUpFrom = "";
            Qt.callLater(root.loadOlderIfAtTop);
        }

        function onHasOlderChanged(): void {
            Qt.callLater(root.loadOlderIfAtTop);
        }

        target: Messages
    }

    Loader {
        // A Flickable puts declared children inside the part that scrolls, so
        // the indicator has to name the view as its parent to stay put.
        parent: root
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Tokens.padding.small

        active: Messages.loadingOlder

        sourceComponent: LoadingIndicator {
            implicitSize: Tokens.sizes.dashboard.logoSize
        }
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
