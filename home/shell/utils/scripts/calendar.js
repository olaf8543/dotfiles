// Date and event maths for the calendar panel.
//
// Everything here is pure and Qt-free, so it loads under node and is tested
// there (calendar.test.js beside it). The panel owns month and weekday naming
// through Qt.locale(); this file only ever speaks in "YYYY-MM-DD" day keys.
//
// Ported from the tmn73.calendar Omarchy plugin (MIT), trimmed to the calendar
// half and extended with the day-cursor arithmetic keyboard navigation needs.

var MS_PER_DAY = 86400000;

// Weekday indices match both JS Date.getDay() and QML's Locale.Sunday ..
// Locale.Saturday, so a locale's firstDayOfWeek can be passed straight in.
var WEEKDAY_NAMES = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];

function pad2(value) {
    var n = Number(value);
    return (n < 10 ? "0" : "") + n;
}

// Stable "YYYY-MM-DD" identity for a day, so a cell can be compared against
// today or against the cursor without dragging Date objects through bindings.
function dateKey(year, month, day) {
    return year + "-" + pad2(Number(month) + 1) + "-" + pad2(day);
}

function keyForDate(date) {
    return dateKey(date.getFullYear(), date.getMonth(), date.getDate());
}

// Turn a day key back into a local Date. Built field by field rather than
// parsed from the string, because new Date("2026-08-10") is UTC midnight and
// lands on the previous day for anyone west of Greenwich.
function dateFromKey(key, fallback) {
    var parts = String(key || "").split("-");
    if (parts.length !== 3)
        return fallback;

    var year = parseInt(parts[0], 10);
    var month = parseInt(parts[1], 10);
    var day = parseInt(parts[2], 10);
    if (isNaN(year) || isNaN(month) || isNaN(day))
        return fallback;

    return new Date(year, month - 1, day);
}

// Noon, not midnight. Arithmetic anchored at midnight loses or gains a day in
// the two hours a year a daylight saving transition moves the clock across it.
function noonFromKey(key) {
    var date = dateFromKey(key, null);
    if (!date)
        return null;
    date.setHours(12, 0, 0, 0);
    return date;
}

// The day cursor's whole vocabulary: every arrow key and week jump is this
// function with a different delta.
function shiftDayKey(key, deltaDays) {
    var date = noonFromKey(key);
    if (!date)
        return String(key || "");
    date.setDate(date.getDate() + Math.round(Number(deltaDays) || 0));
    return keyForDate(date);
}

// The same day next month, or the last day of it when that month is shorter,
// so stepping from 31 January lands on 28 February rather than on 3 March.
function shiftMonthKey(key, deltaMonths) {
    var date = noonFromKey(key);
    if (!date)
        return String(key || "");

    var target = new Date(date.getFullYear(), date.getMonth() + Math.round(Number(deltaMonths) || 0), 1, 12);
    var lastDay = new Date(target.getFullYear(), target.getMonth() + 1, 0, 12).getDate();
    target.setDate(Math.min(date.getDate(), lastDay));
    return keyForDate(target);
}

function monthOfKey(key, fallback) {
    var date = dateFromKey(key, null);
    if (!date)
        return fallback;
    return {
        year: date.getFullYear(),
        month: date.getMonth()
    };
}

function coerceWeekStart(value) {
    if (value === undefined || value === null)
        return null;
    if (typeof value === "number")
        return isFinite(value) ? ((Math.round(value) % 7) + 7) % 7 : null;

    var text = String(value).replace(/^\s+|\s+$/g, "").toLowerCase();
    if (text === "")
        return null;

    for (var i = 0; i < WEEKDAY_NAMES.length; i++)
        if (WEEKDAY_NAMES[i] === text || WEEKDAY_NAMES[i].substr(0, 3) === text)
            return i;

    var parsed = parseInt(text, 10);
    return isFinite(parsed) ? ((parsed % 7) + 7) % 7 : null;
}

// The configured week start, falling back to the locale's own first day when
// the setting is missing or nonsense.
function normalisedWeekStart(value, fallback) {
    var configured = coerceWeekStart(value);
    if (configured !== null)
        return configured;
    var fallbackStart = coerceWeekStart(fallback);
    return fallbackStart === null ? 1 : fallbackStart;
}

function weekStartName(index) {
    return WEEKDAY_NAMES[normalisedWeekStart(index, 1)];
}

