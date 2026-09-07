pragma ComponentBehavior: Bound

import "../../utils/scripts/calendar.js" as Cal
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// One event on the agenda.
//
// The row opens the event; the Join button, which is only there while the
// meeting is live, opens the meeting. Both links come from whoever sent the
// invitation, so both go through Cal.safeUrl before anything is launched.
StyledRect {
    id: root

    // Shape: {title, start, end, allDay, location, color, meetingUrl,
    //  eventUrl, eventType, responseStatus}
    required property var event
    required property bool selected
    required property double nowMs
    required property string todayKey

    readonly property bool declined: Cal.isDeclined(event)
    readonly property bool joinable: Cal.isJoinableNow(event, nowMs, todayKey)
    readonly property bool openable: Cal.eventUrlFor(event) !== ""

    readonly property string timeLabel: event.allDay ? qsTr("All day") : Qt.formatDateTime(new Date(event.start), GlobalConfig.services.useTwelveHourClock ? "h:mm AP" : "HH:mm")

    // What the row says under its title, when there is anything to say.
    readonly property string subtitle: {
        if (declined)
            return qsTr("Declined");
        if (Cal.isOutOfOffice(event))
            return qsTr("Out of office");
        return event.location ?? "";
    }

    signal opened
    signal joined

    implicitHeight: layout.implicitHeight + Tokens.padding.small * 2

    color: selected ? Colours.palette.m3secondaryContainer : "transparent"
    radius: Tokens.rounding.small

    StateLayer {
        radius: parent.radius
        disabled: !root.openable
        onClicked: root.opened()
    }

    RowLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.small
        spacing: Tokens.spacing.small

        StyledRect {
            Layout.fillHeight: true
            Layout.preferredWidth: 3

            radius: Tokens.rounding.full
            color: root.event.color
            opacity: root.declined ? 0.4 : 1
        }

        StyledText {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: 52
            text: root.timeLabel
            font: Tokens.font.label.small
            color: root.declined ? Colours.palette.m3outline : Colours.palette.m3onSurfaceVariant
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.event.title
                font: Tokens.font.body.small
                color: root.declined ? Colours.palette.m3outline : Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.subtitle
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
                elide: Text.ElideRight
            }
        }

        IconTextButton {
            Layout.alignment: Qt.AlignVCenter
            visible: root.joinable
            icon: "videocam"
            text: qsTr("Join")
            font: Tokens.font.label.small
            type: TextButton.Filled
            padding: Tokens.padding.small
            onClicked: root.joined()
        }
    }
}
