pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// That somebody in the open thread is typing, drawn as the bubble their
// message is about to arrive in.
//
// It sits above the reply box rather than at the end of the thread, and that
// is deliberate: the thread view follows its newest message by measuring that
// message's own bottom edge, so a bubble below it -- a list footer -- would put
// the end of the content past what the measurement knows about, and following
// the newest message would leave this bubble cut off under the edge.
Item {
    id: root

    // Who is typing, for the line above the dots. "" in a one-to-one thread,
    // where there is only one person it could be, and for a group whose typist
    // Google gave no name for.
    required property string who

    // One dot, sized off the smallest text in a bubble, so a row of three
    // takes about the room one line of a message would. A dot lifts its own
    // height at the top of its pulse. Rounded, because a fractional radius on
    // something this small draws a lopsided circle.
    readonly property int dotSize: Math.round(Tokens.font.body.small.pointSize / 2)

    // Whether the dots move. A duration of zero is animations turned off, and
    // a frozen wave sits lopsided, one dot up and two down, which reads as a
    // rendering fault rather than as motion switched off.
    readonly property bool animated: Tokens.anim.durations.extraLarge > 0

    // How wide the name may be before it elides. Without it, one contact with
    // a long name draws a bubble wider than the panel.
    //
    // Floored at zero because `width` is zero on the first frame, before the
    // loader has sized this item, and a negative cap would take the name away
    // for that frame.
    //
    // Keep in sync with MessageRow.qml's own maxTextWidth: a typing bubble and
    // the message it turns into should wrap at the same place.
    readonly property real maxTextWidth: Math.max(0, width * 0.75 - Tokens.padding.medium * 2)

    // Where along one cycle of the pulse the dots are, as a fraction of it.
    // One animation drives all three, each reading it at its own offset along,
    // rather than three animations that would have to be started apart from
    // each other and stay that way.
    //
    // The three dots evaluate a sine per frame from this, which is the cost of
    // the wave. Caelestia.Components has nothing to hand it to: VisualiserBars
    // paints bars from values a caller advances, for the audio spectrum. Three
    // sines a frame, only while a thread with somebody typing in it is open,
    // is not worth a C++ item of its own.
    property real phase

    implicitHeight: bubble.implicitHeight

    StyledRect {
        id: bubble

        anchors.left: parent.left

        implicitWidth: body.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: body.implicitHeight + Tokens.padding.small * 2

        color: Colours.palette.m3surfaceContainerHigh
        radius: Tokens.rounding.large

        Column {
            id: body

            anchors.centerIn: parent

            spacing: Tokens.spacing.extraSmall

            StyledText {
                id: sender

                width: Math.min(implicitWidth, root.maxTextWidth)

                visible: root.who !== ""
                text: root.who
                font: Tokens.font.label.small
                color: Colours.palette.m3primary
                elide: Text.ElideRight
            }

            Row {
                id: dots

                // Twice a dot tall, so one at the top of its pulse is still
                // inside the bubble.
                height: root.dotSize * 2

                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: 3

                    StyledRect {
                        required property int index

                        // A third of a cycle apart, so the lift travels along
                        // the row rather than moving all three as one. Half of
                        // every cycle is spent down, which is what leaves a
                        // gap between one pass of the wave and the next.
                        readonly property real lift: root.animated ? Math.max(0, Math.sin((root.phase - index / 3) * 2 * Math.PI)) : 0

                        implicitWidth: root.dotSize
                        implicitHeight: root.dotSize

                        y: root.dotSize * (1 - lift)
                        color: Colours.palette.m3onSurfaceVariant
                        radius: Tokens.rounding.full
                    }
                }
            }
        }
    }

    // Linear on purpose, and so not one of the house animation types: the
    // easing that makes a transition feel right would make the wave limp,
    // since the shape of each dot's rise is already in the sine above.
    NumberAnimation on phase {
        running: root.animated
        from: 0
        to: 1
        duration: Tokens.anim.durations.extraLarge
        loops: Animation.Infinite
        easing.type: Easing.Linear
    }
}
