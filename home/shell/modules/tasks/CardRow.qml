pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// The lists side by side, scrolled to keep the selected one in view.
//
// The row holds still until the selected card would fall off an edge and then
// moves by the one card it has to, which is what the TUI does: stepping back
// towards a list already on screen must not shift everything under the eye.
// A chevron sits against whichever edge has lists behind it.
Item {
    id: root

    required property int cardWidth
    required property int cardSpacing
    required property int rowHeight
    required property int chevronGutter

    // Room above and below the cards for the clip to land in. The row only
    // ever scrolls sideways, so the clip is there to cut the cards off at the
    // ends of it; pushed past the top and bottom edges it cannot also shave a
    // card's border, which is what it does whenever the panel lands on a
    // fractional pixel and the clip rounds inwards while the border does not.
    readonly property int clipSlack: 1

    Item {
        anchors.fill: parent
        anchors.leftMargin: root.chevronGutter
        anchors.rightMargin: root.chevronGutter
        anchors.topMargin: -root.clipSlack
        anchors.bottomMargin: -root.clipSlack
        clip: true

        StyledListView {
            id: view

            anchors.fill: parent
            anchors.topMargin: root.clipSlack
            anchors.bottomMargin: root.clipSlack

            orientation: ListView.Horizontal
            spacing: root.cardSpacing

            // A count rather than the cards themselves: handing a view a fresh
            // array is a model reset, and a reset rebuilds every card on every
            // keystroke, which throws away the list state each card animates
            // against. A count that has not changed keeps its cards.
            model: Tasks.cards.length
            currentIndex: Tasks.listIndex

            // The selected card may sit anywhere fully on screen; only a card
            // that would hang off an edge makes the row move.
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: 0
            preferredHighlightEnd: Math.max(0, width - root.cardWidth)
            highlightMoveDuration: Tokens.anim.durations.expressiveDefaultSpatial

            delegate: Card {
                required property int index

                width: root.cardWidth
                height: view.height

                card: Tasks.cards[index]
                selected: index === Tasks.listIndex
                cursor: index === Tasks.listIndex ? Tasks.cursor : -1
                rowHeight: root.rowHeight

                onRowClicked: row => Tasks.selectRow(index, row)
            }
        }
    }

    Chevron {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        icon: "chevron_left"
        shown: !view.atXBeginning
    }

    Chevron {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        icon: "chevron_right"
        shown: !view.atXEnd
    }

    component Chevron: MaterialIcon {
        required property string icon
        required property bool shown

        text: icon
        color: Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.medium
        opacity: shown ? 1 : 0

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
