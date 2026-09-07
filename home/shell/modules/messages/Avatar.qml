pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// A thread's picture: the contact photo the daemon has cached, or a monogram in
// the colour Google gives the thread when there is no photo to show.
StyledClippingRect {
    id: root

    // Shape: {name, group, avatarPath, avatarColour}
    required property var conversation

    readonly property bool hasPhoto: photo.status === Image.Ready

    // Google's own monogram colour if it gave one, so the same thread is the
    // same colour here as it is on the phone.
    readonly property color monogramColour: conversation.avatarColour || Colours.palette.m3secondaryContainer

    // Up to two initials, and nothing at all for a thread named after a phone
    // number, which has no initials worth drawing.
    readonly property string initials: {
        const words = `${conversation.name}`.split(/[\s,]+/).filter(word => root.startsWithLetter(word));
        return words.slice(0, 2).map(word => word[0].toUpperCase()).join("");
    }

    // Whether a word is worth an initial. A letter is a character that has
    // cases, which covers the alphabets a phone number is not written in.
    function startsWithLetter(word: string): bool {
        const first = word.charAt(0);
        return first.toLowerCase() !== first.toUpperCase();
    }

    implicitWidth: implicitHeight
    radius: Tokens.rounding.full
    color: hasPhoto ? "transparent" : monogramColour

    MaterialIcon {
        anchors.centerIn: parent

        visible: !root.hasPhoto && !root.initials
        text: root.conversation.group ? "group" : "person"
        fontStyle: Tokens.font.icon.small
        color: Colours.on(root.monogramColour)
    }

    StyledText {
        anchors.centerIn: parent

        visible: !root.hasPhoto && root.initials
        text: root.initials
        font: Tokens.font.label.medium
        color: Colours.on(root.monogramColour)
    }

    Image {
        id: photo

        anchors.fill: parent

        // A path that has just been cached is a new file, so nothing is gained
        // by holding the old one in Qt's cache.
        cache: false
        asynchronous: true
        source: root.conversation.avatarPath ? Qt.resolvedUrl(root.conversation.avatarPath) : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: {
            const size = root.implicitHeight * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1);
            return Qt.size(size, size);
        }
    }
}
