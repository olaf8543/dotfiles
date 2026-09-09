# Caelestia shell, omarchified

The caelestia Quickshell shell (built from `~/shell`, working tree patched) runs
beside omarchy-shell. Set up 2026-09-02.

## Who does what now

| Function                                                                                        | Owner                                                      |
| ----------------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| Bar (left edge, clock mid-bar, no active-window title), popouts, tray                           | caelestia                                                  |
| Dashboard (calendar/media/resources/weather/**agents**)                                         | caelestia (`drawers toggle dashboard`, SUPER+CTRL+ALT+D)   |
| Notifications (popups + history)                                                                | caelestia (owns the DBus name)                             |
| Notification center                                                                             | caelestia sidebar (SUPER+SHIFT+ALT+comma, top-right hover) |
| OSD (volume/brightness)                                                                         | caelestia                                                  |
| Session/power drawer                                                                            | caelestia (bar power button, SUPER+ESCAPE, XF86PowerOff)   |
| App launcher (SUPER+SPACE)                                                                      | caelestia launcher (omarchy menu pages via `>` actions)    |
| Google Tasks board (SUPER+R)                                                                    | caelestia tasks panel (`drawers toggle tasks`)             |
| SUPER+SHIFT+A/B/W hardware panels                                                               | caelestia detached nexus pages (`popouts toggle <mode>`)   |
| Omarchy menu (SUPER+SHIFT+SPACE), lock, idle, polkit, wallpaper, themes, clipboard, screenshots | omarchy-shell (unchanged)                                  |

## Pieces

- `~/.local/bin/caelestia-shell-omarchy` — launcher (env + `qs -p ~/shell`),
  started from `~/.config/hypr/autostart.lua`. Guarded against double starts.
- `~/.local/bin/omarchy-caelestia-scheme` — theme bridge: maps the active
  omarchy theme's `colors.toml` onto caelestia's Material 3 scheme and writes
  `~/.local/state/caelestia/scheme.json` (hot-reloaded). Installed as an omarchy
  `theme-set` hook, also run at shell launch.
- `~/.config/caelestia/shell.json` — disables caelestia's lock,
  background/wallpaper, utilities drawer, idle actions, battery warnings
  (omarchy owns all of those). The caelestia launcher is ENABLED and is the one
  launcher (since 2026-09-03).
- `~/.config/omarchy/shell.json` — `disabledPlugins`: `omarchy.notifications`,
  `omarchy.osd`.
- Omarchy bar hidden via the `bar-off` toggle flag
  (`omarchy-toggle bar-off on`); SUPER+ALT+SPACE still toggles it back.
- `~/.config/hypr/bindings.lua` — same keys, repointed commands:
  - SUPER+comma family → `qs -p ~/shell ipc call notifs …` (dismissOne /
    dismissAllPopups / toggleDnd / invokeLast) and SUPER+SHIFT+ALT+comma →
    `drawers toggle sidebar`.
  - XF86MonBrightness keys → `qs -p ~/shell ipc call brightness setFor eDP-1 …`
    (externals have no working DDC through the dock; caelestia cannot see
    brightnessctl changes made behind its back).
- QML patches in `~/shell` (working tree, not committed): per-monitor named
  workspaces in the bar (same model and slot count as your SUPER+N keys), notifs
  compat IPC, `setMode` resyncs the bridge instead of calling the caelestia CLI.
  `git -C ~/shell diff` shows the full delta.
- 2026-09-03 additions (see `~/.scratch/SUBTASK-011-qshelltasks-fable.md`):
  - `~/shell` QML: "Agents" dashboard tab (`modules/dashboard/Agents.qml` +
    `modules/dashboard/agents/`, reads
    `~/.local/state/omarchy/agents/usage/*.json`, runs
    `omarchy-agent-usage-update`);
    `popouts toggle <audio|network|bluetooth|appearance>` IPC opening the
    detached nexus page; session-menu gif removed.
  - `~/.config/caelestia/shell.json`: `border` rounding/smoothing 5 (matches
    hyprland window rounding), `bar.entries` (clock mid-bar, activeWindow gone),
    `sidebar.showOnHover` (top-right hot corner opens notification history),
    `windowIcons` ytmdesktop regex, `playerAliases` "YT Music",
    `launcher.actions` = omarchy menu pages.
  - `~/.config/hypr/looknfeel.lua`: gaps_out 9 -> 6.
  - `~/.local/bin/omarchy-ytm-theme` + theme-set hook `ytm-theme`: renders
    colors.toml into `~/.config/YouTube Music Desktop App/omarchy.css` (in-place
    writes only — ytmdesktop's fs.watch nulls the path on rename) and points
    `config.json` at it (only while the app is closed).
  - `~/.local/share/applications/youtube-music-desktop-app.desktop`: override
    adding `StartupWMClass` so class -> icon lookups resolve.
- 2026-09-03 round two (see `~/.scratch/SUBTASK-012-qshelltasks2-opus5.md`):
  - Agents tab rebuilt as one card per section (provider picker, Limits, Today,
    Tokens by day, Tokens by model) at the weather tab's width. Its data now
    lives in `~/shell/services/AgentUsage.qml`, a shell-lifetime singleton, so
    the tab paints from cache instead of running a collector on every open;
    refreshes are throttled to one a minute and warmed from the dashboard
    wrapper at startup. Providers you have not set up (no credentials, no
    history — Fireworks today) are hidden and reappear on their own once
    configured.
  - `~/shell/modules/dashboard/Content.qml`: the tab strip's `contentX` is
    asserted on geometry changes instead of bound, so reopening the dashboard no
    longer parks the view between two tabs.
  - `~/.config/caelestia/shell.json`: `border.smoothing` 5 -> 18. Rounding stays
    5 (hyprland's window radius); smoothing is the fillet that welds panels —
    the OSD above all — to the screen border.
  - `~/shell/services/Players.qml`: the active player now prefers whatever is
    actually playing (ytmdesktop included) rather than the first name on the
    bus.
  - Notifications: browser bodies are stripped of the origin-link markup
    Chromium prefixes (`~/shell/utils/Strings.qml` -> `NotifData.displayBody`);
    a notification withdrawn by its sender stays in history instead of deleting
    itself; the notification-history hover target moved to the TOP edge, right
    200 px (`Interactions.inSidebarTrigger`), and the quick toggles no longer
    count as "outside" the sidebar.
  - `~/.local/bin/omarchy-qt-theme`: qt6ct style is Fusion (palette driven) and
    the generator touches `~/.config/qt6ct/qt6ct.conf`, the only file qt6ct
    watches, so running Qt apps retint on a theme switch.

- 2026-09-03 round three (see `~/.scratch/SUBTASK-015-qshelltasks3-opus5.md`):
  - Bar workspaces now work in _entry space_ rather than slot space: this
    monitor's slots 1..shown, then every workspace Hyprland parked here while
    its own monitor is away, drawn as a `desktop_windows` icon in the tertiary
    colour. Click or wheel reaches them; the active indicator and occupied pills
    index the same list. `adopt()` is ported from the omarchy widget too, so a
    returning monitor takes its own workspaces back (windows included) instead
    of being handed a fresh global one.
  - `SUPER+D` opens the dashboard (`SUPER+CTRL+ALT+D` still does as well). A
    dashboard opened by key or IPC takes the keyboard, where `h`/`l` walk the
    tabs (wrapping at both ends), the arrow keys do the same and Escape closes
    it; a dashboard that drifts open under the pointer takes nothing. The flag
    is `ScreenState.dashboardKeyboard`.
  - `~/.local/bin/omarchy-caelestia-scheme` renders caelestia's Discord theme
    template as well, so Vesktop (and the other five clients caelestia writes
    to) wear the omarchy palette instead of whatever `caelestia scheme` last
    left. It delegates to the CLI's own renderer, which is why the shebang now
    names `/usr/bin/python3` — a mise python3 cannot import `caelestia`. The
    scheme also carries the Catppuccin-style accent names (`green`, `mauve`,
    `yellow`, ...) that the templates read.
  - Minimised windows (`SUPER+G` parks them on `special:omarchy-minimized`) get
    a bar entry showing the count, hidden when there are none. Hovering it lists
    them with icon and title; clicking a row pulls that window onto the
    workspace in front of you; clicking the entry itself peeks at the whole
    special workspace. `services/MinimizedWindows.qml` owns the query and both
    actions; the bar entry is `"minimized"` in `shell.json`'s `bar.entries`.

- 2026-09-03 round four (see
  `~/.scratch/SUBTASK-017-gtasks-quickshell-opus5.md`):
  - **Tasks panel** on SUPER+R, replacing the gtasks TUI that used to sit on the
    `worrylist` scratchpad. `~/shell/modules/tasks/` draws the board and
    `~/shell/services/Tasks.qml` holds one `gtasks serve` process open for the
    shell's lifetime, so opening the panel costs no request and a keypress costs
    a pipe write.
  - The board itself is still gtasks: `serve` is a JSON-lines mode added to the
    Rust CLI (`~/Projects/gtasks/src/serve.rs`, documented in its README) that
    drives the same `Board` the TUI drives. Every key goes across under the name
    `~/.config/gtasks-tui/keymap.toml` writes it under, so rebinding a key
    rebinds it in both, and the cache, the optimistic write and the 0.6s move
    settle are one implementation rather than two.
  - The panel rises from the bottom border, keyboard-first: `j`/`k`, `h`/`l`,
    `enter`, `a`, `e`, `d`, `c`, `?` all mean what they mean in the TUI. Escape
    and whatever runs `quit` close the panel instead of the board. `K` says
    where rebinding lives rather than opening the TUI's editor, which a panel
    cannot draw.
  - Questions the board asks -- the task form, the new-list prompt, the
    confirmations, the key table -- are drawn as an opaque sheet over the cards,
    and the panel grows to hold whichever is taller. The due field resolves what
    is typed through gtasks as it is typed (`parseDue`), so `+3d` and `monday`
    work exactly as they do in the TUI, and `ctrl+d` opens a month under it.
  - `gtasks` was installed with `cargo install --path ~/Projects/gtasks`, so
    `~/.cargo/bin/gtasks` is the Rust one and shadows the old Python
    `~/.local/bin/gtasks` on PATH. The service names that path outright rather
    than trusting PATH; `GTASKS_BIN` overrides it.
  - Dropped with the TUI: the `gtasks-window` autostart in
    `~/.config/hypr/autostart.lua` and the `org.gtasks.tasks` window rule in
    `~/.config/hypr/window-rules.lua`. `~/.local/bin/gtasks-window` and
    `~/Projects/tasks` are untouched, so running it by hand still works.
  - Shell files touched besides the new module: `components/ScreenState.qml` (a
    `tasks` flag, which is all the `drawers` IPC needs),
    `modules/drawers/{Panels,ContentWindow,Regions,Interactions}.qml` and
    `modules/Shortcuts.qml`.

## Care and feeding

- Restart the caelestia side: `pkill -f "^qs -p /home/oh/shell"` then run
  `caelestia-shell-omarchy` (or just relog). `omarchy restart shell` only
  restarts the omarchy side.
- Logs: `journalctl --user -t caelestia-shell`.
- Rebuild after editing C++ in `~/shell/plugin`: `cmake --build ~/shell/build`.
- QML edits usually hot-reload; a restart is the reliable path.
- Don't change wallpaper/scheme from caelestia's nexus settings window — the
  omarchy theme owns colors and wallpaper. `omarchy theme set` is the way.
- The `caelestia` CLI's `caelestia shell …` targets the AUR install, not this
  instance; use `qs -p ~/shell ipc call …`.

## Known gaps

- Strawberry needs ONE restart to pick up the Fusion style; after that a theme
  switch retints it live (qt6ct debounces a few seconds). Its own `[Appearance]`
  keys — tab strip colour, playing-song colour — are read at startup, so those
  always land on the next launch.
- The Agents tab's provider choice resets to the first provider when the
  dashboard closes (the drawer destroys its content on close).
- Codex's help line reads "initialize" — that is omarchy's own collector
  reporting a timed-out RPC call, not a caelestia string.
- A notification its sender withdrew now stays in history until you clear it,
  and history has no length cap.

- Omarchy menu's "do not disturb" entry no longer affects anything; use
  SUPER+CTRL+comma (caelestia DND).
- `omarchy-notification-dismiss`-style scripts that talk to the omarchy
  notifications IPC are inert; anything using `notify-send`/libnotify works
  unchanged.
- Keyboard-backlight keys still use omarchy scripts and now have no OSD.
- Dashboard weather says "No weather" until caelestia's auto-location fetch
  succeeds; set `services.weatherLocation` in `~/.config/caelestia/shell.json`
  to pin a location.
- Wheel over the workspace dots cycles that monitor's slots — could not be
  machine-verified (synthetic wheel events don't reach any surface); try it.
- Dashboard user card wants `~/.face` (a profile picture); absent, it logs a
  warning and shows a placeholder.
- Upstream caelestia toggled `special:special` when clicking the active
  workspace dot; that's removed (you use the worrylist scratchpad via SUPER+R).
- Caelestia's nexus settings window has knobs that are dead here: the workspace
  "shown" slider and per-monitor toggle (slot count comes from the omarchy
  widget state file) and the light/dark toggle (mode follows the omarchy theme).

## Rollback (full)

1. Remove the caelestia block at the end of `~/.config/hypr/autostart.lua` and
   the caelestia block at the end of `~/.config/hypr/bindings.lua`.
2. `omarchy-toggle bar-off off` (omarchy bar returns).
3. Remove `"omarchy.notifications"` and `"omarchy.osd"` from `disabledPlugins`
   in `~/.config/omarchy/shell.json`; `omarchy restart shell`.
4. `pkill -f "^qs -p /home/oh/shell"`.
5. Remove the hook:
   `rm ~/.config/omarchy/hooks/theme-set.d/caelestia-scheme-hook`.
6. Optional: delete `~/.local/bin/caelestia-shell-omarchy`,
   `~/.local/bin/omarchy-caelestia-scheme`, `~/.config/caelestia/shell.json`. To
   put the gtasks TUI back on SUPER+R, restore the `worrylist` bind in
   `~/.config/hypr/bindings.lua`, the `gtasks-window` block in `autostart.lua`
   and the `org.gtasks.tasks` rule in `window-rules.lua` -- all three are in the
   `*.bak.1788491554` copies beside them.
7. Full config backup from before any change:
   `~/config-backups/pre-caelestia-sidebyside-20260902-143304/` (omarchy, hypr,
   caelestia state; symlinks dereferenced — copy contents back by hand, do not
   `git checkout`).
8. Backup from before the 2026-09-03 changes (also covers strawberry, qt6ct,
   Kvantum, omarchy-ytmusic, the `~/shell` worktree diff + modified + untracked
   file copies): `~/config-backups/pre-qshelltasks-20260903-000053/`.

## Quickshell package: keep 0.3.1 or newer

The caelestia install (2026-09-01 21:48) replaced Arch's `quickshell` 0.3.1 with
omarchy's pinned `quickshell-git` 0.3.0.r20.g28771c7, which is older than 0.3.1.
That build crashes session lock on sleep, wake and DPMS (fixed upstream in
0.3.1, released 2026-08-20), so every lock from 2026-09-01 22:14 onward left
Hyprland holding an orphaned `ext-session-lock` — a black screen with no
password prompt, only recoverable by a hard reboot. It also produced a
`quickshell` SIGSEGV in `IpcHandler::updateRegistration` on the screen-add path
(2026-09-02 12:53 coredump).

Restored 2026-09-03:

```bash
sudo pacman -Rdd --noconfirm quickshell-git
sudo pacman -S --noconfirm quickshell
```

- `-Rdd` is required because AUR `caelestia-shell` names `quickshell-git` as a
  hard dependency. Its `Caelestia` QML plugin links only against Qt, so the
  quickshell version does not affect it, and the dependency stays formally
  unsatisfied. Nothing repairs that automatically, but a future
  `caelestia-shell` package update can try to pull `quickshell-git` back in —
  refuse it, or reinstall `quickshell` afterwards.
- Check with `quickshell --version`; anything below 0.3.1 breaks the lock.
- If a lock ever strands again: switch to a TTY (CTRL+ALT+F2), log in and run
  `omarchy restart shell`. The lock service detects the orphaned lock and
  re-takes it, which brings the password prompt back without a reboot.

## Session drawer buttons routed to omarchy (2026-09-03)

Caelestia's session drawer shipped its own defaults, and two of them broke the
machine:

- **Logout** called logind `Session.Terminate` directly, which SIGTERMs
  everything in the session scope — including `sddm-helper`. SDDM logged
  `sddm-helper ... crashed (exit code 1)` and the session died instead of
  ending. Omarchy logs out with `uwsm stop` after closing windows.
- **Hibernate** (the "sleep"-looking button) called logind `Hibernate`.
  Hibernation on this machine does not resume: the next boot is cold, with
  `PM: Image not found (code -22)` in the kernel log, so the whole session is
  lost. See the hibernation section below.

`~/.config/caelestia/shell.json` now carries a `session` block:

| Button    | Command                   | Effect                                    |
| --------- | ------------------------- | ----------------------------------------- |
| Logout    | `omarchy-system-logout`   | closes windows, then `uwsm stop`          |
| Shutdown  | `omarchy-system-shutdown` | schedules poweroff, then closes windows   |
| Reboot    | `omarchy-system-reboot`   | schedules reboot, then closes windows     |
| Hibernate | `suspend`                 | logind `Suspend` — same path as lid close |

- The hibernate slot is now a plain suspend, and its icon is `bedtime` to match.
  `omarchy-sleep-lock.service` locks the screen before any suspend, so the
  button needs no lock of its own.
- Caelestia's `SessionManager` intercepts the bare keywords `logout`, `suspend`,
  `suspendthenhibernate`, `hibernate`, `poweroff` and `reboot` (and
  `systemctl <verb>` / `loginctl <verb>` two-word forms) and turns them into
  logind DBus calls. Anything else — including the `omarchy-system-*` names —
  falls through to `Quickshell.execDetached`, which is what makes the omarchy
  scripts run. `/usr/share/omarchy/bin` is on the shell's PATH.
- shell.json hot-reloads; no shell restart needed after editing it.

## Hibernation does not resume (unfixed)

`resume` is in the wrong place in the initramfs hook list.
`/etc/mkinitcpio.conf` is overridden by
`/etc/mkinitcpio.conf.d/omarchy_hooks.conf`, and then `omarchy_resume.conf` does
`HOOKS+=(resume)`, which lands `resume` at the very end — after `filesystems`.
It has to run after `encrypt` (the swapfile lives on the LUKS-mapped btrfs root)
and before `filesystems`, or the image is never read back and the machine boots
cold.

Fix, when you want hibernation back (needs a rebuilt initramfs, so reboot
after):

```bash
sudo tee /etc/mkinitcpio.conf.d/zz_resume_order.conf >/dev/null <<'CONF'
# omarchy_resume.conf appends `resume` after `filesystems`, where it can no
# longer restore a hibernation image: the root filesystem is already mounted by
# then. Move it after `encrypt` and before `filesystems`.
_hooks=()
for _hook in "${HOOKS[@]}"; do
  [[ $_hook == resume ]] && continue
  [[ $_hook == filesystems ]] && _hooks+=(resume)
  _hooks+=("$_hook")
done
HOOKS=("${_hooks[@]}")
unset _hooks _hook
CONF
sudo mkinitcpio -P
```

Verify afterwards with `sudo lsinitcpio -a /boot/initramfs-linux.img` (the hook
list should read `... encrypt resume filesystems ...`), and check
`resume_offset` still matches
`sudo btrfs inspect-internal map-swapfile -r /swap/swapfile` against the value
in `/proc/cmdline` (currently 1904528).

## Displays page in the nexus (2026-09-07)

The settings window has a **Displays** page, listed under Audio in the
connectivity group. It is the `better.displays` omarchy plugin's panel rebuilt
as a settings page, with no dependency on that plugin: removing it leaves this
page working.

- `services/Displays.qml` -- reads monitors off Hyprland's IPC payload, applies
  changes and saves them. `modules/nexus/pages/DisplaysPage.qml` is the page.
- Per monitor: resolution, refresh rate, scale, orientation, and (with more than
  one monitor) position relative to a named neighbour. Resolution and rate are
  separate menus because the caelestia menu does not scroll and a combined mode
  list overflows it.
- Scale presets and the 1/120-step scale cleaning are omarchy's own, ported from
  `omarchy-hyprland-monitor-scaling`. Changes apply through the same
  `hl.monitor` descriptor that command eval's.
- Saved rules go in a delimited block appended to `~/.config/hypr/monitors.lua`:

  ```lua
  -- BEGIN caelestia displays (managed by the shell)
  hl.monitor({ output = "desc:Lenovo Group Limited 0x41B5", mode = "1920x1200@60.002", position = "0x0", scale = 1.25, transform = 0 })
  -- END caelestia displays
  ```

  Nothing above the block is ever rewritten, and Hyprland lets the last matching
  rule win, so the block overrides the rules above it. **Forget saved displays**
  on the page deletes the block and reloads, handing the layout back to the
  hand-written rules. Outputs are matched by `desc:` where the description is
  unique, per that file's own note about connector numbers moving on replug.

- **Arrangement canvas** (top of the page, shown with more than one monitor):
  the monitors as rectangles, to scale and where Hyprland has them. Drag one to
  move it; it snaps flush to a neighbour's edge and lines up with it, and a drop
  that would overlap another monitor is refused.
  - Dragging **only edits the config**. It rewrites the `position` field of the
    `hl.monitor` rule that matches that monitor -- the rule you wrote, in place,
    so `mode = "preferred"` and `scale = omarchy_monitor_scale` survive
    untouched -- and sends the compositor nothing. `misc:disable_autoreload` is
    off, so Hyprland picks the file up and applies it itself.
  - A monitor with no rule of its own (the catch-all `output = ""` is not one:
    it stands for every other monitor too) gets its position from the managed
    block instead.
  - The canvas shows where you dropped a monitor for two seconds, then goes back
    to reporting the live layout. If the tile springs back, Hyprland did not
    take the move.
  - This replaced the "Position: left of / right of" dropdown that first shipped
    on the page. Two controls writing positions by different routes could
    disagree; the canvas is the one that shows the arrangement.
- Not carried over from the plugin: per-terminal font sizes (not monitor
  configuration -- `omarchy display terminal` still does that), and the
  `GDK_SCALE` line omarchy's scaling command keeps in step, which is a global
  and cannot follow a per-monitor scale.
- The `better.displays` bar widget is still enabled in
  `~/.config/omarchy/shell.json`. Nothing breaks by leaving it; drop it from the
  `right` list if the page has replaced it.

## Omarchy-backed settings pages (2026-09-07)

The nexus settings window now drives omarchy where omarchy owns the answer, and
carries the added panels' own settings. Six pages changed.

- **Wallpaper & style** reports the omarchy background and theme rather than
  caelestia's. `services/OmarchyTheme.qml` is the new service behind all of it:
  it watches `~/.local/state/omarchy/current/theme.name`, resolves the
  `background` symlink with `readlink`, lists themes from
  `~/.config/omarchy/themes` and `$OMARCHY_PATH/themes` (a user copy winning, as
  `omarchy-theme-dir` does), and sets things with `omarchy-theme-set`,
  `omarchy-theme-bg-set`, `omarchy-theme-bg-next` and `omarchy-theme-refresh`.
  Nothing calls `caelestia wallpaper` or `caelestia scheme` any more.
  - The dead "Display wallpaper" and "Dark theme" switches are gone. This shell
    does not draw the background and the theme decides the mode, so both were
    controls that looked live and did nothing. Transparency stayed: that one is
    caelestia's.
- **Wallpapers** shows the active theme's backgrounds (its own plus
  `~/.config/omarchy/backgrounds/<theme>`, the two directories
  `omarchy-theme-bg-next` cycles), then a tile per other theme. Opening a tile
  lists that theme's backgrounds, and picking one runs `omarchy-theme-set`
  followed by `omarchy-theme-bg-set` -- the palette and the picture come from
  the same theme rather than disagreeing. "Browse" still takes any image; "Next"
  cycles.
- **Colours** was a placeholder and is now the theme picker: the active theme's
  preview, its mode and background, a reapply button for a theme edited on disk,
  and a tile per theme. There is deliberately no light/dark toggle.
- **Updates** was a placeholder. `services/OmarchyUpdates.qml` runs
  `omarchy-update-available` and `checkupdates`, reads the last full upgrade out
  of pacman's log, and the page installs with
  `omarchy-launch-floating-terminal-with-presentation omarchy-update` -- the
  same command omarchy's own bar widget runs, because the update wants sudo and
  prints as it goes. Auto-checking is a toggle and an interval.
- **Widgets** replaces the "Plugins" placeholder and moved to the Shell group.
  It edits `bar.entries`: order, visibility, add and remove. That list had no UI
  before and was hand-edited in `shell.json`. Omarchy's plugin manager is
  deliberately not here -- its plugins belong to omarchy's bar, which is off.
- **Panels** grew an "Added panels" group: Tasks, Messages and Calendar. The
  first two carry the panel sizes and fetch counts; the calendar page flips the
  same switches its own settings view does, through `CalendarData`, which stays
  the only writer of `~/.config/omarchy/calendar-panel.json`.
- **Services** grew the agent-usage refresh interval and a read-only "Added
  services" group: whether gtasks and gmessagesd are up, when the calendar last
  synced, where display rules are saved.

New config lives in an `omarchy` section of the C++ schema
(`plugin/src/Caelestia/Config/omarchyconfig.hpp`), so it hot-reloads out of
`~/.config/caelestia/shell.json` like every other caelestia setting:

```json
{
  "omarchy": {
    "tasks": { "cardWidth": 320, "maxCards": 3, "maxHeight": 0.62 },
    "messages": {
      "panelWidth": 560,
      "conversationCount": 50,
      "messageCount": 100
    },
    "agents": { "refreshInterval": 60000 },
    "updates": { "autoCheck": true, "checkInterval": 21600000 }
  }
}
```

Those knobs replaced hardcoded constants in
`modules/tasks/{Wrapper,Content}.qml`, `modules/messages/Wrapper.qml`,
`services/Messages.qml` and `services/AgentUsage.qml`.

**The plugin must be rebuilt for the new section**, and the running shell must
be restarted to load the rebuilt library:

```bash
cmake -B ~/shell/build -DVERSION=2.4.0   # git describe finds no tag in dotfiles
cmake --build ~/shell/build
pkill -f "^qs -p /home/oh/shell" && caelestia-shell-omarchy
```

A shell still running the old library has no `Config.omarchy` and every page
that reads it breaks, so the restart is not optional. The AUR `caelestia-shell`
package installs its own `/usr/lib/qt6/qml/Caelestia`, and `qmllint` resolves
that one first -- which is why it reports `omarchy` as missing on
`ConfigSingleton`. The shell itself takes the local build:
`caelestia-shell-omarchy` exports `QML2_IMPORT_PATH=~/shell/build/qml`.

Known gaps:

- A background changed by another route (omarchy's own picker,
  `SUPER+CTRL+SPACE`) shows on the wallpaper page the next time it opens. The
  theme name is watched; the background symlink is read on demand.
- `OmarchyUpdates` is a lazily loaded singleton, so nothing checks for updates
  until the Updates page has been opened once in a session. After that the
  interval applies for the rest of the session. Omarchy's own bar widget still
  checks on its own six-hour timer, in the other shell.
- The launcher's own wallpaper mode still goes through `caelestia wallpaper`.
  Only the settings pages were rewired.
- Installing and removing themes is still `omarchy theme install` / the omarchy
  menu; the Colours page only picks among what is installed.
- A theme directory that is a symlink is listed (the theme scan is
  non-recursive) but its backgrounds are found through a recursive scan rooted
  at the resolved directory, so they are listed too. A symlinked `backgrounds`
  subdirectory inside a theme would not be.

## Clickable notifications (2026-09-08)

Omarchy's own toasts carry their click action as data, not as a libnotify
action: `omarchy-notification-send --exec prog args...` writes the argv as a
JSON string into the `omarchy-exec-argv` hint (see
`omarchy-notification-send:179`), and omarchy's notification plugin runs it from
there. Caelestia read only libnotify actions, so every omarchy toast built that
way went dead when this shell took the DBus name -- the screenshot toast's "Edit
with Super + Alt + , (or click this)" being the one you notice.

- `NotifData.execArgv` holds the validated argv, and `invokeDefault()` is the
  one entry point a click, a card action and the `invokeLast` IPC all go
  through: run `execArgv` if there is one, otherwise the libnotify action named
  `default` (or the only action, if there is exactly one).
- The argv rides in the history file, so a toast restored after a shell restart
  is still clickable. A libnotify action cannot be: its sender is gone.
- `utils/NotificationLogic.js` validates. It fails closed on anything that is
  not an array of strings with a non-empty, non-`-`-leading program, and it
  accepts both shapes the value arrives in: the JSON string from a live hint,
  and the list-like a `var` property hands back after a restore.
- Commands run as `bash -lc 'exec "$@"' bash <argv>`, the same form as omarchy's
  `Util.execArgv`. Every argument stays a positional parameter, so a filename
  holding `$(...)` or a semicolon is never re-tokenized.
- `notifs.actionOnClick` gates the whole-card click and ships `false`; it is set
  to `true` in `~/.config/caelestia/shell.json`.

### The history panel (2026-09-08, second pass)

The first pass wired the toast only. The sidebar's notification history
(`modules/sidebar/NotifGroupList.qml`) bound right click to expand, middle click
to close and a horizontal drag to dismiss, and left click to nothing at all, so
every notification went dead the moment its toast timed out.

- Left click there now calls the same `invokeDefault()`, behind the same
  `notifs.actionOnClick` gate.
- `invokeDefault()` returns whether it ran anything. The sidebar closes only on
  a true, so clicking a notification that carries no command leaves the panel
  open instead of shutting it under the pointer.
- Qt does not emit `clicked` while a MouseArea drag is active, so the
  swipe-to-dismiss gesture cannot fire the command on its way out. Verified with
  a real drag, not by reading the docs.
- The lock screen's dock (`modules/lock/NotifGroup.qml`) renders a summary with
  no per-notification rows and is deliberately left alone. A locked screen
  should not launch programs.

### The shell's own notifications

A text announced by `services/Messages.qml` carries the same hint, so clicking
it shows the thread it arrived in. The argv is
`qs -p <shellDir> ipc call messages open <account> <conversation>`: the shell
re-enters itself over IPC rather than holding a callback, because a callback
dies with the shell and the hint does not.

- `Messages.showConversation()` is what that IPC calls. It starts the daemon if
  it is down, opens the panel on the active screen, and opens the thread.
- A click that lands before `gmessagesd` is up would have its thread read
  dropped, leaving the panel spinning, so it parks in `requestedConversationId`
  and opens when `ready` turns true. That is the ordinary case right after a
  shell restart.
- Caelestia's own area picker (`modules/areapicker/Picker.qml`) still announces
  a plain `notify-send`. Nothing here binds it: omarchy owns screenshots, and
  `SUPER + SHIFT + S` runs `omarchy-capture-screenshot`.

### Tests

- `tests/run.sh` runs the QML unit tests over the validation and action-choice
  logic (`/usr/lib/qt6/bin/qmltestrunner`, offscreen).
- `tests/click-matrix.sh` clicks one notification of each shape against the
  running shell: the omarchy hint, hostile argv, a libnotify `default`, a lone
  action, two ambiguous actions, no action at all, a malformed hint, and a text.
  It sends real notifications and takes them back out with `notifs clearFrom`.
