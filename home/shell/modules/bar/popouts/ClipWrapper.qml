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

    // Whether the popout drops out of a tab (the tabs layout) instead of
    // sliding out of the vertical bar. It then hangs from the top of the
    // panels area, which is the bottom edge of the tabs, and follows the
    // pointer along x: currentCenter is an x there and a y here otherwise.
    required property bool fromTop
    // The widest the popout may grow (see PopoutState.room).
    property real room: Infinity
    // How much of each side to hide: a popout dropping out of a tab narrower
    // than itself shows no wider than the tab has grown out over it so far,
    // as its background does (see PanelBg.clampLeft in ContentWindow.qml).
    property real insetLeft
    property real insetRight

    readonly property alias content: content
    // Detached, the popout sits in the middle of the screen, off the edge it
    // grows from; it folds away only once it is back against that edge.
    property real offsetScale: (fromTop ? y > 0 : x > 0) || content.hasCurrent ? 0 : 1

    // Centre a popout of `size` on `centre` along an axis `span` long, keeping
    // the whole of it on screen.
    function along(centre: real, span: real, size: real): real {
        const off = centre - borderThickness - size / 2;
        const diff = span - Math.floor(off + size);
        if (diff < 0)
            return off + diff;
        return Math.max(off, 0);
    }

    visible: width > 0 && height > 0
    clip: true

    implicitWidth: content.implicitWidth * (fromTop ? 1 : 1 - offsetScale)
    implicitHeight: content.implicitHeight * (fromTop ? 1 - offsetScale : 1)

    x: {
        if (content.isDetached)
            return (parent.width - content.nonAnimWidth) / 2;
        return fromTop ? along(content.currentCenter, parent.width, content.nonAnimWidth) : 0;
    }
    y: {
        if (content.isDetached)
            return (parent.height - content.nonAnimHeight) / 2;
        return fromTop ? 0 : along(content.currentCenter, parent.height, content.nonAnimHeight);
    }

    Behavior on offsetScale {
        Anim {}
    }

    // Along the edge it grows from, a popout moves only while it is out, so
    // one that opens somewhere new appears there instead of sliding over.
    Behavior on x {
        enabled: !root.fromTop || root.offsetScale < 1

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Behavior on y {
        enabled: root.fromTop || root.offsetScale < 1

        Anim {
            duration: content.animLength
            easing: content.animCurve
        }
    }

    Item {
        x: root.insetLeft
        width: Math.max(0, root.width - root.insetLeft - root.insetRight)
        height: root.height
        clip: root.insetLeft > 0 || root.insetRight > 0

        // The popout at full width, so it lays out as if nothing were hidden.
        Item {
            x: -root.insetLeft
            width: root.width
            height: root.height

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
            // it grows out of stays invisible on anything dark. Square on the side it
            // grows from for the same reason: that edge is the bar, or a tab.
            StyledRect {
                anchors.fill: content
                radius: Tokens.rounding.extraLarge
                topLeftRadius: 0
                topRightRadius: root.fromTop ? 0 : radius
                bottomLeftRadius: root.fromTop ? radius : 0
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
                fromTop: root.fromTop
                room: root.room

                anchors.verticalCenter: root.fromTop ? undefined : parent.verticalCenter
                anchors.left: root.fromTop ? undefined : parent.left
                anchors.leftMargin: (-implicitWidth - 5) * root.offsetScale
                anchors.horizontalCenter: root.fromTop ? parent.horizontalCenter : undefined
                anchors.top: root.fromTop ? parent.top : undefined
                anchors.topMargin: (-implicitHeight - 5) * root.offsetScale
            }
        }
    }
}
