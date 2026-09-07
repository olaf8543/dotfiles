pragma ComponentBehavior: Bound

import "../../utils/scripts/calendar.js" as Cal
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// The cursor day's events, headed by its own date.
//
// The heading is not decoration: the cursor outlives a month step, so a list
// with no date on it would be a quiet lie about which day it is describing.
ColumnLayout {
    id: root

    required property string cursorKey
    required property string todayKey
    required property double nowMs

    // Already sorted by the service: all-day first, then by start time.
    required property var events

    // Which event the keyboard is on, and whether the keyboard is here at all.
    required property int selectedIndex
    required property bool focused

    // Why there is nothing to list, when there is nothing to list.
    required property string emptyMessage

    signal eventOpened(index: int)
    signal eventJoined(index: int)

    spacing: Tokens.spacing.extraSmall

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        StyledText {
            text: Qt.formatDate(Cal.dateFromKey(root.cursorKey, new Date()), "dddd d MMMM")
            font: Tokens.font.label.medium
            color: root.focused ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
        }

        StyledRect {
            visible: root.cursorKey === root.todayKey

            implicitWidth: todayLabel.implicitWidth + Tokens.padding.small * 2
            implicitHeight: todayLabel.implicitHeight + Tokens.padding.extraSmall

            radius: Tokens.rounding.full
            color: Colours.palette.m3primaryContainer

            StyledText {
                id: todayLabel

                anchors.centerIn: parent
                text: qsTr("Today")
                font: Tokens.font.label.small
                color: Colours.palette.m3onPrimaryContainer
            }
        }

        Item {
            Layout.fillWidth: true
        }
    }

    // Held in an item that takes the leftover height, so the message sits
    // under the date instead of drifting down the empty card.
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.topMargin: Tokens.padding.small

        visible: root.events.length === 0

        StyledText {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top

            text: root.emptyMessage
            font: Tokens.font.body.small
            color: Colours.palette.m3outline
            wrapMode: Text.WordWrap
        }
    }

    VerticalFadeListView {
        id: list

        Layout.fillWidth: true
        Layout.fillHeight: true

        visible: root.events.length > 0
        model: root.events
        spacing: Tokens.spacing.extraSmall
        clip: true

        delegate: EventRow {
            required property var modelData
            required property int index

            width: list.width
            event: modelData
            selected: root.focused && index === root.selectedIndex
            nowMs: root.nowMs
            todayKey: root.todayKey
            onOpened: root.eventOpened(index)
            onJoined: root.eventJoined(index)
        }
    }

    Connections {
        function onSelectedIndexChanged(): void {
            list.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        }

        target: root
    }
}
