import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "Model.js" as Model

// A summoned calendar: a month grid on the left, the selected day's agenda on
// the right, and a cursor that both the keyboard and the pointer drive.
//
// This is an overlay rather than a bar widget on purpose. The bar's calendar
// panel hangs off a bar button and reads as a glance; this one is called up by
// a hotkey with no pointer anywhere near it, so the day cursor, not the month,
// is the thing that moves, and every action it offers has a key.
//
// It reads the same file the calendar sync writes and knows nothing else about
// where the events came from.
Item {
  id: root

  // Injected by the shell when the plugin loads.
  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string pluginId: (manifest && manifest.id) || "oh.calendar"

  // The shell reads `opened` to decide what toggle() means.
  property bool opened: false

  // ---- Today, kept honest across midnight by the clock below so a panel left
  //      open overnight does not keep highlighting yesterday.
  property date today: new Date()
  readonly property string todayKey: Model.keyForDate(today)

  // Ticks every minute whether or not the day rolled over, which is what the
  // countdown and the Join windows need.
  property date nowTick: new Date()

  // ---- The cursor is the only navigation state there is. The month on
  //      screen, the agenda beside it and the highlighted cell are all read
  //      off this one key, so nothing can drift out of step with anything
  //      else.
  property string cursorKey: Model.keyForDate(new Date())

  readonly property var cursorMonth: Model.monthOfKey(cursorKey, { year: today.getFullYear(), month: today.getMonth() })
  readonly property date cursorDate: Model.dateFromKey(cursorKey, today)
  readonly property date viewDate: new Date(cursorMonth.year, cursorMonth.month, 1)
  readonly property bool cursorOnToday: cursorKey === todayKey

  // Which half of the card the keys are talking to: the grid, the agenda list
  // beside it, or the settings page that replaces both.
  property string focusSection: "grid"
  property int agendaIndex: 0
  property int settingsIndex: 0

  // ---- Events, read from whatever wrote the state file.
  property var eventDoc: null
  property var eventIndex: ({})
  property var visibleEventList: []
  property bool eventVersionMismatch: false

  // Matches the sync timer's interval. Model.syncState allows four of these to
  // elapse before calling the file stale, so one missed run stays quiet.
  readonly property int syncIntervalSeconds: 300

  readonly property string syncState: eventVersionMismatch
    ? "version"
    : Model.syncState(eventDoc, nowTick.getTime(), syncIntervalSeconds)

  readonly property var weekdays: Model.weekdayOrder(weekStart)
  readonly property var weeks: Model.monthGrid(cursorMonth.year, cursorMonth.month,
    weekStart, todayKey, eventIndex)

  readonly property var agendaEvents: Model.sortedEventsForDateKey(eventIndex, cursorKey)
  readonly property var upcomingEvent: Model.nextEventToday(visibleEventList, nowTick.getTime(), todayKey)
  readonly property string upcomingCountdown:
    Model.formatCountdown(Model.millisUntil(upcomingEvent, nowTick.getTime())) || ""

  readonly property var knownCalendars: Model.calendarsInDocument(eventDoc)

  // ---- Preferences. An overlay has no shell.json entry of its own to write
  //      into, so it keeps its own small file beside the sync's config.
  readonly property string settingsPath: home + "/.config/omarchy/calendar-panel.json"
  property string weekStartSetting: ""
  property var hiddenCalendars: []
  property bool showWorkingLocation: false
  property bool hideDeclined: false
  property bool settingsLoaded: false
  property bool settingsOpen: false

  // Unset falls through to the locale's own first day, so a fresh install
  // starts out matching the rest of the desktop rather than a hardcoded
  // convention.
  readonly property int weekStart: Model.normalizedWeekStart(weekStartSetting, Qt.locale().firstDayOfWeek)
  readonly property string nextWeekStartLabel: Qt.locale().dayName(Model.toggledWeekStart(weekStart), Locale.LongFormat)

  // The settings page is a flat list so one index can walk all of it: the
  // three switches first, then a row per calendar the events mention.
  readonly property var settingsRows: {
    var rows = [
      { kind: "weekStart", label: qsTr("Start weeks on Monday"), value: root.weekStart === 1 },
      { kind: "workingLocation", label: qsTr("Show working-location events"), value: root.showWorkingLocation },
      { kind: "declined", label: qsTr("Hide declined invitations"), value: root.hideDeclined }
    ]
    for (var i = 0; i < root.knownCalendars.length; i++) {
      var calendar = root.knownCalendars[i]
      rows.push({
        kind: "calendar",
        id: calendar.id,
        label: calendar.name,
        color: calendar.color,
        value: !Model.isCalendarHidden(root.hiddenCalendars, calendar.id)
      })
    }
    return rows
  }

  // ---- Theme. Summoned surfaces share the [menu] tokens with the launcher
  //      and the emoji picker, so a theme that styles one styles this too.
  readonly property color background: Color.menu.background
  readonly property color foreground: Color.menu.text
  readonly property color scrim: Color.menu.scrim
  readonly property color selectedBackground: Color.menu.selectedBackground
  readonly property color accent: Color.menu.selectedText
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", Color.menu.border, Math.max(1, Style.space(2)))
  readonly property string fontFamily: Style.font.menuFamily

  readonly property int cellWidth: Style.space(50)
  readonly property int cellHeight: Style.space(38)
  readonly property int cellSpacing: Style.space(2)
  readonly property int weekColumnWidth: Style.space(26)
  readonly property int gridWidth: weekColumnWidth + cellSpacing + 7 * cellWidth + 6 * cellSpacing
  readonly property int agendaWidth: Style.space(320)
  readonly property int paneGap: Style.space(20)

  // ---- Lifecycle. The shell calls open()/close(); everything else here is
  //      the panel's own business.

  function open(payloadJson) {
    // Summoning is a fresh question — "what is on today" — not a resumption of
    // wherever the cursor was left last time.
    root.goToToday()
    root.focusSection = "grid"
    root.settingsOpen = false
    root.opened = true
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  // Dismissal from inside the panel has to tell the shell too, or its
  // openPanelIds set keeps saying the panel is up and the next hotkey press
  // reads as a close.
  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("")
  }

  // ---- Navigation.

  function selectDay(key) {
    if (!key || key === root.cursorKey) return
    root.cursorKey = String(key)
  }

  function moveDay(deltaDays) {
    root.cursorKey = Model.shiftDayKey(root.cursorKey, deltaDays)
  }

  function moveMonth(deltaMonths) {
    root.cursorKey = Model.shiftMonthKey(root.cursorKey, deltaMonths)
  }

  function goToToday() {
    root.today = new Date()
    root.cursorKey = root.todayKey
  }

  function focusAgenda() {
    if (root.agendaEvents.length === 0) return
    root.focusSection = "agenda"
    root.agendaIndex = Math.max(0, Math.min(root.agendaIndex, root.agendaEvents.length - 1))
    agendaList.positionViewAtIndex(root.agendaIndex, ListView.Contain)
  }

  function focusGrid() {
    root.focusSection = "grid"
  }

  // One entry point per pointer gesture on a day, so a click is a single call
  // into this object rather than a sequence a delegate has to survive.
  function selectDayFromGrid(key) {
    root.selectDay(key)
    root.focusGrid()
  }

  function openDayAgenda(key) {
    root.selectDay(key)
    root.focusAgenda()
  }

  function moveAgenda(delta) {
    if (root.agendaEvents.length === 0) return
    var next = root.agendaIndex + delta
    root.agendaIndex = Math.max(0, Math.min(next, root.agendaEvents.length - 1))
    agendaList.positionViewAtIndex(root.agendaIndex, ListView.Contain)
  }

  function moveSettings(delta) {
    if (root.settingsRows.length === 0) return
    var next = root.settingsIndex + delta
    root.settingsIndex = Math.max(0, Math.min(next, root.settingsRows.length - 1))
  }

  function openSettings() {
    root.settingsOpen = true
    root.focusSection = "settings"
    root.settingsIndex = 0
  }

  function closeSettings() {
    root.settingsOpen = false
    root.focusSection = "grid"
  }

  function toggleSettings() {
    if (root.settingsOpen) root.closeSettings()
    else root.openSettings()
  }

  // ---- Opening things. Qt.openUrlExternally rather than a shell helper: a
  //      meeting link comes from whoever sent the invitation, so putting it
  //      through a shell would be a command injection. Model.safeUrl has
  //      already refused anything that is not plain https.

  function openExternally(url) {
    if (!url) return
    Qt.openUrlExternally(url)
    root.dismiss()
  }

  function openEvent(event) {
    root.openExternally(Model.eventUrlFor(event))
  }

  function joinMeeting(event) {
    root.openExternally(Model.meetingUrlFor(event))
  }

  function isJoinable(event) {
    return Model.isJoinableNow(event, root.nowTick.getTime(), root.todayKey)
  }

  // A live meeting is the one thing on a row worth more than the row itself,
  // so Enter joins it when there is one and opens the event page otherwise.
  function activateEvent(event) {
    if (root.isJoinable(event)) root.joinMeeting(event)
    else root.openEvent(event)
  }

  function activateAgendaCursor() {
    if (root.agendaIndex < 0 || root.agendaIndex >= root.agendaEvents.length) return
    root.activateEvent(root.agendaEvents[root.agendaIndex])
  }

  // ---- Preferences, read once on load and written back on every change.

  function applySettings(raw) {
    var parsed = null
    if (raw) {
      try { parsed = JSON.parse(raw) } catch (error) { parsed = null }
    }
    if (parsed) {
      root.weekStartSetting = parsed.weekStartDay === undefined || parsed.weekStartDay === null
        ? "" : String(parsed.weekStartDay)
      root.hiddenCalendars = Array.isArray(parsed.hiddenCalendars) ? parsed.hiddenCalendars.slice() : []
      root.showWorkingLocation = parsed.showWorkingLocation === true
      root.hideDeclined = parsed.hideDeclined === true
    }
    root.settingsLoaded = true
    root.rebuildIndex()
  }

  function persistSettings() {
    // Before the first read lands, a write would persist the defaults over
    // whatever the file actually holds.
    if (!root.settingsLoaded) return
    settingsFile.setText(JSON.stringify({
      version: 1,
      weekStartDay: root.weekStartSetting,
      hiddenCalendars: root.hiddenCalendars,
      showWorkingLocation: root.showWorkingLocation,
      hideDeclined: root.hideDeclined
    }, null, 2) + "\n")
  }

  function toggleWeekStart() {
    root.weekStartSetting = Model.weekStartSettingName(Model.toggledWeekStart(root.weekStart))
    root.persistSettings()
  }

  function toggleCalendar(calendarId) {
    root.hiddenCalendars = Model.toggleHiddenCalendar(root.hiddenCalendars, calendarId)
    root.persistSettings()
  }

  function toggleWorkingLocation() {
    root.showWorkingLocation = !root.showWorkingLocation
    root.persistSettings()
  }

  function toggleHideDeclined() {
    root.hideDeclined = !root.hideDeclined
    root.persistSettings()
  }

  function activateSettingsRow(row) {
    if (!row) return
    if (row.kind === "weekStart") root.toggleWeekStart()
    else if (row.kind === "workingLocation") root.toggleWorkingLocation()
    else if (row.kind === "declined") root.toggleHideDeclined()
    else if (row.kind === "calendar") root.toggleCalendar(row.id)
  }

  // ---- Events.

  function applyEvents(raw) {
    var doc = null
    var mismatch = false

    if (raw) {
      try {
        var parsed = JSON.parse(raw)
        if (parsed && parsed.version === 1) {
          doc = parsed
        } else if (parsed && parsed.version !== undefined) {
          // Written by a newer sync than this overlay understands. Say so
          // rather than render an empty month that reads as a quiet week.
          mismatch = true
        }
      } catch (error) {
        doc = null
      }
    }

    root.eventDoc = doc
    root.eventVersionMismatch = mismatch
    root.rebuildIndex()
  }

  function rebuildIndex() {
    var all = root.eventDoc ? root.eventDoc.events : []
    root.visibleEventList = Model.visibleEvents(all, root.hiddenCalendars, {
      hideWorkingLocation: !root.showWorkingLocation,
      hideDeclined: root.hideDeclined
    })
    root.eventIndex = Model.indexEventsByDate(root.visibleEventList)
  }

  // An empty day and a sync that never ran look identical unless we say which
  // one this is.
  function emptyDayMessage() {
    if (root.syncState === "missing")
      return qsTr("No calendar synced yet. Run: systemctl --user start omarchy-calendar-sync")
    if (root.syncState === "version")
      return qsTr("Events file was written by a newer sync than this panel understands.")
    if (root.syncState === "stale")
      return qsTr("Calendar may be out of date. Check: journalctl --user -u omarchy-calendar-sync")
    return qsTr("Nothing scheduled")
  }

  function weekdayLabel(weekday) {
    return String(Qt.locale().dayName(weekday, Locale.ShortFormat)).replace(/\.$/, "").toUpperCase()
  }

  function dimmed(factor) {
    return Qt.darker(root.foreground, factor)
  }

  // A list that shrank under the cursor would otherwise leave the selection
  // pointing past its end, and the agenda always opens at the top.
  onCursorKeyChanged: {
    root.agendaIndex = 0
    if (root.focusSection === "agenda" && root.agendaEvents.length === 0) root.focusGrid()
  }

  // watchChanges is the point of the whole thing: the sync rewrites this file
  // every few minutes and the panel has to follow it without the shell being
  // restarted.
  FileView {
    id: eventsFile
    path: root.home + "/.local/state/omarchy/calendar-events.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyEvents(text())
    onLoadFailed: root.applyEvents("")
    onFileChanged: reload()
  }

  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: false
    atomicWrites: true
    printErrors: false
    onLoaded: root.applySettings(text())
    // First run: the file does not exist yet. Without this the load never
    // completes, and persistSettings would then refuse to create it.
    onLoadFailed: root.applySettings("")
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    onDateChanged: {
      // Always, so countdowns and Join windows move even when the day has not.
      root.nowTick = clock.date
      if (Model.keyForDate(clock.date) === root.todayKey) return
      var followToday = root.cursorOnToday
      root.today = clock.date
      if (followToday) root.cursorKey = root.todayKey
    }
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    WlrLayershell.namespace: "omarchy-calendar-overlay"
    WlrLayershell.layer: WlrLayer.Overlay
    // Exclusive because this panel is summoned by a hotkey with the pointer
    // wherever it happened to be: nothing routes focus here on its own.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(panel.width - Style.gapsOut * 2,
        root.gridWidth + root.agendaWidth + root.paneGap + Style.spacing.panelPadding * 2)
      // Hugs the grid rather than standing at a fixed height: the grid is six
      // rows in every month, so the card is the same size all year without a
      // magic number, and an agenda longer than the grid scrolls instead of
      // stretching it.
      height: Math.min(panel.height - Style.gapsOut * 2,
        header.height + bodyPane.height + footer.height + layout.spacing * 2
          + card.contentTopInset + card.contentBottomInset)
      radius: Style.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.panelPadding

      // Swallow clicks on the card so they never reach the dismissal area
      // behind it.
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

      Item {
        id: keyCatcher
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        focus: true

        // BeforeItem so the arrow keys drive the cursor rather than being
        // eaten by the agenda list's own scrolling.
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (root.settingsOpen) {
            root.handleSettingsKey(event)
            return
          }
          if (root.focusSection === "agenda") {
            root.handleAgendaKey(event)
            return
          }
          root.handleGridKey(event)
        }

        Column {
          id: layout
          anchors.fill: parent
          spacing: Style.space(12)

          // ---- Header: the month being browsed, with what is next today on
          //      the right so the answer people summon this for is on screen
          //      before they have moved anything.
          Item {
            id: header
            width: parent.width
            height: Math.max(monthNav.height, headerRight.height)

            Row {
              id: monthNav
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅁"
                tooltipText: qsTr("Previous month")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.moveMonth(-1)
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                // Fixed width so the chevrons hold still between a "MAY 2026"
                // and a "SEPTEMBER 2026".
                width: Style.space(150)
                horizontalAlignment: Text.AlignHCenter
                text: Qt.formatDate(root.viewDate, "MMMM yyyy").toUpperCase()
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.letterSpacing: 1
                font.bold: true
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅂"
                tooltipText: qsTr("Next month")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.moveMonth(1)
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.cursorOnToday
                iconText: "󰥔"
                tooltipText: qsTr("Back to today")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.goToToday()
              }
            }

            Row {
              id: headerRight
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.upcomingEvent !== null
                width: Style.space(5)
                height: width
                radius: width / 2
                color: root.upcomingEvent ? root.upcomingEvent.color : "transparent"
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Style.space(260))
                text: root.upcomingEvent
                  ? root.upcomingEvent.title + "  " + root.upcomingCountdown
                  : qsTr("Nothing else today")
                color: root.upcomingEvent ? root.dimmed(1.2) : root.dimmed(1.9)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: root.settingsOpen ? "󰅖" : "󰒓"
                tooltipText: root.settingsOpen ? qsTr("Back to calendar") : qsTr("Settings")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.toggleSettings()
              }
            }
          }

          // ---- Body: grid and agenda side by side, or the settings page in
          //      place of both.
          Item {
            id: bodyPane
            width: parent.width
            // The grid sets the height; the agenda beside it gets whatever
            // that comes to, with a floor so a quiet month still leaves room
            // for a day's worth of events.
            height: Math.max(gridColumn.implicitHeight, Style.space(280))

            Row {
              visible: !root.settingsOpen
              anchors.fill: parent
              spacing: root.paneGap

              // ---- Month grid. Six rows always, so the card is exactly as
              //      tall in February as in August.
              Item {
                width: root.gridWidth
                height: parent.height

                // Wheeling over the grid steps months, which is what a pointer
                // reaches for before it finds the chevrons.
                WheelHandler {
                  onWheel: function(event) {
                    // Horizontal wheels and touchpad side-scrolls report
                    // y === 0; without this they would each read as "next
                    // month".
                    if (event.angleDelta.y === 0) return
                    root.moveMonth(event.angleDelta.y > 0 ? -1 : 1)
                  }
                }

                Column {
                  id: gridColumn
                  anchors.horizontalCenter: parent.horizontalCenter
                  spacing: root.cellSpacing

                  Row {
                    spacing: root.cellSpacing

                    // The week-number heading doubles as the week-start
                    // toggle. It is the one control here whose meaning is not
                    // self-evident, so it names the day the click switches to.
                    Rectangle {
                      width: root.weekColumnWidth
                      height: Style.space(18)
                      radius: Style.cornerRadius
                      color: weekStartHover.hovered ? root.selectedBackground : "transparent"

                      Text {
                        anchors.centerIn: parent
                        text: "W"
                        color: weekStartHover.hovered ? root.accent : root.dimmed(1.9)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.letterSpacing: 1
                        font.bold: true
                      }

                      // Handlers rather than a MouseArea, here and on every day
                      // cell below: a MouseArea accepts wheel events even with
                      // no onWheel handler, which would leave the month
                      // stepper's WheelHandler starved everywhere the grid is
                      // actually covered.
                      HoverHandler {
                        id: weekStartHover
                        cursorShape: Qt.PointingHandCursor
                      }

                      TapHandler {
                        onTapped: root.toggleWeekStart()
                      }

                      PanelToolTip {
                        visible: weekStartHover.hovered
                        text: qsTr("Start weeks on %1").arg(root.nextWeekStartLabel)
                        fontFamily: root.fontFamily
                      }
                    }

                    Repeater {
                      model: root.weekdays

                      Text {
                        required property var modelData
                        width: root.cellWidth
                        height: Style.space(18)
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: root.weekdayLabel(modelData)
                        color: root.dimmed(1.5)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.letterSpacing: 1
                        font.bold: true
                      }
                    }
                  }

                  Repeater {
                    model: root.weeks

                    Row {
                      required property var modelData
                      spacing: root.cellSpacing

                      Text {
                        width: root.weekColumnWidth
                        height: root.cellHeight
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData.week
                        color: root.dimmed(2.2)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }

                      Repeater {
                        model: modelData.days

                        Rectangle {
                          id: dayCell
                          required property var modelData

                          width: root.cellWidth
                          height: root.cellHeight
                          radius: Style.cornerRadius
                          // Today is outlined and the cursor is filled, so the
                          // two marks read as different things and can sit on
                          // the same cell without competing.
                          // The cursor mark is a binding on the cell, not a
                          // field of the model: see Model.monthGrid.
                          readonly property bool onCursor: dayCell.modelData.key === root.cursorKey
                          // The cursor is stated loudest while the keys are on
                          // the grid, since that is when it is what moves.
                          readonly property color cursorFill: root.focusSection === "grid"
                            ? Style.selectedFillFor(root.foreground, Color.accent)
                            : root.selectedBackground
                          readonly property color hoverFill: dayHover.hovered
                            ? root.selectedBackground
                            : "transparent"

                          color: dayCell.onCursor ? dayCell.cursorFill : dayCell.hoverFill
                          border.width: dayCell.modelData.today ? Style.spacing.hairline : 0
                          border.color: Style.normalBorderFor(root.foreground, Color.accent)

                          Text {
                            id: dayNumber
                            anchors.centerIn: parent
                            // Lifted just enough to clear the dots, and only on
                            // days that have any, so an empty month does not
                            // shift under the pointer.
                            anchors.verticalCenterOffset: dayCell.modelData.hasEvent ? -Style.space(3) : 0
                            text: dayCell.modelData.day
                            color: dayCell.modelData.inMonth
                              ? (dayCell.modelData.weekend ? root.dimmed(1.45) : root.foreground)
                              : root.dimmed(2.2)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.body
                            font.bold: dayCell.modelData.today
                          }

                          Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: dayNumber.bottom
                            anchors.topMargin: Style.space(1)
                            spacing: Style.space(1)
                            visible: dayCell.modelData.hasEvent

                            Repeater {
                              model: dayCell.modelData.dots

                              Rectangle {
                                required property var modelData
                                width: Style.space(4)
                                height: width
                                radius: width / 2
                                color: modelData
                                opacity: dayCell.modelData.inMonth ? 0.9 : 0.4
                              }
                            }
                          }

                          HoverHandler {
                            id: dayHover
                            cursorShape: Qt.PointingHandCursor
                          }

                          // A double tap also fires two single taps, which
                          // select the day this one is on — so the pair reads
                          // as "select, then step into the agenda".
                          TapHandler {
                            onTapped: root.selectDayFromGrid(dayCell.modelData.key)
                            onDoubleTapped: root.openDayAgenda(dayCell.modelData.key)
                          }
                        }
                      }
                    }
                  }
                }
              }

              // ---- The cursor day's agenda, headed by its own date: the
              //      cursor outlives a month step, and an undated list would
              //      then be a quiet lie.
              Item {
                width: parent.width - root.gridWidth - root.paneGap
                height: parent.height

                Column {
                  anchors.fill: parent
                  spacing: Style.space(6)

                  Row {
                    id: agendaHeader
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      text: Qt.formatDate(root.cursorDate, "dddd d MMMM").toUpperCase()
                      color: root.focusSection === "agenda" ? root.accent : root.dimmed(1.4)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.letterSpacing: 1
                      font.bold: true
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      visible: root.cursorOnToday
                      text: qsTr("TODAY")
                      color: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.letterSpacing: 1
                    }
                  }

                  ListView {
                    id: agendaList
                    width: parent.width
                    height: parent.height - parent.spacing - agendaHeader.height
                    model: root.agendaEvents
                    clip: true
                    spacing: Style.space(2)
                    boundsBehavior: Flickable.StopAtBounds
                    visible: root.agendaEvents.length > 0

                    delegate: Rectangle {
                      id: eventRow
                      required property var modelData
                      required property int index

                      readonly property bool selected: root.focusSection === "agenda" && index === root.agendaIndex
                      readonly property bool declined: Model.isDeclined(modelData)
                      readonly property bool joinable: root.isJoinable(modelData)
                      readonly property bool openable: Model.eventUrlFor(modelData) !== ""

                      width: agendaList.width
                      height: eventBody.height + Style.space(8)
                      radius: Style.cornerRadius
                      color: eventRow.selected
                        ? Style.selectedFillFor(root.foreground, Color.accent)
                        : (rowHover.hovered ? root.selectedBackground : "transparent")

                      HoverHandler {
                        id: rowHover
                        cursorShape: eventRow.openable ? Qt.PointingHandCursor : Qt.ArrowCursor
                      }

                      Rectangle {
                        id: joinButton
                        visible: eventRow.joinable
                        anchors.right: parent.right
                        anchors.rightMargin: Style.space(6)
                        anchors.verticalCenter: parent.verticalCenter
                        width: joinLabel.implicitWidth + Style.space(10)
                        height: joinLabel.implicitHeight + Style.space(4)
                        radius: height / 2
                        color: joinHover.hovered
                          ? Style.selectedStateColor(root.foreground, Color.accent)
                          : "transparent"
                        border.width: Style.spacing.hairline
                        border.color: joinHover.hovered ? "transparent" : root.dimmed(2.0)

                        HoverHandler {
                          id: joinHover
                          cursorShape: Qt.PointingHandCursor
                        }

                        // Declared on the button so the grab happens here and
                        // the row's own opener does not fire as well.
                        TapHandler {
                          gesturePolicy: TapHandler.ReleaseWithinBounds
                          onTapped: root.joinMeeting(eventRow.modelData)
                        }

                        Text {
                          id: joinLabel
                          anchors.centerIn: parent
                          text: qsTr("Join")
                          color: joinHover.hovered ? Color.background : root.dimmed(1.4)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                        }
                      }

                      Row {
                        id: eventBody
                        anchors.left: parent.left
                        anchors.leftMargin: Style.space(6)
                        anchors.right: eventRow.joinable ? joinButton.left : parent.right
                        anchors.rightMargin: Style.space(6)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(6)

                        // Deliberately here rather than on the row: it stops at
                        // the Join button's left edge, so the two hit areas
                        // cannot overlap and open two tabs from one click.
                        TapHandler {
                          enabled: eventRow.openable
                          onTapped: {
                            root.focusSection = "agenda"
                            root.agendaIndex = eventRow.index
                            root.openEvent(eventRow.modelData)
                          }
                        }

                        Rectangle {
                          width: Style.space(3)
                          height: eventLines.height
                          radius: width / 2
                          color: eventRow.declined
                            ? Qt.darker(eventRow.modelData.color, 2.2)
                            : eventRow.modelData.color
                        }

                        Text {
                          width: Style.space(46)
                          text: eventRow.modelData.allDay
                            ? qsTr("All day")
                            : Qt.formatDateTime(new Date(eventRow.modelData.start), "HH:mm")
                          color: root.dimmed(eventRow.declined ? 2.2 : 1.5)
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          font.strikeout: eventRow.declined
                        }

                        Column {
                          id: eventLines
                          width: eventBody.width - Style.space(58)
                          spacing: Style.space(1)

                          Text {
                            width: parent.width
                            text: eventRow.modelData.title
                            color: eventRow.declined ? root.dimmed(2.0) : root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.bodySmall
                            font.strikeout: eventRow.declined
                            elide: Text.ElideRight
                          }

                          Text {
                            width: parent.width
                            visible: text !== ""
                            text: {
                              if (eventRow.declined) return qsTr("Declined")
                              if (Model.isOutOfOffice(eventRow.modelData)) return qsTr("Out of office")
                              return eventRow.modelData.location
                            }
                            color: root.dimmed(1.9)
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                          }
                        }
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    visible: root.agendaEvents.length === 0
                    color: root.dimmed(1.9)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                    text: root.emptyDayMessage()
                  }
                }
              }
            }

            // ---- Settings, in place of the grid. Every row is the same
            //      shape, so one cursor walks the switches and the calendar
            //      list alike.
            Flickable {
              visible: root.settingsOpen
              anchors.fill: parent
              contentWidth: width
              contentHeight: settingsColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds

              Column {
                id: settingsColumn
                width: parent.width
                spacing: Style.space(2)

                Repeater {
                  model: root.settingsRows

                  Rectangle {
                    id: settingRow
                    required property var modelData
                    required property int index

                    readonly property bool selected: index === root.settingsIndex

                    width: settingsColumn.width
                    height: Style.spacing.popupRowHeight
                    radius: Style.cornerRadius
                    color: settingRow.selected
                      ? Style.selectedFillFor(root.foreground, Color.accent)
                      : (settingHover.hovered ? root.selectedBackground : "transparent")

                    HoverHandler {
                      id: settingHover
                      cursorShape: Qt.PointingHandCursor
                    }

                    TapHandler {
                      onTapped: {
                        root.settingsIndex = settingRow.index
                        root.activateSettingsRow(settingRow.modelData)
                      }
                    }

                    Row {
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(8)

                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: settingRow.modelData.kind === "calendar"
                        width: Style.space(8)
                        height: width
                        radius: width / 2
                        color: settingRow.modelData.color || root.foreground
                        opacity: settingRow.modelData.value ? 1.0 : 0.35
                      }

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: settingRow.modelData.label
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                      }
                    }

                    Text {
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(10)
                      anchors.verticalCenter: parent.verticalCenter
                      text: settingRow.modelData.value ? "󰄲" : "󰄱"
                      color: settingRow.modelData.value ? root.accent : root.dimmed(1.9)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.icon
                    }
                  }
                }
              }
            }
          }

          // ---- Key legend. The panel is summoned by a hotkey, so the keys
          //      that drive it have to be visible where the pointer never
          //      goes.
          Item {
            id: footer
            width: parent.width
            height: legend.implicitHeight

            Text {
              id: legend
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - syncLabel.width - Style.space(12)
              color: root.dimmed(2.0)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              text: {
                if (root.settingsOpen)
                  return qsTr("↑↓ move   ↵ toggle   s back   esc close")
                if (root.focusSection === "agenda")
                  return qsTr("↑↓ event   ↵ open or join   o open   tab grid   esc back")
                return qsTr("←↓↑→ day   []  month   {} year   t today   ↵ agenda   w week start   s settings   esc close")
              }
            }

            Text {
              id: syncLabel
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              color: root.syncState === "ok" ? root.dimmed(2.0) : Color.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              text: root.eventDoc && root.eventDoc.syncedAt
                ? qsTr("synced %1").arg(Qt.formatDateTime(new Date(root.eventDoc.syncedAt), "d MMM HH:mm"))
                : qsTr("not synced")
            }
          }
        }
      }
    }
  }

  // ---- Key handling, one function per section so each stays readable.

  function handleGridKey(event) {
    if (event.key === Qt.Key_Escape) { root.dismiss(); event.accepted = true; return }
    if (event.key === Qt.Key_Left || event.text === "h") { root.moveDay(-1); event.accepted = true; return }
    if (event.key === Qt.Key_Right || event.text === "l") { root.moveDay(1); event.accepted = true; return }
    if (event.key === Qt.Key_Up || event.text === "k") { root.moveDay(-7); event.accepted = true; return }
    if (event.key === Qt.Key_Down || event.text === "j") { root.moveDay(7); event.accepted = true; return }
    if (event.key === Qt.Key_PageUp) { root.moveMonth(-1); event.accepted = true; return }
    if (event.key === Qt.Key_PageDown) { root.moveMonth(1); event.accepted = true; return }
    if (event.key === Qt.Key_Home) { root.goToToday(); event.accepted = true; return }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { root.focusAgenda(); event.accepted = true; return }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      root.focusAgenda(); event.accepted = true; return
    }
    if (event.text === "[") { root.moveMonth(-1); event.accepted = true; return }
    if (event.text === "]") { root.moveMonth(1); event.accepted = true; return }
    if (event.text === "{") { root.moveMonth(-12); event.accepted = true; return }
    if (event.text === "}") { root.moveMonth(12); event.accepted = true; return }
    if (event.text === "t" || event.text === "T") { root.goToToday(); event.accepted = true; return }
    if (event.text === "w" || event.text === "W") { root.toggleWeekStart(); event.accepted = true; return }
    if (event.text === "s" || event.text === "S") { root.openSettings(); event.accepted = true; return }
  }

  function handleAgendaKey(event) {
    // Escape walks back one step at a time rather than closing outright: the
    // agenda is a place you stepped into, so it is a place you step out of.
    if (event.key === Qt.Key_Escape) { root.focusGrid(); event.accepted = true; return }
    if (event.key === Qt.Key_Up || event.text === "k") { root.moveAgenda(-1); event.accepted = true; return }
    if (event.key === Qt.Key_Down || event.text === "j") { root.moveAgenda(1); event.accepted = true; return }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
        || event.key === Qt.Key_Left || event.text === "h") {
      root.focusGrid(); event.accepted = true; return
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.activateAgendaCursor(); event.accepted = true; return
    }
    if (event.text === "o" || event.text === "O") {
      if (root.agendaIndex >= 0 && root.agendaIndex < root.agendaEvents.length)
        root.openEvent(root.agendaEvents[root.agendaIndex])
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_PageUp) { root.focusGrid(); root.moveMonth(-1); event.accepted = true; return }
    if (event.key === Qt.Key_PageDown) { root.focusGrid(); root.moveMonth(1); event.accepted = true; return }
    if (event.text === "t" || event.text === "T") { root.focusGrid(); root.goToToday(); event.accepted = true; return }
    if (event.text === "s" || event.text === "S") { root.openSettings(); event.accepted = true; return }
  }

  function handleSettingsKey(event) {
    if (event.key === Qt.Key_Escape) { root.closeSettings(); event.accepted = true; return }
    if (event.key === Qt.Key_Up || event.text === "k") { root.moveSettings(-1); event.accepted = true; return }
    if (event.key === Qt.Key_Down || event.text === "j") { root.moveSettings(1); event.accepted = true; return }
    if (event.key === Qt.Key_Tab) { root.moveSettings(1); event.accepted = true; return }
    if (event.key === Qt.Key_Backtab) { root.moveSettings(-1); event.accepted = true; return }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      root.activateSettingsRow(root.settingsRows[root.settingsIndex])
      event.accepted = true
      return
    }
    if (event.text === "s" || event.text === "S") { root.closeSettings(); event.accepted = true; return }
  }
}
