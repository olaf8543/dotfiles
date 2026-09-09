pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.misc
import qs.services

// The equaliser face of the OSD: one vertical slider per tone control, laid
// out like the hardware it imitates, plus a button that flattens them.
//
// Keyboard driven, because the panel is opened by a keybind and the drawers
// window takes a focus grab while it is up. h and l, or left and right, pick a
// band; k and j, or up and down, move the one that is picked; 0 flattens all
// three; escape closes.
//
// The bands are ordered low frequency first and carry no labels, the way the
// hardware layout they imitate does not label them either.
//
// The keys live on this one scope rather than on each slider, and the picked
// band is an index rather than whichever item holds focus. One item taking
// focus is something this can guarantee; a focus chain reaching down into a
// Repeater delegate inside two Loaders is not.
FocusScope {
    id: root

    required property ScreenState screenState

    // Which band the keyboard is pointed at.
    property int current

    function close(): void {
        // OSD before the face, so the exit keeps the face it had. See the
        // latch in Wrapper.qml.
        screenState.osd = false;
        screenState.osdEqualiser = false;
    }

    function nudgeCurrent(delta: real): void {
        Equaliser.nudge(Equaliser.bands[current].band, delta);
    }

    function pickBand(delta: int): void {
        current = Math.max(0, Math.min(Equaliser.bands.length - 1, current + delta));
    }

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight
    focus: true

    Component.onCompleted: forceActiveFocus()

    Keys.onUpPressed: root.nudgeCurrent(Equaliser.nudgeStep)
    Keys.onDownPressed: root.nudgeCurrent(-Equaliser.nudgeStep)
    Keys.onLeftPressed: root.pickBand(-1)
    Keys.onRightPressed: root.pickBand(1)
    Keys.onEscapePressed: root.close()
    Keys.onPressed: event => {
        // hjkl reads the same way the arrows do: h and l pick a band, j and k
        // move it. Keyboard navigable means vim navigable in this shell.
        if (event.key === Qt.Key_H) {
            root.pickBand(-1);
        } else if (event.key === Qt.Key_L) {
            root.pickBand(1);
        } else if (event.key === Qt.Key_K) {
            root.nudgeCurrent(Equaliser.nudgeStep);
        } else if (event.key === Qt.Key_J) {
            root.nudgeCurrent(-Equaliser.nudgeStep);
        } else if (event.key === Qt.Key_0) {
            Equaliser.zeroOut();
        } else {
            return;
        }
        event.accepted = true;
    }

    // Holds the socket open and the poll running only while the panel is up.
    Ref {
        service: Equaliser
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            Repeater {
                model: Equaliser.bands

                BandSlider {}
            }
        }

        IconButton {
            Layout.alignment: Qt.AlignHCenter
            icon: "restart_alt"
            type: IconButton.Tonal
            isRound: true
            disabled: Equaliser.isFlat()
            inactiveColour: Colours.tPalette.m3surfaceContainerHigh
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: Equaliser.zeroOut()
        }
    }

    component BandSlider: CustomMouseArea {
        id: band

        required property var modelData
        required property int index

        function onWheel(event: WheelEvent): void {
            root.current = band.index;
            if (event.angleDelta.y > 0)
                Equaliser.nudge(band.modelData.band, Equaliser.nudgeStep);
            else if (event.angleDelta.y < 0)
                Equaliser.nudge(band.modelData.band, -Equaliser.nudgeStep);
        }

        implicitWidth: Tokens.sizes.osd.sliderWidth
        implicitHeight: Tokens.sizes.osd.sliderHeight

        onPressed: root.current = band.index

        FilledSlider {
            id: slider

            // Restores the binding a drag destroys. FilledSlider is a
            // Templates.Slider, so dragging assigns `value` imperatively and
            // the declarative binding is gone from the first drag onwards --
            // after which the handle no longer follows the service and fights
            // the poll. The volume slider dodges this by reading a plain
            // mirror property the wrapper writes; here the binding is worth
            // keeping, so put it back.
            function follow(): void {
                value = Qt.binding(() => Equaliser.positionOf(Equaliser.gains[band.modelData.band]));
            }

            anchors.fill: parent

            // The handle carries neither a glyph nor a readout: three of them
            // side by side is noise, and the gain is legible from the fill.
            icon: ""
            valueText: ""
            // Bypass deliberately does not disable these. This panel has no
            // un-bypass control, so disabling them would leave the sliders
            // dead to the pointer with no way back.
            enabled: Equaliser.available
            onMoved: {
                Equaliser.setGain(band.modelData.band, Equaliser.gainAt(value));
                follow();
            }

            Component.onCompleted: follow()
        }

        // Drawn over the slider so it reads as a ring around it rather than a
        // second track behind it.
        StyledRect {
            anchors.fill: parent
            anchors.margins: -Tokens.padding.extraSmall

            radius: Tokens.rounding.full
            color: "transparent"
            border.width: band.index === root.current ? 2 : 0
            border.color: Colours.palette.m3primary

            Behavior on border.width {
                Anim {}
            }
        }
    }
}
