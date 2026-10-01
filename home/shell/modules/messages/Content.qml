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
// walk it, enter opens what is under the cursor. It has no modes.
//
// A thread is always in one of two modes, the way vim is. In Insert the reply
// box has the keyboard, letters type, and the only panel keys are the ones
// with ctrl on them. In Normal the panel has the keyboard and every letter is
// a command on the message under the cursor: j and k walk it, y, o, e, a and
// d d act on it, i goes back to typing. A key Normal does not bind is
// swallowed, never typed. Esc goes from Insert to Normal, and from Normal back
// to the list.
//
// The two are kept apart because a single mode that let some letters act on a
// message and others type turned a message starting with `a` into a reply.
//
// Everything the keys reach, the pointer reaches too: a click on a bubble is
// Normal with the cursor on it, a click on the reply box is Insert, the
// header's arrow goes back to the list, and a reaction is sent from the button
// beside the bubble or taken back by clicking its own chip. Hover only shows
// that button. It never moves the cursor.
//
// Nothing says which mode is up beyond the reply box's own focus styling, and
// the panel does not print what any of the keys are. `?`, ctrl+/ in Insert, or
// the header's last button show the sheet that does.
Item {
    id: root

    required property ScreenState screenState

    readonly property int padding: Tokens.padding.large

    readonly property int rowHeight: 56
    readonly property int avatarSize: 36

    readonly property bool threadOpen: Messages.openConversationId !== ""
    readonly property bool busy: !Messages.ready && !Messages.failure

    // The open thread's mode, "insert" or "normal". Means nothing while the
    // list is up. See the top of this file.
    property string mode: "insert"

    // A thread Google will not take a message for, which has nothing to type
    // into and so no Insert mode.
    readonly property bool threadReadOnly: Messages.currentConversation?.readOnly ?? false

    // The open thread's own row from the list, or a stand-in for the instant
    // before the list has caught up with the thread being open.
    readonly property var headerConversation: Messages.currentConversation ?? ({
            name: qsTr("Thread"),
            group: false,
            avatarPath: "",
            avatarColour: "",
            avatarPeople: []
        })

    // The message under the thread's own cursor, or null when it is nowhere,
    // which is always the case in Insert mode.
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
    // into it, and the send names the message it answers. The next thing to
    // happen is typing, so the thread goes to Insert.
    //
    // RCS only. Google carries a reply on an RCS thread and nothing on an SMS
    // one, where the same send would arrive as a plain message with nothing to
    // say what it was about.
    function startReply(message: var): void {
        if (!canType())
            return;
        if ((Messages.currentConversation?.kind ?? "") !== "RCS") {
            Messages.threadFailure = qsTr("Replies need RCS; this thread is SMS");
            return;
        }
        Messages.threadFailure = "";
        replyingToId = message.id;
        setMode("insert");
    }

    // Drop the reply and leave the keyboard where it is. Esc in Normal and
    // the quote's own button are the two ways here, and neither is asking to
    // type.
    function cancelReply(): void {
        replyingToId = "";
    }

    // Whether Insert mode is open to this thread, saying why on the state line
    // when it is not.
    function canType(): bool {
        if (!threadReadOnly)
            return true;
        Messages.threadFailure = qsTr("This thread can't be replied to");
        return false;
    }

    // Change the thread's mode and put the keyboard where the new mode wants
    // it. The pointer clicking into the reply box sets `mode` directly
    // instead, because the keyboard is already where it clicked.
    function setMode(next: string): void {
        mode = next;
        focusByMode();
    }

    // Insert gives the keyboard to the reply box, Normal and the list keep it
    // on the panel. Called whenever something may have moved it: a mode
    // change, a thread opening, the reply box loading, a picker closing.
    //
    // Normal takes it back from the reply box on purpose: a box left with the
    // keyboard would type the letters that are meant as commands.
    function focusByMode(): void {
        if (pickerOpen)
            return;
        if (threadOpen && mode === "insert")
            composerBox()?.focusTyping();
        else
            forceActiveFocus();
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

    // Hand one keypress to whichever view is up. A picker takes the keyboard
    // for as long as it is up, so its own keys never arrive here.
    function handleKey(event: var): void {
        // The sheet of keys is read and then dismissed; nothing is done while
        // it is up.
        if (helpOpen) {
            event.accepted = true;
            helpOpen = false;
            return;
        }
        if (!threadOpen)
            handleListKey(event);
        else if (mode === "insert")
            handleInsertKey(event);
        else
            handleNormalKey(event);
    }

    // The reply box has the keyboard and offers every key here before acting
    // on it, so a key this leaves unaccepted is one that types. The ones taken
    // here carry ctrl, or are the few a text box has no use for.
    //
    // ctrl+j, ctrl+k and ctrl+b are swallowed: they were the old way of moving
    // around a thread, and Qt binds ctrl+k inside a text field to deleting
    // the rest of the line.
    function handleInsertKey(event: var): void {
        const view = threadView();
        const control = (event.modifiers & Qt.ControlModifier) !== 0;
        event.accepted = true;
        if (event.key === Qt.Key_Escape)
            enterNormalAtNewest();
        else if (control && event.key === Qt.Key_D)
            view?.scrollViewBy(0.5);
        else if (control && event.key === Qt.Key_U)
            view?.scrollViewBy(-0.5);
        else if (event.key === Qt.Key_PageDown)
            view?.scrollViewBy(1);
        else if (event.key === Qt.Key_PageUp)
            view?.scrollViewBy(-1);
        else if (control && event.key === Qt.Key_E)
            choosingEmoji = true;
        else if (control && event.key === Qt.Key_O)
            composerBox()?.toggleAttachment();
        else if (control && event.key === Qt.Key_Slash)
            helpOpen = true;
        else if (control && (event.key === Qt.Key_J || event.key === Qt.Key_K || event.key === Qt.Key_B))
            return;
        else
            event.accepted = false;
    }

    // The panel has the keyboard and takes every key, so a letter Normal does
    // not bind does nothing rather than reaching the reply box.
    function handleNormalKey(event: var): void {
        const view = threadView();
        const message = selectedMessage;
        const control = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const modifierOnly = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(event.key);
        event.accepted = true;
        // Anything but a second `d` takes the delete back off. A modifier
        // pressed on its own is not a key yet, so it leaves the delete armed.
        if (!modifierOnly && (control || event.key !== Qt.Key_D))
            deleteArmedId = "";

        if (event.key === Qt.Key_Escape) {
            // A reply being written is the one thing Esc undoes before
            // leaving, and it stays in Normal to do it.
            if (replyingToId)
                cancelReply();
            else
                Messages.closeConversation();
        } else if (control && event.key === Qt.Key_D) {
            view?.scrollBy(0.5);
        } else if (control && event.key === Qt.Key_U) {
            view?.scrollBy(-0.5);
        } else if ((control && event.key === Qt.Key_F) || event.key === Qt.Key_PageDown) {
            view?.scrollBy(1);
        } else if ((control && event.key === Qt.Key_B) || event.key === Qt.Key_PageUp) {
            view?.scrollBy(-1);
        } else if (control && event.key === Qt.Key_Slash) {
            helpOpen = true;
        } else if (control) {
            return;
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            view?.moveSelection(1);
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            view?.moveSelection(-1);
        } else if (event.key === Qt.Key_G && shift) {
            view?.selectNewest();
        } else if (event.key === Qt.Key_G) {
            view?.selectOldest();
        } else if (event.key === Qt.Key_I) {
            if (canType())
                setMode("insert");
        } else if (event.key === Qt.Key_Q) {
            Messages.closeConversation();
        } else if (event.key === Qt.Key_R && shift) {
            Messages.reauth();
        } else if (event.key === Qt.Key_R) {
            Messages.refreshThread();
        } else if (event.key === Qt.Key_Question) {
            helpOpen = true;
        } else if (message) {
            handleMessageKey(event, message);
        }
    }

    // The keys that act on the message under the cursor.
    function handleMessageKey(event: var, message: var): void {
        if (event.key === Qt.Key_Y)
            copyMessage(message);
        else if (event.key === Qt.Key_O || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            openAttachment(message, 0);
        else if (event.key === Qt.Key_E)
            reactingToId = message.id;
        else if (event.key === Qt.Key_A)
            startReply(message);
        else if (event.key === Qt.Key_D)
            armOrDelete(message);
    }

    // Esc out of typing. The cursor starts on the newest message every time
    // rather than where it last was: the newest is the one next to the box
    // that was just being typed into.
    function enterNormalAtNewest(): void {
        setMode("normal");
        threadView()?.selectNewest();
    }

    // A click on a bubble, from either mode. The cursor goes on first, so
    // Normal does not start it on the newest message and jump the view there
    // on the way.
    function selectClicked(index: int): void {
        threadView()?.selectMessage(index, 0);
        setMode("normal");
    }

    function handleListKey(event: var): void {
        const list = threads.item as ConversationList;
        if (event.key === Qt.Key_Escape) {
            event.accepted = true;
            close();
            return;
        }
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
    // says nothing: the file as Google sent it, which for a converted photo is
    // the HEIC rather than the JPEG drawn from it.
    function copyMessage(message: var): void {
        Quickshell.clipboardText = message.text || (message.media ?? []).map(media => media.original || media.path).filter(path => path).join("\n");
    }

    // Open one of a message's attachments in whatever handles the file,
    // downloading it first if the daemon has not needed to yet. The original
    // of a converted photo, since that is the file Google sent. A thumbnail is
    // not the file, so one drawn as a thumbnail is asked for too.
    function openAttachment(message: var, index: int): void {
        const media = (message.media ?? [])[index];
        if (!media)
            return;
        const file = media.state === "ready" ? (media.original || media.path) : "";
        if (file) {
            Quickshell.execDetached(["xdg-open", file]);
            return;
        }
        Messages.fetchMedia(message.id, index, path => Quickshell.execDetached(["xdg-open", path]));
    }

    // A click on an attachment's chip. A photo is fetched and then drawn in
    // its bubble, so there is nothing more to do; anything else is opened, the
    // way `o` opens it.
    function clickAttachment(messageIndex: int, index: int): void {
        const message = Messages.messages[messageIndex];
        const media = (message?.media ?? [])[index];
        if (!media)
            return;
        if (media.kind === "image")
            Messages.fetchMedia(message.id, index, null);
        else
            openAttachment(message, index);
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

    // The pointer's way to the reaction picker, from either mode. The cursor
    // stays where it is: the picker names its message by id, and sits over
    // the mode rather than replacing it.
    function reactToMessage(index: int): void {
        const message = Messages.messages[index];
        if (!message)
            return;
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

    // A thread opened, closed, or was replaced under the panel by one a
    // notification asked for. All three are the same thing here: whatever was
    // up over the last thread comes down, the message being answered is the
    // one the new thread's draft was left answering, and the thread starts in
    // Insert, because opening a thread is mostly done to answer it. A
    // read-only one has nothing to type into and starts in Normal.
    function threadChanged(): void {
        reactingToId = "";
        choosingEmoji = false;
        helpOpen = false;
        deleteArmedId = "";
        replyingToId = Messages.draftFor(Messages.openConversationId).replyTo;
        threadView()?.clearSelection();
        setMode(threadReadOnly ? "normal" : "insert");
    }

    focus: true

    // Only the keys sent here, while the panel itself has the keyboard. The
    // reply box and the pickers pass on the keys they do not take, and those
    // must not come back round as Normal-mode commands.
    Keys.onPressed: event => {
        if (root.activeFocus)
            root.handleKey(event);
    }

    // A panel that is up is a panel being typed at. In a thread the composer
    // takes the keyboard from here once it loads, if the thread is in Insert.
    Component.onCompleted: forceActiveFocus()

    // Leaving Insert, or never having been in it, needs nothing more. Coming
    // into it takes the cursor away, since Insert has none.
    onModeChanged: {
        deleteArmedId = "";
        if (mode === "insert")
            threadView()?.clearSelection();
    }

    // The list can catch up with an open thread after it opened in Insert,
    // and only then say the thread takes no messages.
    onThreadReadOnlyChanged: {
        if (threadOpen && threadReadOnly && mode === "insert")
            setMode("normal");
    }

    // The message being answered is the panel's half of the thread's draft.
    // Every change to it happens while its own thread is open, so the thread
    // it is kept under is always the open one.
    onReplyingToIdChanged: Messages.setDraft(Messages.openConversationId, {
        replyTo: replyingToId
    })

    // A picker had the keyboard. It goes back to the mode the picker was
    // opened over.
    onPickerOpenChanged: {
        if (!pickerOpen)
            focusByMode();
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
                cursorShown: root.mode === "normal"

                onMessageClicked: index => root.selectClicked(index)
                onReactRequested: index => root.reactToMessage(index)
                onReactionClicked: (index, emoji) => root.toggleReaction(index, emoji)
                onAttachmentClicked: (index, attachment) => root.clickAttachment(index, attachment)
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

            onLoaded: root.focusByMode()

            sourceComponent: Composer {
                replyingTo: root.replyingTo

                onPanelKeyPressed: event => root.handleKey(event)
                // A click into the box. The keyboard is already where the
                // click put it, so only the mode changes.
                onFocusTaken: root.mode = "insert"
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

    // A thread is opened and closed on the service rather than here, and a
    // notification can replace one thread with another without the panel
    // being asked at all.
    Connections {
        function onOpenConversationIdChanged(): void {
            root.threadChanged();
        }

        target: Messages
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
            // By id rather than the message under the cursor: the pointer
            // opens this from Insert, where there is no cursor.
            message: Messages.messageById(root.reactingToId) ?? ({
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
