pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar.components

// The right tab's tray. Compact, it folds behind a chevron the way the
// vertical bar's tray does, turned sideways: hovering the chevron opens the
// icons inline to its left, hovering an icon opens its menu below the tab,
// and moving off the tray folds it again (all routed by TabBar.checkPopout).
// The tab is pinned to the right edge, so opening it pushes only what sits to
// its left.
Item {
    id: root

    readonly property alias layout: layout
    readonly property alias items: items
    readonly property alias expandIcon: expandIcon

    property bool expanded

    readonly property real nonAnimWidth: {
        if (!Config.bar.tray.compact)
            return layout.implicitWidth;
        if (expanded)
            return layout.implicitWidth + layout.spacing + expandIcon.implicitWidth;
        return expandIcon.implicitWidth;
    }

    clip: true
    visible: width > 0

    implicitWidth: nonAnimWidth
    implicitHeight: Math.max(layout.implicitHeight, expandIcon.implicitHeight)

    Row {
        id: layout

        anchors.right: Config.bar.tray.compact ? expandIcon.left : parent.right
        anchors.rightMargin: Config.bar.tray.compact ? spacing : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.small

        opacity: root.expanded || !Config.bar.tray.compact ? 1 : 0

        add: Transition {
            Anim {
                properties: "scale"
                from: 0
                to: 1
                easing: Tokens.anim.standardDecel
            }
        }

        move: Transition {
            Anim {
                properties: "scale"
                to: 1
                easing: Tokens.anim.standardDecel
            }
            Anim {
                properties: "x,y"
            }
        }

        Repeater {
            id: items

            model: ScriptModel {
                values: SystemTray.items.values.filter(i => !GlobalConfig.bar.tray.hiddenIcons.includes(i.id))
            }

            TrayItem {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: expandIcon

        asynchronous: true

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        active: Config.bar.tray.compact && items.count > 0

        sourceComponent: MaterialIcon {
            text: "chevron_left"
            color: Colours.palette.m3onSurfaceVariant
            rotation: root.expanded ? 180 : 0

            Behavior on rotation {
                Anim {}
            }
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }
}
