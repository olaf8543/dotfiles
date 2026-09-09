pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar.popouts // Need to import this module so the Wrapper type is the same as others

Item {
    id: root

    required property ShellScreen screen
    required property real borderThickness

    // Whether this popout has landed on an open panel (see popoutOverPanel in
    // modules/drawers/Panels.qml), and so needs a ground of its own.
    required property bool overPanel

    readonly property alias content: content
    property real offsetScale: x > 0 || content.hasCurrent ? 0 : 1

    visible: width > 0 && height > 0
    clip: true

    implicitWidth: content.implicitWidth * (1 - offsetScale)
    implicitHeight: content.implicitHeight

    x: content.isDetached ? (parent.width - content.nonAnimWidth) / 2 : 0
    y: {
        if (content.isDetached)
            return (parent.height - content.nonAnimHeight) / 2;

        const off = content.currentCenter - borderThickness - content.nonAnimHeight / 2;
        const diff = parent.height - Math.floor(off + content.nonAnimHeight);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }

    Behavior on offsetScale {
        Anim {}
    }

    Behavior on x {
        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Behavior on y {
        enabled: root.offsetScale < 1

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    // A popout that lands on an open panel needs a ground it can occlude with.
    // Every panel background is one blob layer below every panel content, so
    // without this the panel's content sits between the popout's own
    // background and the popout's controls -- the calendar's dates showing
    // through the audio sliders.
    //
    // The colour is the surface the blob layer already paints, but opaque:
    // occluding needs opacity, and any other tone reads as a hole punched
    // beside the bar rather than as more of the same shell. Translucency is
    // all this gives up -- 15% of whatever is behind the shell (see
    // Tokens/appearance transparency.base) -- so the seam against the border
    // it grows out of stays invisible on anything dark. Square on the left for
    // the same reason: that edge is the bar.
    StyledRect {
        anchors.fill: content
        radius: Tokens.rounding.extraLarge
        topLeftRadius: 0
        bottomLeftRadius: 0
        color: Colours.palette.m3surface
        opacity: root.overPanel ? 1 : 0

        Behavior on opacity {
            Anim {}
        }
    }

    Wrapper {
        id: content

        screen: root.screen
        offsetScale: root.offsetScale

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: (-implicitWidth - 5) * root.offsetScale
    }
}