// The toggle flips between the two conventions people actually switch between.
// A calendar configured to any other start (Saturday, say) is drawn as it is
// and lands on Monday the first time it is toggled.
function toggledWeekStart(index) {
    return normalisedWeekStart(index, 1) === 1 ? 0 : 1;
}

function weekdayOrder(weekStart) {
    var start = normalisedWeekStart(weekStart, 1);
    var out = [];
    for (var i = 0; i < 7; i++)
        out.push((start + i) % 7);
    return out;
}

// ISO-8601 week number: the week owning the Thursday of that date's
// Monday-based week.
function isoWeek(year, month, day) {
    var date = new Date(Date.UTC(year, month, day));
    var weekday = date.getUTCDay() || 7;
    date.setUTCDate(date.getUTCDate() + 4 - weekday);
    var yearStart = new Date(Date.UTC(date.getUTCFullYear(), 0, 1));
    return Math.ceil(((date.getTime() - yearStart.getTime()) / MS_PER_DAY + 1) / 7);
}

// Always six rows of seven days, so the panel is exactly as tall in February
// as in August and walking through the year never moves it under the pointer.
//
// The day cursor is deliberately not part of this model. A model rebuilt on
// every cursor step destroys and recreates all 42 cells, including the one
// whose click handler is mid-flight; the view marks the cursor cell itself.
function monthGrid(year, month, weekStart, todayKey, eventIndex) {
    var start = normalisedWeekStart(weekStart, 1);
    var leading = (new Date(year, month, 1).getDay() - start + 7) % 7;
    var cursor = new Date(year, month, 1 - leading, 12);
    var today = String(todayKey || "");
    var weeks = [];

    for (var w = 0; w < 6; w++) {
        var days = [];
        var thursday = null;
        for (var d = 0; d < 7; d++) {
            var cellYear = cursor.getFullYear();
            var cellMonth = cursor.getMonth();
            var cellDay = cursor.getDate();
            var weekday = cursor.getDay();
            var key = dateKey(cellYear, cellMonth, cellDay);
            if (weekday === 4)
                thursday = {
                    year: cellYear,
                    month: cellMonth,
                    day: cellDay
                };
            days.push({
                key: key,
                year: cellYear,
                month: cellMonth,
                day: cellDay,
                weekday: weekday,
                inMonth: cellMonth === month && cellYear === year,
                weekend: weekday === 0 || weekday === 6,
                today: key === today,
                hasEvent: eventIndex ? !!eventIndex[key] : false,
                dots: eventIndex ? eventColours(eventIndex, key, 3) : []
            });
            cursor.setDate(cursor.getDate() + 1);
        }
        // Number every row by the ISO week owning its Thursday. That is the
        // definition itself for Monday-start weeks, and the only answer that
        // stays stable for the other starts, where a row straddles two ISO
        // weeks but shares all of Monday through Thursday with one of them.
        var anchor = thursday || days[0];
        weeks.push({
            week: isoWeek(anchor.year, anchor.month, anchor.day),
            days: days
        });
    }
    return weeks;
}

// Events. The panel renders whatever the sync wrote and knows nothing about
// where it came from.

var STALE_INTERVAL_MULTIPLIER = 4;

function indexEventsByDate(events) {
    var index = {};
    if (!events || !events.length)
        return index;
    for (var i = 0; i < events.length; i++) {
        var event = events[i];
        var key = event && event.dateKey;
        if (!key)
            continue;
        if (!index[key])
            index[key] = [];
        index[key].push(event);
    }
    return index;
}

function eventsForDateKey(index, key) {
    if (!index || !key)
        return [];
    return index[key] || [];
}

// Reading order for an agenda: all-day commitments frame the day, so they sit
// above the timed ones, and the rest is chronological. Ties break on title so
// two events starting together keep a stable order between rebuilds, since a
// list that reshuffles under the keyboard cursor moves the selection.
function sortedEventsForDateKey(index, key) {
    var events = eventsForDateKey(index, key).slice();
    events.sort(function (a, b) {
        if (!!a.allDay !== !!b.allDay)
            return a.allDay ? -1 : 1;
        var startA = Date.parse(a.start);
        var startB = Date.parse(b.start);
        if (isNaN(startA))
            startA = 0;
        if (isNaN(startB))
            startB = 0;
        if (startA !== startB)
            return startA - startB;
        return String(a.title || "").localeCompare(String(b.title || ""));
    });
    return events;
}

