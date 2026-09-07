pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The reply box: a message field that holds the keyboard for as long as a
// thread is open, and above it a path field while a file is being attached and
// a quote of the message being answered.
ColumnLayout {
    id: root

    // Whether the path field is up. The field stays alive either way -- one
    // kept around invisibly costs nothing, and a Loader would take the
    // keyboard away at the wrong moment.
    property bool attaching: false

    // The message being answered, or null for a reply box that answers
    // nothing. The panel owns which one it is; this draws it.
    property var replyingTo: null

    readonly property string replyTo: replyingTo?.id ?? ""

    readonly property string attachmentPath: attaching ? path.text.trim() : ""
    readonly property bool empty: message.text.trim().length === 0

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

    function focusMessage(): void {
        message.forceActiveFocus();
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
        message.insert(message.cursorPosition, emoji);
        focusMessage();
    }

    // Sending is a round trip, and the sent message comes back as an event, so
    // the box is cleared here rather than waiting for the echo.
    function sendCurrent(): void {
        const text = message.text.trim();
        const attachment = attachmentPath;
        if (!text && !attachment)
            return;
        Messages.send(text, attachment, replyTo);
        message.clear();
        path.clear();
        attaching = false;
        sent();
    }

    spacing: Tokens.spacing.small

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

    StyledTextField {
        id: path

        Layout.fillWidth: true

        visible: root.attaching
        type: StyledTextField.Filled
        placeholderText: qsTr("File to send, e.g. ~/Pictures/cat.jpg")
        enabled: root.canSend

        onAccepted: root.sendCurrent()

        Keys.onPressed: event => root.panelKeyPressed(event)
    }

    StyledTextField {
        id: message

        Layout.fillWidth: true

        type: StyledTextField.Filled
        placeholderText: qsTr("Message")
        enabled: root.canSend

        // A thread that has just opened is a thread about to be replied to.
        // The box only exists while one is open, so loading is that moment.
        Component.onCompleted: forceActiveFocus()

        onAccepted: root.sendCurrent()

        Keys.onPressed: event => root.panelKeyPressed(event)
    }
}
