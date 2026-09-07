# Calendar overlay (`oh.calendar`)

A month calendar summoned by a hotkey: the grid on the left, the selected day's
agenda on the right, and a cursor that the keyboard drives as well as the
pointer.

`SUPER + SHIFT + C` toggles it.

It is an Omarchy shell **overlay** plugin, so it lives inside the running
`omarchy-shell` process and costs nothing until it is summoned.

## What it shows

- A six-row month grid with ISO week numbers and a coloured dot per calendar
  that has an event that day
- The cursor day's agenda, all-day events first and the rest by start time
- A **Join** button on a meeting with a video link, from 15 minutes before the
  start until 15 minutes after the end
- What is next today, with a live countdown, in the header
- Declined invitations struck through, Google's working-location markers hidden
  by default
- When the calendar was last synced, in the footer, and what to run when it
  never was

## Keys

| Section  | Key                               | What it does                                             |
| -------- | --------------------------------- | -------------------------------------------------------- |
| Grid     | `←` `↓` `↑` `→` / `h` `j` `k` `l` | Move the day cursor by a day or a week                   |
| Grid     | `[` `]` / `PgUp` `PgDn`           | Previous, next month                                     |
| Grid     | `{` `}`                           | Previous, next year                                      |
| Grid     | `t` / `Home`                      | Back to today                                            |
| Grid     | `↵` / `Tab`                       | Into the day's agenda                                    |
| Grid     | `w`                               | Start weeks on Monday or Sunday                          |
| Grid     | `s`                               | Settings                                                 |
| Grid     | `Esc`                             | Close                                                    |
| Agenda   | `↑` `↓` / `k` `j`                 | Move over the day's events                               |
| Agenda   | `↵`                               | Join the meeting if it is live, otherwise open the event |
| Agenda   | `o`                               | Open the event, even while it is joinable                |
| Agenda   | `Tab` / `h` / `Esc`               | Back to the grid                                         |
| Settings | `↑` `↓`, `↵`                      | Move, toggle                                             |
| Settings | `s` / `Esc`                       | Back to the calendar                                     |

The pointer does all of it too: click a day to select it, double-click to jump
into its agenda, wheel over the grid to step months, click an event to open it,
click **W** to switch the week start.

## Where the events come from

The overlay reads one file and renders it:

```
~/.local/state/omarchy/calendar-events.json
```

It has no idea Google exists. On this machine that file is written every five
minutes by the `omarchy-calendar-sync` timer, which reads Google Calendar
through `gws` using the credentials in `~/.config/gws-omarchy-calendar`. The
timer, the sync and its setup script belong to the `tmn73.calendar` plugin; this
overlay is only another reader of the same file, and the two can be installed
together.

```bash
systemctl --user list-timers omarchy-calendar-sync.timer
journalctl --user -u omarchy-calendar-sync -f
```

Any other writer of that file works just as well: khal, vdirsyncer, Nextcloud,
an ICS feed, a script of your own. The format is documented in the
`tmn73.calendar` README.

## Settings

Press `s`, or click the gear. Everything on that page is stored in
`~/.config/omarchy/calendar-panel.json`:

| Setting                      | Effect                                          |
| ---------------------------- | ----------------------------------------------- |
| Start weeks on Monday        | Off starts the week on Sunday                   |
| Show working-location events | Google's work-from-home markers, off by default |
| Hide declined invitations    | On drops them, off lists them struck through    |
| One row per calendar         | Hide or show that calendar's events             |

Hiding a calendar is instant and changes nothing about what the sync fetches, so
bringing one back does not wait for the next run.

## Install

The plugin directory is the install:

```bash
omarchy-shell shell rescanPlugins
omarchy plugin enable oh.calendar
```

Then bind it, in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + C", "Calendar", "omarchy-shell shell toggle oh.calendar")
```

## Development

```bash
node --test tests/model.test.js
```

`Model.js` holds every piece of date and event math and loads under node
precisely so it can be tested there. `Calendar.qml` is not unit tested: a
Quickshell overlay needs a live shell to render, and building that harness would
cost more than it catches.

Saving any file under `~/.config/omarchy/plugins/` reloads plugin code;
`omarchy restart shell` is the reliable way to be sure a QML edit took.

## License

MIT. `Model.js` is derived from the `Model.js` of the `tmn73.calendar` plugin,
also MIT, itself derived from Omarchy's built-in clock plugin.
