pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// One message, as a bubble against the side it came from: what was said, what
// came attached to it, and what anyone reacted with.
//
// The pointer clicks the bubble to put the panel's cursor on it, clicks a chip
// to take that reaction back or send it, and reaches the reaction picker
// through the button beside the bubble. Each of those is raised to the panel,
// which owns the actions.
Item {
    id: root

    // Shape: {id, conversationId, text, timestamp, outgoing, sender, status,
    //         replyTo, media, reactions}
    required property var message

    // Whether the panel's message cursor is on this one.
    required property bool selected

    // Whether the pointer is on the bubble or on the button beside it. Both
    // count, or the button would vanish on the way to it -- and their hit
    // areas touch, so there is no gap between them to fall into.
    //
    // Asked of two mouse areas rather than of a `HoverHandler` over the row: a
    // handler is not told the pointer has left when it leaves the panel's
    // input region altogether, and leaves the button behind on whichever
    // bubble it was last on.
    readonly property bool hovered: touch.containsMouse || reactButton.hovered

    // How much of the thread's width one bubble may take before its text
    // wraps.
    readonly property real maxTextWidth: width * 0.75 - Tokens.padding.medium * 2

    // How tall an inline photo may be drawn, so one picture cannot take the
    // whole view.
    readonly property int maxImageHeight: 320

    // Who said it, on the incoming side of a group thread where the name is
    // not already in the header.
    readonly property bool showSender: !message.outgoing && (Messages.currentConversation?.group ?? false)

    readonly property string sendState: Messages.sendState(message)
    readonly property bool sendFailed: sendState === "failed"

    // The attachment drawn in the bubble: the first image whose file has
    // arrived. Everything else is listed by name instead, including an image
    // still being downloaded.
    readonly property var shownImage: (message.media ?? []).find(media => media.kind === "image" && media.path) ?? null
    readonly property var namedAttachments: (message.media ?? []).filter(media => media.id !== root.shownImage?.id)

    readonly property var reactions: message.reactions ?? []

    // The message this one answers, and the message itself when the panel is
    // holding it. Google sends the id alone, so a reply to something older
    // than the messages fetched is quoted as an earlier message rather than by
    // what it said.
    readonly property string repliedToId: message.replyTo ?? ""
    readonly property var repliedTo: repliedToId ? Messages.messageById(repliedToId) : null

    // The shape of the box a photo is drawn in, from the dimensions Google
    // reported with the message. A photo it reported nothing about gets a
    // plain landscape box and is fitted inside it.
    //
    // Deliberately not taken from the loaded file: a row that changed height
    // when its image finished loading would leave the list's own geometry
    // behind -- the list then scrolls past its last message into blank space,
    // because a delegate that grew off screen is not one it re-measures.
    readonly property real imageAspect: (shownImage?.width ?? 0) > 0 && (shownImage?.height ?? 0) > 0 ? shownImage.width / shownImage.height : 4 / 3

    // Never wider than the bubble, never taller than one picture's share of
    // the view, and never upscaled past what Google sent.
    readonly property real imageWidth: Math.min(maxTextWidth, shownImage?.width || maxTextWidth, maxImageHeight * imageAspect)
    readonly property real imageHeight: imageWidth / imageAspect

    // The time, and what an outgoing message is still doing if it is not
    // simply sent. Delivered and read are ticks rather than words, because
    // they are the two states that are on most messages most of the time.
    readonly property string footerText: {
        const time = Messages.timeLabel(message.timestamp);
        if (sendState === "failed")
            return qsTr("failed · %1").arg(time);
        if (sendState === "sending")
            return qsTr("sending · %1").arg(time);
        return time;
    }

    readonly property string sendStateIcon: Messages.sendStateIcon(sendState)

    // The bubble is as wide as its widest line, capped, and every line is then
    // given that width so the timestamp can sit against the far edge of it.
    readonly property real contentWidth: Math.max(Math.min(text.implicitWidth, maxTextWidth), root.shownImage ? root.imageWidth : 0, attachments.implicitWidth, sender.visible ? sender.implicitWidth : 0, quote.visible ? quote.implicitWidth : 0, footer.implicitWidth)

    signal clicked
    signal reactRequested
    signal reactionClicked(emoji: string)

    implicitHeight: stack.implicitHeight

    Column {
        id: stack

        anchors.right: root.message.outgoing ? parent.right : undefined
        anchors.left: root.message.outgoing ? undefined : parent.left

        spacing: Tokens.spacing.extraSmall

        StyledRect {
            id: bubble

            implicitWidth: root.contentWidth + Tokens.padding.medium * 2
            implicitHeight: body.implicitHeight + Tokens.padding.small * 2

            color: root.message.outgoing ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHigh
            radius: Tokens.rounding.large
            border.width: root.selected ? 2 : 0
            border.color: Colours.palette.m3primary

            StateLayer {
                id: touch

                radius: bubble.radius
                onClicked: root.clicked()
            }

            Column {
                id: body

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall

                // What this message answers, above what it says.
                Row {
                    id: quote

                    visible: root.repliedToId !== ""
                    spacing: Tokens.spacing.extraSmall

                    // The bar down the side of a quotation, which is what says
                    // the lines beside it are another message rather than the
                    // start of this one.
                    StyledRect {
                        implicitWidth: 2
                        implicitHeight: quotedLines.implicitHeight
                        color: Colours.palette.m3primary
                        radius: Tokens.rounding.full
                    }

                    Column {
                        id: quotedLines

                        spacing: 0

                        StyledText {
                            width: Math.min(implicitWidth, root.maxTextWidth)
                            visible: root.repliedTo !== null
                            text: root.repliedTo?.outgoing ? qsTr("You") : (root.repliedTo?.sender ?? "")
                            font: Tokens.font.label.small
                            color: Colours.palette.m3primary
                            elide: Text.ElideRight
                        }

                        StyledText {
                            width: Math.min(implicitWidth, root.maxTextWidth)
                            text: Messages.messageSummary(root.repliedTo)
                            font: Tokens.font.body.small
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }
                }

                StyledText {
                    id: sender

                    width: root.contentWidth
                    visible: root.showSender
                    text: root.message.sender
                    font: Tokens.font.label.small
                    color: Colours.palette.m3primary
                    elide: Text.ElideRight
                }

                StyledClippingRect {
                    id: picture

                    implicitWidth: root.imageWidth
                    implicitHeight: root.imageHeight
                    visible: root.shownImage !== null
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainer

                    Image {
                        id: photo

                        anchors.fill: parent

                        // A downloaded file is written once and named after its
                        // own bytes, so nothing is gained by holding an old one
                        // in Qt's cache.
                        cache: false
                        asynchronous: true
                        source: root.shownImage?.path ? Qt.resolvedUrl(root.shownImage.path) : ""
                        fillMode: Image.PreserveAspectFit

                        // Decoded no larger than the widest a bubble can be.
                        // Bound to the thread's width rather than to this
                        // item's, which this then sizes from.
                        sourceSize.width: Math.round(root.maxTextWidth * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1))
                    }
                }

                Column {
                    id: attachments

                    spacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: root.namedAttachments

                        // One attachment the panel does not draw: a video, a
                        // file, or an image whose download has not landed.
                        // `o` on the selected message opens it.
                        Row {
                            id: attachment

                            required property var modelData

                            spacing: Tokens.spacing.extraSmall

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter

                                text: Messages.mediaIcon(attachment.modelData)
                                fontStyle: Tokens.font.icon.small
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter

                                width: Math.min(implicitWidth, root.maxTextWidth)
                                text: Messages.mediaLabel(attachment.modelData)
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSurfaceVariant
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                StyledText {
                    id: text

                    width: root.contentWidth
                    visible: root.message.text.length > 0
                    text: root.message.text
                    font: Tokens.font.body.medium
                    color: root.message.outgoing ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                    wrapMode: Text.Wrap
                }

                Row {
                    id: footer

                    width: root.contentWidth
                    // Laid out from the far edge of the bubble, so the tick
                    // sits outside the time the way every other messenger
                    // draws it.
                    layoutDirection: root.message.outgoing ? Qt.RightToLeft : Qt.LeftToRight
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: footerLabel.verticalCenter

                        visible: root.sendStateIcon !== ""
                        text: root.sendStateIcon
                        fontStyle: Tokens.font.icon.small
                        // A read receipt is worth picking out; a delivery is
                        // the unremarkable case and stays with the time.
                        color: root.sendState === "read" ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        id: footerLabel

                        text: root.footerText
                        font: Tokens.font.label.small
                        color: root.sendFailed ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        Row {
            id: reactionChips

            anchors.right: root.message.outgoing ? parent.right : undefined

            visible: root.reactions.length > 0
            spacing: Tokens.spacing.extraSmall

            Repeater {
                model: root.reactions

                // One emoji on the message, and how many people sent it. The
                // account's own is filled in, so `e` says what it would take
                // back.
                StyledRect {
                    id: chip

                    required property var modelData

                    implicitWidth: chipText.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: chipText.implicitHeight + Tokens.padding.extraSmall

                    color: chip.modelData.mine ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHigh
                    radius: Tokens.rounding.full

                    StateLayer {
                        radius: chip.radius
                        onClicked: root.reactionClicked(chip.modelData.emoji)
                    }

                    StyledText {
                        id: chipText

                        anchors.centerIn: parent

                        text: chip.modelData.count > 1 ? `${chip.modelData.emoji} ${chip.modelData.count}` : chip.modelData.emoji
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurface
                    }
                }
            }
        }
    }

    IconButton {
        id: reactButton

        // The pointer's way to a reaction, in the free quarter beside the
        // bubble.
        //
        // Outside the column on purpose: a button that appears inside it would
        // change this row's height under the pointer, and a delegate that
        // changes height drags the whole list's geometry along with it.
        anchors.top: stack.top
        anchors.left: root.message.outgoing ? undefined : stack.right
        anchors.right: root.message.outgoing ? stack.left : undefined

        // Only under the pointer or the panel's cursor: a button beside every
        // bubble in the thread would be all anyone saw.
        visible: root.hovered || root.selected
        icon: "add_reaction"
        type: IconButton.Text
        font: Tokens.font.icon.small
        onClicked: root.reactRequested()
    }
}
