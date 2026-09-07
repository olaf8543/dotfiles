# Local fork notes

This plugin is a personal, unversioned copy. Its `.git` checkout was removed on
purpose, so `omarchy plugin update` skips it and never overwrites the changes
below.

## Provenance

- Upstream: <https://github.com/Pnkm0nK/Omodoro>
- Forked at: `381864e1c28337c9bd2b555bcc5a85d293fa43f0` (2026-08-23), `main`
- Detached from git: 2026-09-01

## Local change: one pomodoro shared by all monitors

Omarchy builds a bar per monitor, so upstream's `BarWidget.qml` is instantiated
once per screen and each instance loaded its own `Panel.qml` with its own
`Timer` — three independent pomodoros sharing only the state file on disk.

The timer now lives in a plugin service, which the shell instantiates exactly
once per session:

- `Service.qml` (new) owns the countdown, mode, session count, tasks, stats,
  settings, persistence and notifications.
- `Panel.qml` is a pure view. Read-only mirrors bind to the service; every
  control calls into it. Only `showStats` / `showSettings` / `showTasks` stay
  per-monitor, so opening settings on one screen leaves the others alone.
- `BarWidget.qml` reads the bar label and icon colour from the service.
- `manifest.json` declares kind `service` and the `Service.qml` entry point.

Side effect: a finished session now records one stat and raises one
notification, instead of one per display.

## Re-syncing with upstream

Nothing here depends on the git history; a fresh `git clone` of the URL above
recovers it. To pull upstream work in, clone it elsewhere, diff against these
files, and port by hand — do not re-add a `.git` here, or plugin updates will
start clobbering this again.
