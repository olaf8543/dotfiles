pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.services
import qs.modules.nexus.common

// The calendar overlay's preferences.
//
// These are the same switches the panel's own settings view flips, and they go
// through CalendarData either way: it owns
// ~/.config/omarchy/calendar-panel.json, and a second writer of that file would
// only disagree with the first. The events themselves come from
// omarchy-calendar-sync, which this page reports on but does not drive.
PageBase {
    id: root

    title: qsTr("Calendar")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // What it shows
        SectionHeader {
            first: true
            text: qsTr("What it shows")
        }

        ToggleRow {
            first: true
            text: qsTr("Start weeks on Monday")
            subtext: qsTr("Otherwise the week starts as the locale says")
            checked: CalendarData.weekStart === 1
            onToggled: CalendarData.toggleWeekStart()
        }

        ToggleRow {
            text: qsTr("Working-location events")
            subtext: qsTr("Show the all-day entries Google files for where you work")
            checked: CalendarData.showWorkingLocation
            onToggled: CalendarData.toggleWorkingLocation()
        }

        ToggleRow {
            last: true
            text: qsTr("Hide declined invitations")
            checked: CalendarData.hideDeclined
            onToggled: CalendarData.toggleDeclined()
        }

        // Calendars
        SectionHeader {
            visible: CalendarData.calendars.length > 0
            text: qsTr("Calendars")
        }

        Repeater {
            model: CalendarData.calendars

            ToggleRow {
                required property var modelData
                required property int index

                first: index === 0
                last: index === CalendarData.calendars.length - 1
                text: modelData.name
                checked: !CalendarData.isHidden(modelData.id)
                onToggled: CalendarData.toggleCalendar(modelData.id)
            }
        }

        // Sync
        SectionHeader {
            text: qsTr("Sync")
        }

        InfoRow {
            first: true
            icon: "sync"
            label: qsTr("Last synced")
            subtext: qsTr("By the omarchy-calendar-sync user timer")
            value: CalendarData.syncedAt ? Qt.formatDateTime(CalendarData.syncedAt, "d MMM, hh:mm") : qsTr("Never")
        }

        InfoRow {
            icon: "event"
            label: qsTr("Events")
            subtext: CalendarData.source
            value: `${CalendarData.eventCount}`
        }

        InfoRow {
            last: true
            icon: "hourglass_empty"
            label: qsTr("Sync interval")
            value: qsTr("%1 min").arg(Math.round(CalendarData.syncIntervalSeconds / 60))
        }
    }
}
