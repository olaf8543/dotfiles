pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The reply box: a message field that holds the keyboard while the thread is
// in Insert mode, and above it a path field while a file is being attached, a
// picture pasted in from the clipboard, and a quote of the message being
// answered.
//
// Nothing typed here is lost by leaving: every change is kept in the thread's
// draft, which outlives both this box and the panel. See `draftsById` in
// services/Messages.qml.
ColumnLayout {
    id: root

    // Whether the path field is up. The field stays alive either way -- one
    // kept around invisibly costs nothing, and a Loader would take the
    // keyboard away at the wrong moment.
    property bool attaching: false

    // Whether the box is being filled from a draft rather than typed into.
    // Putting the text in is what saves a draft, and a load puts the text in,
    // so a save from inside a load writes the picture of the thread being left
    // under the id of the thread being opened.
    property bool restoring: false

    // The message being answered, or null for a reply box that answers
    // nothing. The panel owns which one it is; this draws it.
    property var replyingTo: null

    // The picture pasted into the box, as the file it was written out to, and
    // "" when nothing was. Only the panel's own pastes land here: a file named
    // in the path field is sent from where it already is.
    property string attachment: ""

    // The thread being typed into. A binding rather than the id this box
    // loaded with, because a notification can open another thread over this
    // one without the box being rebuilt.
    readonly property string conversationId: Messages.openConversationId

    readonly property string replyTo: replyingTo?.id ?? ""

    // The file this send will carry. A path being typed wins over a pasted
    // picture, since it is the more recent of the two answers to the same
    // question; Google takes one file per message either way.
    readonly property string attachmentPath: (attaching ? path.text.trim() : "") || attachment

    readonly property bool empty: message.empty

    // How big the pasted picture is drawn beside the message it will go with.
    // Enough to tell one screenshot from another, not enough to push the reply
    // box down the panel.
    readonly property int thumbnailSize: 40

    // A thread Google will not take a message for. Neither box accepts typing
    // in one, so an attachment cannot be aimed at it either.
    readonly property bool canSend: !(Messages.currentConversation?.readOnly ?? false)

    // A key the panel owns rather than the box. Qt binds some of them inside a
    // text field -- ctrl+k deletes to the end of the line -- so the panel has
    // to be offered every key before the field acts on it, which is what the
    // default `Keys.BeforeItem` priority does.
    signal panelKeyPressed(event: var)

    // A message has gone, so the panel can stop replying to whatever it was
    // about.
    signal sent

    // The quote's own way out, for a reply thought better of with the pointer.
    signal replyCancelled

    // One of the two fields has the keyboard. A click is the only way that
    // happens outside Insert mode, and a click on the box means typing, so
    // the panel goes to Insert on it. The panel handing the keyboard over
    // raises it too, which is harmless: the mode is already Insert.
    signal focusTaken

    function focusMessage(): void {
        message.forceActiveFocus();
    }

    // Give the keyboard to whichever field the typing goes into: the path
    // while one is being typed, the message otherwise.
    function focusTyping(): void {
        if (attaching)
            path.forceActiveFocus();
        else
            focusMessage();
    }

    // Show or hide the path field, and put the keyboard where the typing is
    // about to happen.
    function toggleAttachment(): void {
        attaching = !attaching;
        if (attaching)
            path.forceActiveFocus();
        else
            focusMessage();
    }

    function insertEmoji(emoji: string): void {
        message.insertText(emoji);
        focusMessage();
    }

    // Fill the box from the thread's draft, which is how a message half typed
    // before walking away comes back.
    function loadDraft(): void {
        const draft = Messages.draftFor(conversationId);
        restoring = true;
        message.text = draft.text;
        message.moveCursorToEnd();
        attachment = draft.attachment;
        // The path field is a way of typing one file in rather than something
        // to come back to, so it starts shut whatever the draft holds.
        path.clear();
        attaching = false;
        restoring = false;
    }

    function saveDraft(): void {
        if (restoring)
            return;
        Messages.setDraft(conversationId, {
            text: message.text,
            attachment: attachment
        });
    }

    // What ctrl+v means here, which the clipboard decides: a picture on it is
    // written out and attached, and anything else is pasted as the text it is.
    function pasteFromClipboard(): void {
        clipboard.save(file => {
            if (file)
                root.attachPicture(file);
            else
                message.pasteText();
        });
    }

    function attachPicture(file: string): void {
        attaching = false;
        path.clear();
        attachment = file;
        saveDraft();
        focusMessage();
    }

    // Take the picture off the message. The file is left where it is rather
    // than deleted: ClipboardImage sweeps the directory it wrote it to, and a
    // send that has just gone out is still reading from it.
    function discardAttachment(): void {
        attachment = "";
        saveDraft();
        focusMessage();
    }

    // Sending is a round trip, and the sent message comes back as an event, so
    // the box is cleared here rather than waiting for the echo.
    //
    // A box holding both a picture and words sends two messages, the picture
    // first. Google takes one message carrying both, but draws it as a single
    // bubble with the words under the picture as its caption; two bubbles are
    // what was typed. The daemon answers one request at a time in the order
    // they arrive, so the picture is the one that lands first.
    function sendCurrent(): void {
        const text = message.text.trim();
        const file = attachmentPath;
        if (!text && !file)
            return;
        if (text && file) {
            // The quote goes on the picture, the first of the two, so the
            // thread reads as an answer that opens with what it answers.
            Messages.send("", file, replyTo);
            Messages.send(text, "", "");
        } else {
            Messages.send(text, file, replyTo);
        }
        message.clear();
        path.clear();
        attaching = false;
        attachment = "";
        Messages.clearDraft(conversationId);
        sent();
    }

    spacing: Tokens.spacing.small

    Component.onCompleted: loadDraft()

    // The thread was replaced under the box by a notification. What is in it
    // belongs to the thread that has just left -- every keystroke was kept as
    // it was typed -- so the box takes up the new thread's draft instead.
    onConversationIdChanged: loadDraft()

    // What is being answered, above the boxes rather than inside them: the
    // reply is typed into the same field as any other message, and this is the
    // only thing that says it will not arrive as one.
    StyledRect {
        Layout.fillWidth: true

        visible: root.replyTo !== ""
        implicitHeight: quote.implicitHeight + Tokens.padding.small * 2
        color: Colours.palette.m3surfaceContainerHigh
        radius: Tokens.rounding.small

        RowLayout {
            id: quote

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.extraSmall

            spacing: Tokens.spacing.small

            // The bar down the side of a quotation, which is what says the two
            // lines beside it are someone else's words rather than a heading.
            StyledRect {
                Layout.fillHeight: true

                implicitWidth: Tokens.spacing.extraSmall
                implicitHeight: quotedText.implicitHeight
                color: Colours.palette.m3primary
                radius: Tokens.rounding.full
            }

            ColumnLayout {
                Layout.fillWidth: true

                spacing: 0

                StyledText {
                    Layout.fillWidth: true

                    text: root.replyingTo?.outgoing ? qsTr("Replying to yourself") : qsTr("Replying to %1").arg(root.replyingTo?.sender || Messages.currentConversation?.name || qsTr("them"))
                    font: Tokens.font.label.small
                    color: Colours.palette.m3primary
                    elide: Text.ElideRight
                }

                StyledText {
                    id: quotedText

                    Layout.fillWidth: true

                    text: Messages.messageSummary(root.replyingTo)
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }
            }

            IconButton {
                icon: "close"
                type: IconButton.Text
                onClicked: root.replyCancelled()
            }
        }
    }

    // The pasted picture, drawn rather than named: the file it was written to
    // is a timestamp in a cache directory and says nothing about what is in
    // it.
    StyledRect {
        Layout.fillWidth: true

        visible: root.attachment !== ""
        implicitHeight: attached.implicitHeight + Tokens.padding.small * 2
        color: Colours.palette.m3surfaceContainerHigh
        radius: Tokens.rounding.small

        RowLayout {
            id: attached

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.extraSmall

            spacing: Tokens.spacing.small

            StyledClippingRect {
                implicitWidth: root.thumbnailSize
                implicitHeight: root.thumbnailSize

                color: Colours.palette.m3surfaceContainerHighest
                radius: Tokens.rounding.small

                Image {
                    id: preview

                    anchors.fill: parent

                    source: root.attachment ? `file://${root.attachment}` : ""
                    sourceSize.width: root.thumbnailSize * 2
                    sourceSize.height: root.thumbnailSize * 2
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }

                // A picture Qt cannot read, which is a picture the phone will
                // not take either.
                MaterialIcon {
                    anchors.centerIn: parent

                    visible: preview.status !== Image.Ready
                    text: "broken_image"
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledText {
                Layout.fillWidth: true

                text: qsTr("Pasted picture")
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            IconButton {
                icon: "close"
                type: IconButton.Text
                onClicked: root.discardAttachment()
            }
        }
    }

    StyledTextField {
        id: path

        Layout.fillWidth: true

        visible: root.attaching
        type: StyledTextField.Filled
        placeholderText: qsTr("File to send, e.g. ~/Pictures/cat.jpg")
        enabled: root.canSend

        onAccepted: root.sendCurrent()
        onActiveFocusChanged: if (activeFocus)
            root.focusTaken()

        Keys.onPressed: event => root.panelKeyPressed(event)
    }

    MessageField {
        id: message

        Layout.fillWidth: true

        placeholderText: qsTr("Message")
        enabled: root.canSend

        // No focus of its own on loading: the panel gives it the keyboard if
        // the thread opens in Insert, and a read-only one opens in Normal.
        onTextChanged: root.saveDraft()
        onAccepted: root.sendCurrent()
        onPasteRequested: root.pasteFromClipboard()
        onKeyPressed: event => root.panelKeyPressed(event)
        onFocusTaken: root.focusTaken()
    }

    ClipboardImage {
        id: clipboard
    }
}
