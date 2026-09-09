pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The messages panel: a thread list, or one thread with a box to reply in.
//
// The list is driven from the keyboard the way the tasks board is -- j and k
// walk it, enter opens what is under the cursor. A thread is the other way
// around: the reply box holds the keyboard so plain letters type, and the keys
// that are the panel's own are the ones with ctrl on them.
//
// A thread has a second cursor, on one message rather than on the thread.
// ctrl+j and ctrl+k walk it, and while it is somewhere the plain keys it owns
// -- y, o, e, d -- act on that message instead of typing. Any other letter
// takes the cursor off and goes back to typing.
//
// Everything the keys reach, the pointer reaches too: a row or a bubble is
// clicked to put the cursor on it, the header's arrow goes back to the list,
// and a reaction is sent from the button beside the bubble or taken back by
// clicking its own chip.
//
// The panel does not print what any of that is. `?`, ctrl+/ in a thread, or
// the header's last button show the sheet that does.
Item {
    id: root

    required property ScreenState screenState

    readonly property int padding: Tokens.padding.large

    readonly property int rowHeight: 56
    readonly property int avatarSize: 36

    readonly property bool threadOpen: Messages.openConversationId !== ""
    readonly property bool busy: !Messages.ready && !Messages.failure

    // The open thread's own row from the list, or a stand-in for the instant
    // before the list has caught up with the thread being open.
    readonly property var headerConversation: Messages.currentConversation ?? ({
            name: qsTr("Thread"),
            group: false,
            avatarPath: "",
            avatarColour: ""
        })

    // The message under the thread's own cursor, or null when it is nowhere.
    readonly property var selectedMessage: (thread.item as ThreadView)?.selectedMessage ?? null

    // Which message a second `d` would delete. Deleting is irreversible and
    // reaches the phone, so it takes the key twice.
    property string deleteArmedId: ""

    readonly property bool deleteArmed: deleteArmedId !== "" && deleteArmedId === selectedMessage?.id

    // The message the reaction picker is open for, "" when it is down.
    property string reactingToId: ""

    // The message being replied to, "" for a reply box that answers nothing.
    property string replyingToId: ""

    // That message itself, for the strip above the reply box. Null once it is
    // no longer in the thread, which a deletion does.
    readonly property var replyingTo: replyingToId ? Messages.messageById(replyingToId) : null

    // Whether the full emoji list is up. It reacts with what is picked while
    // the reaction picker is behind it, and types it into the reply box
    // otherwise.
    property bool choosingEmoji: false

    // Whether the sheet of keys is up.
    property bool helpOpen: false

    // Only one picker is ever up, and whichever it is has the keyboard. The
    // sheet of keys does not: it has nothing to do with the keyboard beyond
    // being put away by the next key, which the panel does for it.
    readonly property bool pickerOpen: reactingToId !== "" || choosingEmoji

    // The list has nothing to show. That is the first fetch, a fetch that
    // failed, or an inbox that really is empty, and all three belong to the
    // placeholder rather than to an empty list view.
    readonly property bool listEmpty: Messages.conversations.length === 0

    // Why the list is empty. A daemon that cannot reach Google answers with an
    // empty list and an error in its status rather than with a failed request,
    // so the status is part of the answer; the trailing "" is the field the
    // daemon leaves out when nothing is wrong.
    readonly property string listFailure: Messages.failure || Messages.status.error || ""
    readonly property string emptyMessage: Messages.failureLabel(listFailure) || qsTr("No conversations")

    // What to do about it, on the line under the message. An empty inbox is
    // not a failure, so it gets the plain re-read hint rather than a fix.
    readonly property string emptyHint: listFailure ? Messages.failureHint(listFailure) : qsTr("Press r to re-read")

    // What is wrong, when something is. Deliberately not a list of the keys:
    // the sheet on `?` is where those are, and a hint printed across the top
    // of the panel is only read the first few times.
    readonly property string stateLabel: {
        if (Messages.reauthing)
            return qsTr("Reconnecting…");
        if (Messages.restarting)
            return qsTr("Restarting…");
        if (Messages.refreshing)
            return qsTr("Refreshing…");
        if (Messages.status.error)
            return Messages.failureLabel(Messages.status.error);
        if (!Messages.status.paired)
            return qsTr("not paired");
        if (!Messages.status.connected)
            return qsTr("connecting");
        if (!Messages.status.phoneResponding)
            return qsTr("phone offline");
        return root.threadOpen ? root.threadState : "";
    }

    // Whether the state line is a complaint rather than a progress report.
    readonly property bool stateIsError: !Messages.working && (Messages.status.error !== "" || (root.threadOpen && Messages.threadFailure !== ""))

    readonly property string threadState: {
        // A send, a reaction or a deletion that Google refused is worth a word
        // in the one place the panel has for saying what is going on.
        if (Messages.threadFailure)
            return Messages.failureLabel(Messages.threadFailure);
        // A prompt rather than a hint: the second `d` cannot be undone.
        if (root.deleteArmed)
            return qsTr("d again to delete");
        return "";
    }

    // Answer the message under the cursor: the reply box keeps what is typed
    // into it, and the send names the message it answers.
    //
    // RCS only. Google carries a reply on an RCS thread and nothing on an SMS
    // one, where the same send would arrive as a plain message with nothing to
    // say what it was about.
    function startReply(message: var): void {
        if ((Messages.currentConversation?.kind ?? "") !== "RCS") {
            Messages.threadFailure = qsTr("Replies need RCS; this thread is SMS");
            return;
        }
        Messages.threadFailure = "";
        replyingToId = message.id;
        // The cursor goes off, because the next thing to happen is typing: a
        // cursor left on the message would take those letters as keys.
        clearSelection();
        composerBox()?.focusMessage();
    }

    function cancelReply(): void {
        replyingToId = "";
        composerBox()?.focusMessage();
    }

    function close(): void {
        screenState.messages = false;
    }

    function threadView(): var {
        return thread.item as ThreadView;
    }

    function composerBox(): var {
        return composer.item as Composer;
    }

    // Hand one keypress to whichever view is up, keeping back the ones that
    // close the panel. A picker takes the keyboard for as long as it is up, so
    // its own keys never arrive here.
    function handleKey(event: var): void {
        // The sheet of keys is read and then dismissed; nothing is done while
        // it is up.
        if (helpOpen) {
            event.accepted = true;
            helpOpen = false;
            return;
        }
        if (event.key === Qt.Key_Escape) {
            event.accepted = true;
            // Undone in the order they were done: the reply being written,
            // then the cursor, then the panel itself.
            if (threadOpen && replyingToId)
                cancelReply();
            else if (threadOpen && selectedMessage)
                clearSelection();
            else
                close();
            return;
        }
        if (threadOpen)
            handleThreadKey(event);
        else
            handleListKey(event);
    }

    // In a thread the reply box has the keyboard, so only the keys it leaves
    // alone reach here.
    function handleThreadKey(event: var): void {
        const view = threadView();
        const control = (event.modifiers & Qt.ControlModifier) !== 0;
        // Anything but a second `d` takes the delete back off.
        if (control || event.key !== Qt.Key_D)
            deleteArmedId = "";

        event.accepted = true;
        if (control && event.key === Qt.Key_B)
            Messages.closeConversation();
        else if (control && event.key === Qt.Key_J)
            view?.moveSelection(1);
        else if (control && event.key === Qt.Key_K)
            view?.moveSelection(-1);
        else if (control && event.key === Qt.Key_D)
            view?.scrollBy(0.5);
        else if (control && event.key === Qt.Key_U)
            view?.scrollBy(-0.5);
        else if (event.key === Qt.Key_PageDown)
            view?.scrollBy(1);
        else if (event.key === Qt.Key_PageUp)
            view?.scrollBy(-1);
        else if (control && event.key === Qt.Key_E)
            choosingEmoji = true;
        else if (control && event.key === Qt.Key_O)
            composerBox()?.toggleAttachment();
        else if (control && event.key === Qt.Key_Slash)
            helpOpen = true;
        else if (!control && handleMessageKey(event))
            event.accepted = true;
        else
            declineThreadKey(event);
    }

    // Let a key the panel does not own reach the reply box, and take the
    // message cursor off first if the key is one that types, so that typing
    // resumes where it left off.
    function declineThreadKey(event: var): void {
        event.accepted = false;
        if (event.text.length > 0)
            clearSelection();
    }

    // The keys that act on the message under the cursor, which are plain
    // letters and so only exist while the cursor is somewhere. Reports whether
    // the key was one of them.
    function handleMessageKey(event: var): bool {
        const message = selectedMessage;
        if (!message)
            return false;
        const enterOnAnEmptyBox = (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (composerBox()?.empty ?? false);
        if (event.key === Qt.Key_Question)
            helpOpen = true;
        else if (event.key === Qt.Key_Y)
            copyMessage(message);
        else if (event.key === Qt.Key_O || enterOnAnEmptyBox)
            openAttachment(message);
        else if (event.key === Qt.Key_E)
            reactingToId = message.id;
        else if (event.key === Qt.Key_A)
            startReply(message);
        else if (event.key === Qt.Key_D)
            armOrDelete(message);
        else
            return false;
        return true;
    }

    function handleListKey(event: var): void {
        const list = threads.item as ConversationList;
        if (!list)
            return;
        event.accepted = true;
        if (event.key === Qt.Key_J || event.key === Qt.Key_Down)
            list.moveCursor(1);
        else if (event.key === Qt.Key_K || event.key === Qt.Key_Up)
            list.moveCursor(-1);
        else if (event.key === Qt.Key_G)
            list.jumpToEnd(event.modifiers & Qt.ShiftModifier);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            list.openCurrent();
        else if (event.key === Qt.Key_R && (event.modifiers & Qt.ShiftModifier))
            Messages.reauth();
        else if (event.key === Qt.Key_R)
            Messages.reload();
        else if (event.key === Qt.Key_Question)
            helpOpen = true;
        else
            event.accepted = false;
    }

    function clearSelection(): void {
        deleteArmedId = "";
        threadView()?.clearSelection();
    }

    // Copy what the message says, or where its attachment landed for one that
    // says nothing.
    function copyMessage(message: var): void {
        Quickshell.clipboardText = message.text || (message.media ?? []).map(media => media.path).filter(path => path).join("\n");
    }

    // Open a message's attachment in whatever handles the file, downloading it
    // first if the daemon has not needed to yet.
    function openAttachment(message: var): void {
        const media = (message.media ?? [])[0];
        if (!media)
            return;
        if (media.path) {
            Quickshell.execDetached(["xdg-open", media.path]);
            return;
        }
        Messages.fetchMedia(media.id, path => Quickshell.execDetached(["xdg-open", path]));
    }

    // The first `d` arms, the second deletes.
    function armOrDelete(message: var): void {
        if (deleteArmedId === message.id) {
            deleteArmedId = "";
            Messages.deleteMessage(message.id);
            return;
        }
        deleteArmedId = message.id;
    }

    function applyReaction(emoji: string, remove: bool): void {
        Messages.react(reactingToId, emoji, remove);
        reactingToId = "";
    }

    // Where an emoji picked out of the full list goes: onto the message the
    // reaction picker is open for, or into the reply box when it was opened
    // over the composer instead.
    function useEmoji(emoji: string): void {
        choosingEmoji = false;
        if (reactingToId !== "")
            applyReaction(emoji, false);
        else
            composerBox()?.insertEmoji(emoji);
    }

    // The pointer's way to the reaction picker. The cursor goes onto the
    // message first, because the picker acts on whatever it is on.
    function reactToMessage(index: int): void {
        const message = Messages.messages[index];
        if (!message)
            return;
        threadView()?.selectMessage(index, 0);
        reactingToId = message.id;
    }

    // A click on a chip under a bubble sends that emoji, or takes it back when
    // it is this account's own.
    function toggleReaction(index: int, emoji: string): void {
        const message = Messages.messages[index];
        if (!message)
            return;
        const mine = (message.reactions ?? []).some(reaction => reaction.mine && reaction.emoji === emoji);
        Messages.react(message.id, emoji, mine);
    }

    focus: true
    Keys.onPressed: event => root.handleKey(event)

    // A panel that is up is a panel being typed at. In a thread the composer
    // takes the keyboard from here as soon as it loads.
    Component.onCompleted: forceActiveFocus()

    onThreadOpenChanged: {
        reactingToId = "";
        replyingToId = "";
        choosingEmoji = false;
        helpOpen = false;
        deleteArmedId = "";
        if (!threadOpen)
            forceActiveFocus();
    }

    // A picker had the keyboard. The reply box takes it back, or the panel
    // itself while the thread list is up.
    onPickerOpenChanged: {
        if (pickerOpen)
            return;
        if (threadOpen)
            composerBox()?.focusMessage();
        else
            forceActiveFocus();
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.padding
        spacing: Tokens.spacing.medium

        RowLayout {
            id: header

            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                visible: !root.threadOpen
                text: "chat"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            IconButton {
                visible: root.threadOpen
                icon: "arrow_back"
                type: IconButton.Text
                inactiveOnColour: Colours.palette.m3primary
                onClicked: Messages.closeConversation()
            }

            Avatar {
                implicitHeight: root.avatarSize

                visible: root.threadOpen
                conversation: root.headerConversation
            }

            StyledText {
                Layout.fillWidth: true
                text: root.threadOpen ? root.headerConversation.name : qsTr("Messages")
                font: Tokens.font.title.medium
                elide: Text.ElideRight
            }

            // The pointer's way to the sheet of keys, which the keyboard
            // reaches with `?`.
            IconButton {
                icon: "help"
                type: IconButton.Text
                onClicked: root.helpOpen = true
            }
        }

        // What is going on, on its own line: the header is a name and a photo
        // wide and has no room left beside them.
        StyledText {
            Layout.fillWidth: true
            visible: root.stateLabel !== ""
            text: root.stateLabel
            font: Tokens.font.label.small
            color: root.stateIsError ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        // That the panel is doing something, for the keys whose whole effect
        // is a round trip. `r` on a list the daemon answers from its own cache
        // is otherwise indistinguishable from a key that did nothing at all.
        StyledProgressBar {
            Layout.fillWidth: true
            visible: Messages.working
            indeterminate: true
        }

        Loader {
            id: threads

            // The body is one view at a time, so exactly one of these three
            // loaders takes the room the header and the reply box leave. An
            // inactive one is hidden rather than merely emptied, because a
            // `ColumnLayout` gives an item that is only inactive its own
            // preferred height all the same.
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: !root.threadOpen && !root.busy && !root.listEmpty
            visible: active

            sourceComponent: ConversationList {
                rowHeight: root.rowHeight
                avatarSize: root.avatarSize
            }
        }

        Loader {
            id: thread

            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.threadOpen
            visible: active

            sourceComponent: ThreadView {
                onReactRequested: index => root.reactToMessage(index)
                onReactionClicked: (index, emoji) => root.toggleReaction(index, emoji)
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: !root.threadOpen && (root.busy || root.listEmpty)
            visible: active

            sourceComponent: Placeholder {
                loading: root.busy || Messages.reauthing
                failed: root.listFailure !== ""
                message: root.emptyMessage
                hint: root.emptyHint
            }
        }

        Loader {
            id: typing

            // Outside the thread view rather than at the end of it. See
            // TypingIndicator.qml for why that is not merely a layout choice.
            Layout.fillWidth: true
            active: root.threadOpen && Messages.isTyping(Messages.currentConversation)
            visible: active

            sourceComponent: TypingIndicator {
                who: Messages.typingWho(Messages.currentConversation)
            }
        }

        Loader {
            id: picker

            Layout.fillWidth: true
            active: root.pickerOpen
            visible: active

            sourceComponent: root.choosingEmoji ? emojis : reactions
        }

        Loader {
            id: composer

            // The reply box takes the keyboard as it loads, so it exists only
            // while a thread is open; one kept around invisibly would hold the
            // keyboard the list needs.
            Layout.fillWidth: true
            active: root.threadOpen
            visible: active

            sourceComponent: Composer {
                replyingTo: root.replyingTo

                onPanelKeyPressed: event => root.handleKey(event)
                onSent: {
                    root.replyingToId = "";
                    // A message of one's own is always worth seeing land, and
                    // the view may have been left up the thread by whichever
                    // message was just answered.
                    root.threadView()?.scrollToEnd();
                }
                onReplyCancelled: root.cancelReply()
            }
        }
    }

    Loader {
        id: help

        // Laid over the panel rather than squeezed into it, so asking what a
        // key does does not move what the key would act on.
        anchors.fill: parent

        active: root.helpOpen
        visible: active

        sourceComponent: HelpSheet {
            onCancelled: root.helpOpen = false
        }
    }

    Component {
        id: reactions

        ReactionPicker {
            message: root.selectedMessage ?? ({
                    id: "",
                    reactions: []
                })

            onPicked: (emoji, remove) => root.applyReaction(emoji, remove)
            onMoreRequested: root.choosingEmoji = true
            onCancelled: root.reactingToId = ""
        }
    }

    Component {
        id: emojis

        EmojiPicker {
            reacting: root.reactingToId !== ""

            onPicked: emoji => root.useEmoji(emoji)
            onCancelled: root.choosingEmoji = false
        }
    }
}
