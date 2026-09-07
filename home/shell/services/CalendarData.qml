pragma Singleton

import "../utils/scripts/calendar.js" as Cal
import QtQuick
import Quickshell
import Quickshell.Io

// The calendar, as Omarchy syncs it.
//
// Nothing here talks to Google. `omarchy-calendar-sync` (a systemd user timer
// reading the gws profile in ~/.config/gws-omarchy-calendar) writes one JSON
// document every few minutes, and this service is the pipe: it watches that
// file, filters it by what the user has chosen to see, and indexes it by day
// so the panel can paint a month without walking the list per cell.
//
// Any other writer of that file works the same way: khal, vdirsyncer, an ICS
// feed, a script. The shape is documented in the tmn73.calendar README.
//
// Keep in sync with the events contract in
// ~/.config/omarchy/plugins/tmn73.calendar/sync/omarchy_calendar_sync/contract.py:
// the fields read below are the ones it writes.
Singleton {
    id: root

    readonly property string eventsPath: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/omarchy/calendar-events.json`

    // The panel's own preferences. A caelestia drawer has no config entry of
    // its own, and these are the panel's business rather than the sync's, so
    // they live beside the sync's config instead of inside it.
    readonly property string settingsPath: `${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/omarchy/calendar-panel.json`

    // The synced document, or null when there is none to show. Shape:
    // {version: 1, syncedAt, source, events: [{id, calendarId, calendarName,
    //  color, dateKey, start, end, allDay, title, location, meetingUrl,
    //  eventUrl, eventType, responseStatus}]}
    property var doc: null

    // Written by a newer sync than this panel understands, which is a
    // different thing from having no events.
    property bool versionMismatch: false

    // The events the user has chosen to see, flat, and the same list indexed
    // as dateKey -> [event].
    property var visibleEvents: []
    property var index: ({})

    // Every calendar the document mentions: [{id, name, colour}].
    readonly property var calendars: Cal.calendarsInDocument(doc)

    property var hiddenCalendars: []
    property bool showWorkingLocation: false
    property bool hideDeclined: false
    property string weekStartSetting: ""

    // Unset falls through to the locale's own first day, so the grid starts
    // out matching the rest of the desktop rather than a hardcoded convention.
    readonly property int weekStart: Cal.normalisedWeekStart(weekStartSetting, Qt.locale().firstDayOfWeek)

    // Writing before the first read would persist these defaults over whatever
    // the file actually holds.
    property bool settingsLoaded: false

    // Matches the sync timer's interval; the staleness check allows four of
    // them to elapse, so one missed run stays quiet.
    readonly property int syncIntervalSeconds: 300

    readonly property string source: doc?.source ?? ""
    readonly property int eventCount: doc?.events?.length ?? 0
    readonly property var syncedAt: doc?.syncedAt ? new Date(doc.syncedAt) : null

    // "ok" | "stale" | "missing" | "version"
    function state(nowMs: double): string {
        if (versionMismatch)
            return "version";
        return Cal.syncState(doc, nowMs, syncIntervalSeconds);
    }

    function eventsOn(dateKey: string): var {
        return Cal.sortedEventsForDateKey(index, dateKey);
    }

    function nextToday(nowMs: double, todayKey: string): var {
        return Cal.nextEventToday(visibleEvents, nowMs, todayKey);
    }

    function isHidden(calendarId: string): bool {
        return Cal.isCalendarHidden(hiddenCalendars, calendarId);
    }

    function toggleCalendar(calendarId: string): void {
        hiddenCalendars = Cal.toggleHiddenCalendar(hiddenCalendars, calendarId);
        persist();
    }

    function toggleWorkingLocation(): void {
        showWorkingLocation = !showWorkingLocation;
        persist();
    }

    function toggleDeclined(): void {
        hideDeclined = !hideDeclined;
        persist();
    }

    function toggleWeekStart(): void {
        weekStartSetting = Cal.weekStartName(Cal.toggledWeekStart(weekStart));
        persist();
    }

    // Hiding happens here rather than in the sync, so bringing a calendar back
    // is instant instead of waiting for the next fetch.
    function reindex(): void {
        visibleEvents = Cal.visibleEvents(doc?.events ?? [], hiddenCalendars, {
            hideWorkingLocation: !showWorkingLocation,
            hideDeclined: hideDeclined
        });
        index = Cal.indexEventsByDate(visibleEvents);
    }

    function persist(): void {
        if (!settingsLoaded)
            return;
        settingsFile.setText(JSON.stringify({
            version: 1,
            weekStartDay: weekStartSetting,
            hiddenCalendars: hiddenCalendars,
            showWorkingLocation: showWorkingLocation,
            hideDeclined: hideDeclined
        }, null, 2) + "\n");
    }

    function loadEvents(raw: string): void {
        let parsed = null;
        let mismatch = false;

        if (raw) {
            try {
                const candidate = JSON.parse(raw);
                if (candidate?.version === 1)
                    parsed = candidate;
                else if (candidate?.version !== undefined)
                    mismatch = true;
            } catch (e) {
                parsed = null;
            }
        }

        doc = parsed;
        versionMismatch = mismatch;
        reindex();
    }

    function loadSettings(raw: string): void {
        if (raw) {
            try {
                const parsed = JSON.parse(raw);
                weekStartSetting = parsed.weekStartDay ?? "";
                hiddenCalendars = Array.isArray(parsed.hiddenCalendars) ? parsed.hiddenCalendars : [];
                showWorkingLocation = parsed.showWorkingLocation === true;
                hideDeclined = parsed.hideDeclined === true;
            } catch (e) {
                // A corrupt preferences file is not worth refusing to draw a
                // calendar over; the defaults above still stand.
            }
        }
        settingsLoaded = true;
        reindex();
    }

    // The sync rewrites the events file every few minutes and an open panel
    // has to follow it without the shell being restarted.
    FileView {
        path: root.eventsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadEvents(text())
        onLoadFailed: root.loadEvents("")
    }

    FileView {
        id: settingsFile

        path: root.settingsPath
        atomicWrites: true
        printErrors: false
        onLoaded: root.loadSettings(text())
        // First run: the file does not exist yet. Without this the load never
        // completes and persist() would then refuse to create it.
        onLoadFailed: root.loadSettings("")
    }
}
