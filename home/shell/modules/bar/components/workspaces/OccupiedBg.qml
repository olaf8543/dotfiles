pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property Repeater workspaces
    // Entry space (see Workspaces.qml): occupied[i] describes the dot the
    // repeater draws at i.
    required property var occupied

    property list<var> pills: []

    // One pill per unbroken run of occupied dots, reusing the existing pill
    // objects so a run that grows or shifts animates instead of popping.
    onOccupiedChanged: {
        if (!occupied)
            return;

        let count = 0;
        for (let i = 0; i < occupied.length; i++) {
            if (!occupied[i])
                continue;

            if (i === 0 || !occupied[i - 1]) {
                if (pills[count])
                    pills[count].start = i;
                else
                    pills.push(pillComp.createObject(root, {
                        start: i
                    }));
                count++;
            }

            if ((i === occupied.length - 1 || !occupied[i + 1]) && pills[count - 1])
                pills[count - 1].end = i;
        }

        if (pills.length > count)
            pills.splice(count, pills.length - count).forEach(p => p.destroy());
    }

    Repeater {
        model: ScriptModel {
            values: root.pills.filter(p => p)
        }

        StyledRect {
            id: rect

            required property var modelData

            // `count` is read only to make itemAt() re-run when the repeater
            // gains or loses a dot: itemAt is a plain call, not a binding.
            readonly property Workspace start: root.workspaces.count > 0 ? root.workspaces.itemAt(modelData.start) ?? null : null // qmllint disable incompatible-type
            readonly property Workspace end: root.workspaces.count > 0 ? root.workspaces.itemAt(modelData.end) ?? null : null // qmllint disable incompatible-type

            anchors.horizontalCenter: root.horizontalCenter

            y: (start?.y ?? 0) - 1
            implicitWidth: Tokens.sizes.bar.innerWidth - Tokens.padding.small + 2
            implicitHeight: start && end ? end.y + end.size - start.y + 2 : 0

            color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
            radius: Tokens.rounding.full

            scale: 0
            Component.onCompleted: scale = 1

            Behavior on scale {
                Anim {
                    easing: Tokens.anim.standardDecel
                }
            }

            Behavior on y {
                Anim {}
            }

            Behavior on implicitHeight {
                Anim {}
            }
        }
    }

    Component {
        id: pillComp

        Pill {}
    }

    component Pill: QtObject {
        property int start
        property int end
    }
}
