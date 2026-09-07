// Covers the day-cursor arithmetic and agenda ordering this overlay adds on
// top of the calendar math it inherited. The inherited half is already tested
// in the plugin it came from; what is tested here is what is new or changed.
//
//   node --test tests/model.test.js

const test = require("node:test")
const assert = require("node:assert")

const Model = require("../Model.js")

test("shiftDayKey walks a day at a time", () => {
  assert.equal(Model.shiftDayKey("2026-09-05", 1), "2026-09-06")
  assert.equal(Model.shiftDayKey("2026-09-05", -1), "2026-09-04")
  assert.equal(Model.shiftDayKey("2026-09-05", 7), "2026-09-12")
  assert.equal(Model.shiftDayKey("2026-09-05", 0), "2026-09-05")
})

test("shiftDayKey crosses months and years", () => {
  assert.equal(Model.shiftDayKey("2026-09-30", 1), "2026-10-01")
  assert.equal(Model.shiftDayKey("2026-10-01", -1), "2026-09-30")
  assert.equal(Model.shiftDayKey("2026-12-31", 1), "2027-01-01")
  assert.equal(Model.shiftDayKey("2027-01-01", -7), "2026-12-25")
  assert.equal(Model.shiftDayKey("2024-02-28", 1), "2024-02-29")
  assert.equal(Model.shiftDayKey("2026-02-28", 1), "2026-03-01")
})

// The regression the noon anchor exists for: anchored at midnight, a step
// across a spring-forward or fall-back boundary lands on the wrong day.
test("shiftDayKey survives daylight saving transitions", () => {
  const previousZone = process.env.TZ
  process.env.TZ = "America/New_York"
  try {
    assert.equal(Model.shiftDayKey("2026-03-07", 1), "2026-03-08")
    assert.equal(Model.shiftDayKey("2026-03-08", 1), "2026-03-09")
    assert.equal(Model.shiftDayKey("2026-03-09", -1), "2026-03-08")
    assert.equal(Model.shiftDayKey("2026-11-01", 1), "2026-11-02")
    assert.equal(Model.shiftDayKey("2026-11-01", -1), "2026-10-31")
    assert.equal(Model.shiftDayKey("2026-03-01", 14), "2026-03-15")
  } finally {
    process.env.TZ = previousZone
  }
})

test("shiftDayKey returns the key unchanged when it cannot be read", () => {
  assert.equal(Model.shiftDayKey("", 1), "")
  assert.equal(Model.shiftDayKey("not-a-date", 1), "not-a-date")
})

test("shiftMonthKey keeps the day of the month", () => {
  assert.equal(Model.shiftMonthKey("2026-09-05", 1), "2026-10-05")
  assert.equal(Model.shiftMonthKey("2026-09-05", -1), "2026-08-05")
  assert.equal(Model.shiftMonthKey("2026-09-05", 12), "2027-09-05")
  assert.equal(Model.shiftMonthKey("2026-01-15", -1), "2025-12-15")
})

test("shiftMonthKey clamps to the last day of a shorter month", () => {
  assert.equal(Model.shiftMonthKey("2026-01-31", 1), "2026-02-28")
  assert.equal(Model.shiftMonthKey("2024-01-31", 1), "2024-02-29")
  assert.equal(Model.shiftMonthKey("2026-03-31", -1), "2026-02-28")
  assert.equal(Model.shiftMonthKey("2026-05-31", 1), "2026-06-30")
})

test("monthOfKey reads the month a cursor sits in", () => {
  assert.deepEqual(Model.monthOfKey("2026-09-05", null), { year: 2026, month: 8 })
  assert.deepEqual(Model.monthOfKey("2026-01-01", null), { year: 2026, month: 0 })
  assert.equal(Model.monthOfKey("garbage", null), null)
})

