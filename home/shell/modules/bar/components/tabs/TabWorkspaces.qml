pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Config
import qs.components
import qs.services
import qs.utils
import qs.modules.bar.components.workspaces

// The left tab's workspaces: a dot per omarchy workspace on this screen,
// brighter where windows are open, with the active one grown into a Material
// shape in the primary colour. The shape is drawn at random every time a
// workspace becomes active, as the vertical bar does. A special workspace on
// top dims the dots and shows its own icon after them.
Item {
    id: root

    required property ShellScreen screen

    readonly property WorkspaceSlots slots: WorkspaceSlots {
        screen: root.screen
    }

    // The proportions of the vertical bar's shapes, taken from the tab instead
    // of the bar's width: the active shape two thirds of it, a dot a quarter.
    readonly property real activeSize: Tokens.sizes.bar.tabHeight * 2 / 3
    readonly property real dotSize: Tokens.sizes.bar.tabHeight / 4

    readonly property list<int> activeShapes: [MaterialShape.Slanted, MaterialShape.Oval, MaterialShape.Pill, MaterialShape.Triangle, MaterialShape.Arrow, MaterialShape.Diamond, MaterialShape.Pentagon, MaterialShape.Gem, MaterialShape.VerySunny, MaterialShape.Sunny, MaterialShape.Cookie4Sided, MaterialShape.Cookie6Sided, MaterialShape.Cookie7Sided, MaterialShape.Cookie9Sided, MaterialShape.Cookie12Sided, MaterialShape.Clover4Leaf, MaterialShape.SoftBurst, MaterialShape.Ghostish]
    readonly property string specialName: slots.monitor?.lastIpcObject.specialWorkspace?.name ?? ""
    readonly property string specialIcon: specialName !== "" ? Icons.getSpecialWsIcon(specialName) : ""

    function cycle(step: int): void {
        slots.cycle(step);
    }

    // The dot under x, in this item's coordinates. Each dot owns half the gap
    // on either side, so a click between two dots still lands on one.
    function indexAt(x: real): int {
        const half = row.spacing / 2;
        for (let i = 0; i < dots.count; i++) {
            const dot = dots.itemAt(i);
            if (dot && x >= row.x + dot.x - half && x < row.x + dot.x + dot.width + half)
                return i;
        }
        return -1;
    }

    implicitWidth: row.implicitWidth + (special.active ? special.implicitWidth + row.spacing : 0)
    implicitHeight: activeSize

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.small
        opacity: root.slots.onSpecial ? 0.4 : 1

        Repeater {
            id: dots

            model: root.slots.entryCount

            Dot {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: special

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        active: root.slots.onSpecial && root.specialIcon !== ""
        // A one-letter fallback is a letter, not an icon ligature.
        sourceComponent: root.specialIcon.length === 1 ? letterComponent : iconComponent
    }

    MouseArea {
        anchors.fill: row
        onClicked: event => {
            const idx = root.indexAt(event.x + row.x);
            if (idx >= 0 && idx !== root.slots.activeIdx)
                root.slots.focusEntry(idx);
        }
    }

    Component {
        id: iconComponent

        MaterialIcon {
            animate: true
            text: root.specialIcon
            color: Colours.palette.m3primary
            fill: 1
        }
    }

    Component {
        id: letterComponent

        StyledText {
            animate: true
            text: root.specialIcon
            color: Colours.palette.m3primary
            font.family: Tokens.font.workspaces
        }
    }

    component Dot: Item {
        id: dot

        required property int index

        readonly property var entry: root.slots.entries[index] ?? null
        readonly property bool active: root.slots.activeIdx === index
        readonly property bool occupied: root.slots.occupied[index] ?? false

        // A parked workspace carries another monitor's key, so it gets that
        // monitor's display icon rather than a dot that reads as one of ours.
        readonly property bool parked: entry?.parked ?? false

        function updateShape(): void {
            const item = shape.item as MaterialShape;
            if (!item)
                return;
            if (active)
                item.shape = root.activeShapes[Math.floor(Math.random() * root.activeShapes.length)];
            else
                item.shape = MaterialShape.Circle;
        }

        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: parked ? ((shape.item as Item)?.implicitWidth ?? 0) : active ? root.activeSize : root.dotSize
        Layout.preferredHeight: root.activeSize

        onActiveChanged: updateShape()

        Loader {
            id: shape

            anchors.centerIn: parent
            sourceComponent: dot.parked ? parkedComponent : shapeComponent

            onItemChanged: dot.updateShape()
        }

        Behavior on Layout.preferredWidth {
            Anim {}
        }

        Component {
            id: shapeComponent

            MaterialShape {
                implicitSize: root.activeSize

                color: dot.active ? Colours.palette.m3primary : dot.occupied ? Colours.palette.m3onSurfaceVariant : Colours.layer(Colours.palette.m3outlineVariant, 2)
                scale: dot.active ? 1 : root.dotSize / root.activeSize

                animationEasing: Tokens.anim.expressiveDefaultSpatial
                animationDuration: Tokens.anim.durations.expressiveDefaultSpatial * Tokens.anim.durations.scale

                Behavior on color {
                    CAnim {}
                }

                Behavior on scale {
                    Anim {}
                }
            }
        }

        Component {
            id: parkedComponent

            MaterialIcon {
                text: "desktop_windows"
                color: Colours.palette.m3tertiary
                fontStyle: Tokens.font.label.small
            }
        }
    }
}
