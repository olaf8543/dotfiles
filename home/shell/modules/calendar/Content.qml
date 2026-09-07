pragma ComponentBehavior: Bound

import "../../utils/scripts/calendar.js" as Cal
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The calendar panel: a month on the left, the cursor day's agenda on the
// right, and one cursor that the keyboard and the pointer both drive.
//
// The cursor is the only navigation state there is. The month drawn, the
// agenda beside it and the highlighted cell are all read off this one day key,
// so nothing can drift out of step with anything else.
Item {
    id: root

    required property ScreenState screenState
    required property real maxHeight
    required property real maxWidth

    readonly property int padding: Tokens.padding.large

    property string cursorKey: Cal.keyForDate(new Date())

    // Which half of the panel the keys are talking to: the grid, or the agenda
    // list beside it.
    property string focusSection: "grid"
    property int agendaIndex: 0

    property bool settingsOpen: false
    property int settingsIndex: 0

    readonly property date now: Time.date
    readonly property double nowMs: now.getTime()
    readonly property string todayKey: Cal.keyForDate(now)

    readonly property var events: CalendarData.eventsOn(cursorKey)
    readonly property var upcoming: CalendarData.nextToday(nowMs, todayKey)
    readonly property string countdown: Cal.formatCountdown(Cal.millisUntil(upcoming, nowMs)) ?? ""

    readonly property string syncState: CalendarData.state(nowMs)

    // The settings page is a flat list so one cursor walks all of it: the
    // three switches first, then a row per calendar the events mention.
    readonly property var settingsRows: [
        {
            kind: "weekStart",
            label: qsTr("Start weeks on Monday"),
            value: CalendarData.weekStart === 1
        },
        {
            kind: "workingLocation",
            label: qsTr("Show working-location events"),
            value: CalendarData.showWorkingLocation
        },
        {
            kind: "declined",
            label: qsTr("Hide declined invitations"),
            value: CalendarData.hideDeclined
        },
        ...CalendarData.calendars.map(cal => ({
                    kind: "calendar",
                    id: cal.id,
                    label: cal.name,
                    colour: cal.colour,
                    value: !CalendarData.isHidden(cal.id)
                }))]

    // An empty day and a sync that never ran look identical unless the panel
    // says which one this is.
    readonly property string emptyMessage: {
        if (syncState === "missing")
            return qsTr("No calendar synced yet. Run: systemctl --user start omarchy-calendar-sync");
        if (syncState === "version")
            return qsTr("Events file was written by a newer sync than this panel understands.");
        if (syncState === "stale")
            return qsTr("Calendar may be out of date. Check: journalctl --user -u omarchy-calendar-sync");
        return qsTr("Nothing scheduled");
    }

    function close(): void {
        screenState.calendar = false;
    }

    function selectDay(key: string): void {
        if (key && key !== cursorKey)
            cursorKey = key;
    }

    function moveDay(days: int): void {
        cursorKey = Cal.shiftDayKey(cursorKey, days);
    }

    function moveMonth(months: int): void {
        cursorKey = Cal.shiftMonthKey(cursorKey, months);
    }

    function goToToday(): void {
        cursorKey = todayKey;
    }

    function focusGrid(): void {
        focusSection = "grid";
    }

    function focusAgenda(): void {
        if (events.length === 0)
            return;
        focusSection = "agenda";
        agendaIndex = Math.max(0, Math.min(agendaIndex, events.length - 1));
    }

    function moveAgenda(delta: int): void {
        if (events.length === 0)
            return;
        agendaIndex = Math.max(0, Math.min(agendaIndex + delta, events.length - 1));
    }

    // One entry point per pointer gesture on a day, so a click is a single
    // call rather than a sequence a delegate has to survive.
    function pickDay(key: string): void {
        selectDay(key);
        focusGrid();
    }

    function openDay(key: string): void {
        selectDay(key);
        focusAgenda();
    }

    // Qt.openUrlExternally rather than a shell helper: a meeting link comes
    // from whoever sent the invitation, so putting it through a shell would be
    // a command injection. Cal.safeUrl has already refused anything that is
    // not plain https.
    function launch(url: string): void {
        if (!url)
            return;
        Qt.openUrlExternally(url);
        close();
    }

    function openEvent(index: int): void {
        launch(Cal.eventUrlFor(events[index]));
    }

    function joinEvent(index: int): void {
        launch(Cal.meetingUrlFor(events[index]));
    }

    // A live meeting is the one thing on a row worth more than the row itself,
    // so Enter joins it when there is one and opens the event page otherwise.
    function activateEvent(index: int): void {
        const event = events[index];
        if (!event)
            return;
        if (Cal.isJoinableNow(event, nowMs, todayKey))
            joinEvent(index);
        else
            openEvent(index);
    }

    function toggleSettings(): void {
        settingsOpen = !settingsOpen;
        settingsIndex = 0;
    }

    function applySettingsRow(row: var): void {
        if (!row)
            return;
        if (row.kind === "weekStart")
            CalendarData.toggleWeekStart();
        else if (row.kind === "workingLocation")
            CalendarData.toggleWorkingLocation();
        else if (row.kind === "declined")
            CalendarData.toggleDeclined();
        else if (row.kind === "calendar")
            CalendarData.toggleCalendar(row.id);
    }

    function handleKey(event: var): void {
        if (settingsOpen)
            handleSettingsKey(event);
        else if (focusSection === "agenda")
            handleAgendaKey(event);
        else
            handleGridKey(event);
    }

    function handleGridKey(event: var): void {
        event.accepted = true;

        if (event.key === Qt.Key_Escape)
            close();
        else if (event.key === Qt.Key_Left || event.text === "h")
            moveDay(-1);
        else if (event.key === Qt.Key_Right || event.text === "l")
            moveDay(1);
        else if (event.key === Qt.Key_Up || event.text === "k")
            moveDay(-7);
        else if (event.key === Qt.Key_Down || event.text === "j")
            moveDay(7);
        else if (event.key === Qt.Key_PageUp || event.text === "[")
            moveMonth(-1);
        else if (event.key === Qt.Key_PageDown || event.text === "]")
            moveMonth(1);
        else if (event.text === "{")
            moveMonth(-12);
        else if (event.text === "}")
            moveMonth(12);
        else if (event.key === Qt.Key_Home || event.text === "t" || event.text === "T")
            goToToday();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab || event.key === Qt.Key_Space)
            focusAgenda();
        else if (event.text === "w" || event.text === "W")
            CalendarData.toggleWeekStart();
        else if (event.text === "s" || event.text === "S")
            toggleSettings();
        else
            event.accepted = false;
    }

    function handleAgendaKey(event: var): void {
        event.accepted = true;

        // Escape walks back one step at a time: the agenda is a place you
        // stepped into, so it is a place you step out of.
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Tab || event.key === Qt.Key_Left || event.text === "h")
            focusGrid();
        else if (event.key === Qt.Key_Up || event.text === "k")
            moveAgenda(-1);
        else if (event.key === Qt.Key_Down || event.text === "j")
            moveAgenda(1);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            activateEvent(agendaIndex);
        else if (event.text === "o" || event.text === "O")
            openEvent(agendaIndex);
        else if (event.key === Qt.Key_PageUp) {
            focusGrid();
            moveMonth(-1);
        } else if (event.key === Qt.Key_PageDown) {
            focusGrid();
            moveMonth(1);
        } else if (event.text === "t" || event.text === "T") {
            focusGrid();
            goToToday();
        } else if (event.text === "s" || event.text === "S")
            toggleSettings();
        else
            event.accepted = false;
    }

    function handleSettingsKey(event: var): void {
        event.accepted = true;

        if (event.key === Qt.Key_Escape || event.text === "s" || event.text === "S")
            toggleSettings();
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || event.text === "k")
            settingsIndex = Math.max(0, settingsIndex - 1);
        else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || event.text === "j")
            settingsIndex = Math.min(settingsRows.length - 1, settingsIndex + 1);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
            applySettingsRow(settingsRows[settingsIndex]);
        else
            event.accepted = false;
    }

    // The month is a fixed six rows, so the panel has a natural size and only
    // needs the screen's limits as a cap.
    implicitWidth: Math.min(maxWidth, layout.implicitWidth + padding * 2)
    implicitHeight: Math.min(maxHeight, layout.implicitHeight + padding * 2)

    focus: true
    Keys.onPressed: event => root.handleKey(event)

    // A panel that is up is a panel being typed at.
    Component.onCompleted: forceActiveFocus()

    // A day whose events changed under the cursor must not leave the selection
    // pointing past the end of the list.
    onCursorKeyChanged: {
        agendaIndex = 0;
        if (focusSection === "agenda" && events.length === 0)
            focusGrid();
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.padding
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            // What is next is scoped to today on purpose: something eighteen
            // hours out is tomorrow, and the agenda is right there.
            StyledRect {
                Layout.alignment: Qt.AlignVCenter
                visible: !!root.upcoming

                implicitWidth: upcomingRow.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: upcomingRow.implicitHeight + Tokens.padding.extraSmall * 2

                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainer

                RowLayout {
                    id: upcomingRow

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    StyledRect {
                        Layout.alignment: Qt.AlignVCenter

                        implicitWidth: 6
                        implicitHeight: 6
                        radius: Tokens.rounding.full
                        color: root.upcoming?.color ?? "transparent"
                    }

                    StyledText {
                        Layout.maximumWidth: 260
                        text: root.upcoming?.title ?? ""
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: root.countdown
                        font: Tokens.font.label.small
                        color: Colours.palette.m3primary
                    }
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: Tokens.padding.small
                visible: !root.upcoming
                text: qsTr("Nothing else today")
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
            }

            Item {
                Layout.fillWidth: true
            }

            IconButton {
                icon: root.settingsOpen ? "close" : "tune"
                type: root.settingsOpen ? IconButton.Tonal : IconButton.Text
                font: Tokens.font.icon.builders.small.build()
                padding: Tokens.padding.small
                isRound: true
                onClicked: root.toggleSettings()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Tokens.spacing.medium

            Card {
                Layout.alignment: Qt.AlignTop

                implicitWidth: monthView.implicitWidth + Tokens.padding.large * 2
                implicitHeight: monthView.implicitHeight + Tokens.padding.large * 2

                MonthView {
                    id: monthView

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large

                    cursorKey: root.cursorKey
                    todayKey: root.todayKey
                    index: CalendarData.index
                    focused: root.focusSection === "grid" && !root.settingsOpen
                    onDayPicked: key => root.pickDay(key)
                    onDayOpened: key => root.openDay(key)
                    onMonthStepped: delta => root.moveMonth(delta)
                    onTodayRequested: root.goToToday()
                }
            }

            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                // Wide enough for an event's title beside its time without
                // eliding the half of it that says which meeting it is.
                Layout.minimumWidth: 420

                implicitHeight: monthView.implicitHeight + Tokens.padding.large * 2

                Agenda {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large

                    visible: !root.settingsOpen
                    cursorKey: root.cursorKey
                    todayKey: root.todayKey
                    nowMs: root.nowMs
                    events: root.events
                    selectedIndex: root.agendaIndex
                    focused: root.focusSection === "agenda"
                    emptyMessage: root.emptyMessage
                    onEventOpened: index => root.openEvent(index)
                    onEventJoined: index => root.joinEvent(index)
                }

                SettingsView {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large

                    visible: root.settingsOpen
                    rows: root.settingsRows
                    selectedIndex: root.settingsIndex
                    onRowToggled: index => {
                        root.settingsIndex = index;
                        root.applySettingsRow(root.settingsRows[index]);
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: {
                    if (root.settingsOpen)
                        return qsTr("j k move   enter toggle   s back");
                    if (root.focusSection === "agenda")
                        return qsTr("j k event   enter open or join   o open   tab grid   esc back");
                    return qsTr("h j k l day   [ ] month   t today   enter agenda   w week start   s settings");
                }
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
                elide: Text.ElideRight
            }

            StyledText {
                text: CalendarData.syncedAt ? qsTr("synced %1").arg(Qt.formatDateTime(CalendarData.syncedAt, "d MMM HH:mm")) : qsTr("not synced")
                font: Tokens.font.label.small
                color: root.syncState === "ok" ? Colours.palette.m3outline : Colours.palette.m3error
            }
        }
    }

    component Card: StyledRect {
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.extraLarge
    }
}