// The calendars a synced document mentions, each with the colour the sync
// resolved for it. Derived from the events themselves, so the panel needs no
// separate calendar list: it can only ever offer calendars there are events in.
function calendarsInDocument(doc) {
    var events = (doc && doc.events) || [];
    var byId = {};
    var ordered = [];

    for (var i = 0; i < events.length; i++) {
        var event = events[i];
        var id = event && event.calendarId;
        if (!id || byId[id])
            continue;
        byId[id] = true;
        ordered.push({
            id: id,
            name: event.calendarName || id,
            colour: event.color || ""
        });
    }

    ordered.sort(function (a, b) {
        return a.name.localeCompare(b.name);
    });
    return ordered;
}

function isCalendarHidden(hidden, calendarId) {
    if (!hidden || !hidden.length)
        return false;
    return hidden.indexOf(String(calendarId)) !== -1;
}

// Returns a new list rather than mutating, so the caller can hand the result
// straight to the settings writer without touching its own state in place.
function toggleHiddenCalendar(hidden, calendarId) {
    var id = String(calendarId);
    var next = [];
    var found = false;

    for (var i = 0; i < (hidden || []).length; i++) {
        if (String(hidden[i]) === id) {
            found = true;
            continue;
        }
        next.push(hidden[i]);
    }

    if (!found)
        next.push(id);
    return next;
}

// Google's "I am working from home" markers arrive as all-day events, so
// without this they eat a line of every single day while describing no
// commitment at all.
var NOISY_EVENT_TYPES = ["workingLocation"];

function isNoisyEventType(event) {
    var type = event && event.eventType;
    if (!type)
        return false;
    return NOISY_EVENT_TYPES.indexOf(String(type)) !== -1;
}

function isDeclined(event) {
    return !!event && String(event.responseStatus || "") === "declined";
}

function isOutOfOffice(event) {
    return !!event && String(event.eventType || "") === "outOfOffice";
}

function visibleEvents(events, hidden, options) {
    if (!events || !events.length)
        return [];

    var opts = options || {};
    var dropNoisy = opts.hideWorkingLocation !== false;
    var dropDeclined = opts.hideDeclined === true;

    var visible = [];
    for (var i = 0; i < events.length; i++) {
        var event = events[i];
        if (isCalendarHidden(hidden, event.calendarId))
            continue;
        if (dropNoisy && isNoisyEventType(event))
            continue;
        if (dropDeclined && isDeclined(event))
            continue;
        visible.push(event);
    }
    return visible;
}

