pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// A thread's picture: the contact photo the daemon has cached, a pile of the
// people in a group Google has no picture of, or a monogram in the colour
// Google gives the thread when there is nothing to draw.
Item {
    id: root

    // Shape: {name, group, avatarPath, avatarColour, avatarPeople}
    required property var conversation

    // How many faces a pile holds. Three fit inside a row's circle at a size
    // their photos can still be told apart at; a fourth cannot.
    //
    // Keep in sync with: groupFaces in ign/gmessagesd/avatars.go, which sends
    // this many.
    readonly property int faceLimit: 3

    // The people a group is drawn as, and nothing for a thread that has its own
    // picture. A pile is only worth drawing when a photo is in it: initials in
    // circles a third of the size say less than the thread's own monogram does.
    readonly property var people: {
        const people = conversation.avatarPeople ?? [];
        if (people.length < 2 || !people.some(person => person.avatarPath))
            return [];
        return people.slice(0, faceLimit);
    }

    // Google's own monogram colour if it gave one, so the same thread is the
    // same colour here as it is on the phone.
    readonly property color monogramColour: conversation.avatarColour || Colours.palette.m3secondaryContainer

    // How much of the whole circle a pair of faces overlap by, the way the
    // phone draws them: enough to say which is in front, not enough to notice
    // unless you look.
    readonly property real faceOverlap: 0.04

    // The size of one face, as a fraction of the whole circle.
    //
    // Three sit edge to edge, so each is half the width. A pair sits in
    // opposite corners instead, where faces of size s overlap by
    // s - (1 - s) * sqrt(2), and the size that overlaps by faceOverlap follows
    // from that.
    function faceSize(): real {
        if (people.length === 2)
            return (Math.SQRT2 + faceOverlap) / (1 + Math.SQRT2);
        return 0.5;
    }

    // Where one face's middle sits, as a fraction of the whole circle: a pair
    // from the top left to the bottom right, the second one in front, or three
    // as an equilateral triangle, one above two. The triangle is centred on what
    // it covers rather than on the circle it is packed into, which is not drawn
    // and would leave the pile sitting high.
    function faceCentre(index: int): point {
        const size = faceSize();
        const middle = size / 2;
        if (people.length === 2)
            return index === 0 ? Qt.point(middle, middle) : Qt.point(1 - middle, 1 - middle);
        const rows = size * Math.sqrt(3) / 2;
        const top = (1 - size - rows) / 2 + middle;
        if (index === 0)
            return Qt.point(0.5, top);
        return Qt.point(index === 1 ? middle : 1 - middle, top + rows);
    }

    // Whether a word is worth an initial. A letter is a character that has
    // cases, which covers the alphabets a phone number is not written in.
    function startsWithLetter(word: string): bool {
        const first = word.charAt(0);
        return first.toLowerCase() !== first.toUpperCase();
    }

    implicitWidth: implicitHeight

    Face {
        anchors.fill: parent

        visible: root.people.length === 0
        name: root.conversation.name
        photoPath: root.conversation.avatarPath ?? ""
        icon: root.conversation.group ? "group" : "person"
        maxInitials: 2
        monogramFont: Tokens.font.label.medium
        iconStyle: Tokens.font.icon.small
    }

    Repeater {
        model: root.people

        PileFace {}
    }

    // One circle: somebody's photo, their initials, or the icon that stands in
    // for a name there are no initials to take.
    component Face: StyledClippingRect {
        id: faceRoot

        required property string name
        required property string photoPath
        required property string icon
        required property int maxInitials
        required property font monogramFont
        required property var iconStyle

        readonly property bool hasPhoto: photo.status === Image.Ready

        // Initials, and nothing at all for a name that is a phone number, which
        // has none worth drawing.
        readonly property string initials: {
            const words = `${faceRoot.name}`.split(/[\s,]+/).filter(word => root.startsWithLetter(word));
            return words.slice(0, faceRoot.maxInitials).map(word => word[0].toUpperCase()).join("");
        }

        radius: Tokens.rounding.full
        color: hasPhoto ? "transparent" : root.monogramColour

        MaterialIcon {
            anchors.centerIn: parent

            visible: !faceRoot.hasPhoto && !faceRoot.initials
            text: faceRoot.icon
            fontStyle: faceRoot.iconStyle
            color: Colours.on(root.monogramColour)
        }

        StyledText {
            anchors.centerIn: parent

            visible: !faceRoot.hasPhoto && faceRoot.initials
            text: faceRoot.initials
            font: faceRoot.monogramFont
            color: Colours.on(root.monogramColour)
        }

        Image {
            id: photo

            anchors.fill: parent

            // A path that has just been cached is a new file, so nothing is
            // gained by holding the old one in Qt's cache.
            cache: false
            asynchronous: true
            source: faceRoot.photoPath ? Qt.resolvedUrl(faceRoot.photoPath) : ""
            fillMode: Image.PreserveAspectCrop
            sourceSize: {
                const size = faceRoot.height * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1);
                return Qt.size(size, size);
            }
        }
    }

    // One face of a pile, which is a Repeater delegate and so is handed which
    // person it is drawing.
    component PileFace: Face {
        required property var modelData
        required property int index

        readonly property point centre: root.faceCentre(index)

        // Whole pixels, or a circle this small antialiases into an oval with a
        // flat side.
        width: Math.round(root.width * root.faceSize())
        height: width
        x: Math.round(root.width * centre.x - width / 2)
        y: Math.round(root.height * centre.y - height / 2)

        name: modelData.name
        photoPath: modelData.avatarPath ?? ""
        icon: "person"
        maxInitials: 1
        monogramFont: Tokens.font.label.builders.small.scale(0.8).build()
        iconStyle: Tokens.font.icon.builders.small.scale(0.7).build()
    }
}