test("monthGrid marks today and nothing else", () => {
  const weeks = Model.monthGrid(2026, 8, 1, "2026-09-05", {})
  const days = weeks.reduce((all, week) => all.concat(week.days), [])

  const todayDays = days.filter(day => day.today)
  assert.equal(todayDays.length, 1)
  assert.equal(todayDays[0].key, "2026-09-05")

  // The day cursor is the view's business: a model that carried it would be
  // rebuilt on every cursor step, taking the cell whose click handler is
  // running with it.
  assert.ok(days.every(day => day.cursor === undefined))
})

test("monthGrid spans the days either side of the month", () => {
  const weeks = Model.monthGrid(2026, 8, 1, "2026-09-05", {})
  const days = weeks.reduce((all, week) => all.concat(week.days), [])

  assert.equal(days[0].key, "2026-08-31")
  assert.equal(days[0].inMonth, false)
  assert.equal(days[days.length - 1].key, "2026-10-11")
  assert.equal(days.filter(day => day.inMonth).length, 30)
})

test("monthGrid is always six rows of seven days", () => {
  for (let month = 0; month < 12; month++) {
    const weeks = Model.monthGrid(2026, month, 1, "", {})
    assert.equal(weeks.length, 6)
    weeks.forEach(week => assert.equal(week.days.length, 7))
  }
})

test("monthGrid dots a day that has events, in calendar order", () => {
  const index = Model.indexEventsByDate([
    { dateKey: "2026-09-07", color: "#16a765" },
    { dateKey: "2026-09-07", color: "#9a9cff" },
    { dateKey: "2026-09-07", color: "#16a765" }
  ])
  const days = Model.monthGrid(2026, 8, 1, "2026-09-05", index)
    .reduce((all, week) => all.concat(week.days), [])
  const seventh = days.find(day => day.key === "2026-09-07")

  assert.equal(seventh.hasEvent, true)
  assert.deepEqual(seventh.dots, ["#16a765", "#9a9cff"])
  assert.equal(days.find(day => day.key === "2026-09-08").hasEvent, false)
})

const AGENDA = [
  { id: "c", dateKey: "2026-09-05", allDay: false, start: "2026-09-05T14:00:00-04:00", title: "Standup" },
  { id: "a", dateKey: "2026-09-05", allDay: true, start: "2026-09-05T00:00:00-04:00", title: "Labor Day" },
  { id: "b", dateKey: "2026-09-05", allDay: false, start: "2026-09-05T09:30:00-04:00", title: "Dentist" },
  { id: "d", dateKey: "2026-09-05", allDay: false, start: "2026-09-05T14:00:00-04:00", title: "Airport run" }
]

test("sortedEventsForDateKey puts all-day first, then the clock", () => {
  const index = Model.indexEventsByDate(AGENDA)
  const ordered = Model.sortedEventsForDateKey(index, "2026-09-05").map(event => event.id)

  assert.deepEqual(ordered, ["a", "b", "d", "c"])
})

test("sortedEventsForDateKey leaves the caller's list alone", () => {
  const index = Model.indexEventsByDate(AGENDA)
  const before = index["2026-09-05"].map(event => event.id)
  Model.sortedEventsForDateKey(index, "2026-09-05")

  assert.deepEqual(index["2026-09-05"].map(event => event.id), before)
})

test("sortedEventsForDateKey answers an empty day with an empty list", () => {
  const index = Model.indexEventsByDate(AGENDA)
  assert.deepEqual(Model.sortedEventsForDateKey(index, "2026-09-06"), [])
  assert.deepEqual(Model.sortedEventsForDateKey(index, ""), [])
})

// The overlay opens meeting links with Qt.openUrlExternally, so anything that
// is not a plain https URL has to be refused before it gets there.
test("safeUrl passes https and refuses everything else", () => {
  assert.equal(Model.safeUrl("https://meet.google.com/abc-defg-hij"), "https://meet.google.com/abc-defg-hij")
  assert.equal(Model.safeUrl("http://meet.google.com/abc"), "")
  assert.equal(Model.safeUrl("file:///etc/passwd"), "")
  assert.equal(Model.safeUrl("https://example.com/a b"), "")
  assert.equal(Model.safeUrl(""), "")
  assert.equal(Model.safeUrl(null), "")
})