// Only https is ever launched. A meeting link is supplied by whoever sent the
// invitation, so treating it as trusted input would be a mistake.
function safeUrl(url) {
    var text = String(url || "").trim();
    if (text.indexOf("https://") !== 0)
        return "";
    if (/[\s"'<>]/.test(text))
        return "";
    return text;
}

function meetingUrlFor(event) {
    return event ? safeUrl(event.meetingUrl) : "";
}

// The event's own page, used when there is nothing to join. Older files and
// third-party writers have no such field, which is why it is never assumed.
function eventUrlFor(event) {
    return event ? safeUrl(event.eventUrl) : "";
}

// How long before the start, and after the end, a meeting still counts as
// joinable. A Join button on next Tuesday's meeting is noise that dilutes the
// one that matters, so the affordance only appears around the actual time.
var JOIN_LEAD_MINUTES = 15;
var JOIN_GRACE_MINUTES = 15;

function isJoinableNow(event, nowMs, todayKey) {
    if (!meetingUrlFor(event))
        return false;

    // An all-day event has no useful clock window, so it stays joinable for
    // the whole day it belongs to.
    if (event.allDay)
        return event.dateKey === todayKey;

    var startMs = Date.parse(event.start);
    var endMs = Date.parse(event.end);
    if (isNaN(startMs))
        return false;
    if (isNaN(endMs) || endMs < startMs)
        endMs = startMs;

    var opensAt = startMs - JOIN_LEAD_MINUTES * 60 * 1000;
    var closesAt = endMs + JOIN_GRACE_MINUTES * 60 * 1000;
    return nowMs >= opensAt && nowMs <= closesAt;
}

// The next thing coming up.

var MINUTE_MS = 60 * 1000;
var DAY_MS = 24 * 60 * MINUTE_MS;

// All-day events are deliberately excluded. They start at midnight, so a
// countdown to one either reads as hours in the past or as tomorrow, and
// neither tells you anything you wanted to know.
function nextEvent(events, nowMs) {
    var best = null;
    var bestMs = null;

    for (var i = 0; i < (events || []).length; i++) {
        var event = events[i];
        if (!event || event.allDay)
            continue;

        var startMs = Date.parse(event.start);
        if (isNaN(startMs) || startMs < nowMs)
            continue;

        if (bestMs === null || startMs < bestMs) {
            bestMs = startMs;
            best = event;
        }
    }

    return best;
}

// The header's "what is next" line is scoped to today on purpose. Something
// eighteen hours out is tomorrow, and answering "what is next" with tomorrow
// is noise when a day's agenda is listed right beside it.
function nextEventToday(events, nowMs, todayKey) {
    var todays = [];
    for (var i = 0; i < (events || []).length; i++) {
        if (events[i] && events[i].dateKey === todayKey)
            todays.push(events[i]);
    }
    return nextEvent(todays, nowMs);
}

function millisUntil(event, nowMs) {
    if (!event)
        return null;
    var startMs = Date.parse(event.start);
    if (isNaN(startMs))
        return null;
    return startMs - nowMs;
}

// Returns null past a day out, which is the caller's signal to show nothing
// rather than a countdown nobody is acting on.
function formatCountdown(deltaMs) {
    if (deltaMs === null || isNaN(deltaMs) || deltaMs < 0 || deltaMs >= DAY_MS)
        return null;
    if (deltaMs < MINUTE_MS)
        return "now";

    var minutes = Math.floor(deltaMs / MINUTE_MS);
    if (minutes < 60)
        return "in " + minutes + "min";

    var hours = Math.floor(minutes / 60);
    var rest = minutes % 60;
    return rest === 0 ? "in " + hours + "h" : "in " + hours + "h " + rest + "min";
}

function eventColours(index, key, limit) {
    var events = eventsForDateKey(index, key);
    var colours = [];
    for (var i = 0; i < events.length; i++) {
        var colour = events[i].color;
        if (!colour || colours.indexOf(colour) !== -1)
            continue;
        colours.push(colour);
        if (limit > 0 && colours.length >= limit)
            break;
    }
    return colours;
}

// "missing" means there is nothing to show and the panel should say so rather
// than render an empty month that looks like a quiet week.
function syncState(doc, nowMs, intervalSeconds) {
    if (!doc || !doc.syncedAt)
        return "missing";

    var syncedMs = Date.parse(doc.syncedAt);
    if (isNaN(syncedMs))
        return "missing";

    var thresholdMs = intervalSeconds * STALE_INTERVAL_MULTIPLIER * 1000;
    return (nowMs - syncedMs) > thresholdMs ? "stale" : "ok";
}

if (typeof module !== "undefined") {
    module.exports = {
        dateKey: dateKey,
        keyForDate: keyForDate,
        dateFromKey: dateFromKey,
        shiftDayKey: shiftDayKey,
        shiftMonthKey: shiftMonthKey,
        monthOfKey: monthOfKey,
        normalisedWeekStart: normalisedWeekStart,
        weekStartName: weekStartName,
        toggledWeekStart: toggledWeekStart,
        weekdayOrder: weekdayOrder,
        isoWeek: isoWeek,
        monthGrid: monthGrid,
        indexEventsByDate: indexEventsByDate,
        eventsForDateKey: eventsForDateKey,
        sortedEventsForDateKey: sortedEventsForDateKey,
        calendarsInDocument: calendarsInDocument,
        isCalendarHidden: isCalendarHidden,
        toggleHiddenCalendar: toggleHiddenCalendar,
        visibleEvents: visibleEvents,
        isNoisyEventType: isNoisyEventType,
        isDeclined: isDeclined,
        isOutOfOffice: isOutOfOffice,
        safeUrl: safeUrl,
        meetingUrlFor: meetingUrlFor,
        eventUrlFor: eventUrlFor,
        isJoinableNow: isJoinableNow,
        nextEvent: nextEvent,
        nextEventToday: nextEventToday,
        millisUntil: millisUntil,
        formatCountdown: formatCountdown,
        eventColours: eventColours,
        syncState: syncState
    };
}
