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
| Omarchy menu (SUPER+SHIFT+SPACE)                                                                | caelestia (`menu toggle <route>`, omarchy's own tree)      |
| Theme picker (SUPER+SPACE, `>theme`)                                                            | caelestia launcher (`omarchy-theme-set` underneath)        |
| Lock screen                                                                                     | caelestia (`lock lock`; omarchy still schedules it)        |
| Idle, polkit, wallpaper, clipboard, screenshots                                                 | omarchy-shell (unchanged)                                  |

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

- 2026-09-10, caelestia's own schemes are back, as omarchy themes:
  - `~/.local/bin/omarchy-caelestia-themes` reads the 29 colour schemes
    caelestia ships (`/usr/lib/python3.*/site-packages/caelestia/data/schemes`)
    and writes one omarchy theme per scheme into `~/.config/omarchy/themes`,
    named `caelestia`, `caelestia-nord`, `caelestia-gruvbox-hard-light` and so
    on. They list and apply like any other theme, so `omarchy theme set`, the
    theme switcher and the launcher's Theme action all offer the full set.
  - The point of routing them through omarchy rather than reviving
    `caelestia scheme set`: a caelestia scheme now retints everything an
    omarchy theme retints. Alacritty, foot, ghostty, kitty, btop, helix,
    neovim, Chromium, VS Code, Obsidian, tmux, GNOME, the keyboard LEDs and
    omarchy-shell all come from `colors.toml` through omarchy's own templates,
    and the caelestia shell still comes from the bridge.
  - Each generated theme carries its `colors.toml` and, beside it, the original
    Material 3 tokens as `caelestia-scheme.json`. `omarchy-caelestia-scheme`
    prefers that file when the current theme has one and writes it straight
    into `scheme.json`, so the shell wears the scheme caelestia authored rather
    than a re-derivation of a derivation. A theme without one, which is every
    omarchy theme, takes the old derived path unchanged.
  - `colors.toml` is the inverse of the bridge's mapping, so a palette survives
    a round trip. Four keys are not: `dark_background` and `darker_background`
    step towards black (Material 3's surface ladder only has a raised
    direction, and `surfaceContainerLowest` is pure white in a light scheme),
    `light_foreground` sits halfway between foreground and bright_foreground
    rather than taking `onSecondaryContainer`, and `selection_foreground` is
    left out because omarchy already defaults it to `bright_foreground`.
  - The terminal's sixteen colours come from `term0..term15`, the same values
    caelestia pushes as OSC sequences. Omarchy pins color0 to background and
    color7 to foreground for every theme, so `term0` and `term7` are dropped.
  - Wallpaper is the one thing a colour scheme cannot carry, so it comes from
    two places. Where omarchy already ships a theme of the same name, its
    wallpapers are symlinked into
    `~/.config/omarchy/backgrounds/<theme-slug>/`, which omarchy scans beside
    the theme's own directory: gruvbox, nord, tokyo-night, catppuccin,
    catppuccin-latte, rose-pine and everforest, covering 21 of the 29. The
    caelestia scheme takes `~/shell/assets/wallpaper.webp`. Symlinks rather
    than copies, so omarchy's 90 MB of wallpaper stays in one place.
  - Every theme also gets a mesh gradient painted from its palette, four accent
    blobs sunk into the background colour. That is all eight of dracula,
    darkgreen (x2), everblush, oldworld, onedark, shadotheme and solarized
    have. It is painted at 320x180 and blown up rather than blurred at full
    size, which is a fifth of a second instead of half a minute.
  - The user backgrounds directory sorts before the theme's own, so a real
    photograph is the default and the painted one is last in the cycle
    (`omarchy theme bg next`). Anything you drop in there joins the cycle.
  - The switcher preview is a palette card, also painted: bar, panel, ten M3
    roles and the sixteen terminal colours, at the 1800x1012 omarchy's own
    previews use.
  - Re-runnable. Colour files and wallpaper links are rewritten every run,
    painted images only when missing or under `--force`, and a theme whose
    scheme disappeared upstream is removed along with its links. Only symlinks
    are ever pruned from a backgrounds directory; a real file in there is one
    you put there. `--list` prints the slugs. Around a minute for a full run,
    8 MB on disk.
  - `~/.config/omarchy/themes/` is gitignored in the dotfiles repo (it is where
    upstream theme clones land), so the generated directories are not tracked.
    `install.d/50-omarchy-wiring.sh` runs the generator, which is what puts
    them on a new machine.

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
- Several caelestia schemes are Material You palettes harmonised towards their
  own primary, not the upstream theme's colours. Caelestia's gruvbox renders
  red as `#8383ff` and catppuccin mocha renders it as `#ac73ff`. That is the
  scheme as caelestia ships it and as caelestia would have shown it, and it is
  now what the terminal gets too. Omarchy's own `gruvbox` and `catppuccin` are
  still there for the faithful versions. Nord, solarized, onedark and oldworld
  are hand-written and come through true.
- Several schemes define `term9..term14` identical to `term1..term6`, so bright
  ANSI colours are flat in the terminal. Faithful to the scheme; omarchy would
  otherwise have derived them 20% towards white.
- Eight caelestia themes have a painted mesh gradient and no photograph:
  dracula, darkgreen, darkgreen-hard, everblush, oldworld, onedark, shadotheme
  and solarized. Omarchy ships no theme of those names to borrow wallpapers
  from. Drop your own into `~/.config/omarchy/backgrounds/<theme-slug>/`.
- A light caelestia theme whose family only exists as a dark omarchy theme
  borrows that theme's wallpapers, so caelestia-gruvbox-light gets gruvbox's
  fairly dark photographs. `omarchy theme bg next` reaches the painted light
  gradient.

## Rollback (full)

1. Remove the caelestia block at the end of `~/.config/hypr/autostart.lua` and
   the caelestia block at the end of `~/.config/hypr/bindings.lua`.
2. `omarchy-toggle bar-off off` (omarchy bar returns).
3. Remove `"omarchy.notifications"` and `"omarchy.osd"` from `disabledPlugins`
   in `~/.config/omarchy/shell.json`; `omarchy restart shell`.
4. `pkill -f "^qs -p /home/oh/shell"`.
5. Remove the hook:
   `rm ~/.config/omarchy/hooks/theme-set.d/caelestia-scheme-hook`.
5b. Remove the generated caelestia themes:
   `rm -rf ~/.config/omarchy/themes/caelestia*` and
   `rm ~/.local/bin/omarchy-caelestia-themes`. Switch to an omarchy theme
   first; deleting the theme you are wearing leaves `current/theme` stale.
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
| Logout    | `omarchy-system logout`   | closes windows, then `uwsm stop`          |
| Shutdown  | `omarchy-system shutdown` | schedules poweroff, then closes windows   |
| Reboot    | `omarchy-system reboot`   | schedules reboot, then closes windows     |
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


## The theme picker moved into the launcher (2026-09-10)

`>theme` in the launcher (and upstream's `>scheme`, kept as an alias) lists
every omarchy theme -- 53 of them: 22 stock, 29 generated from caelestia's
schemes, and firewatch and sakura-mochi -- and applies the picked one with
`omarchy-theme-set`.

What it replaced was a live footgun. Upstream's `modules/launcher/services/Schemes.qml`
listed `caelestia scheme list` and applied with `caelestia scheme set`, which
writes `~/.local/state/caelestia/scheme.json` behind omarchy's back: this shell
retinted, the terminal and everything else stayed on the old theme, and the two
disagreed until the next `omarchy theme set`.

- `Schemes.qml` is rewritten. The list is `OmarchyTheme.themes`, the click is
  `OmarchyTheme.setTheme(slug)`, and the badge on the current card follows
  `OmarchyTheme.themeName`. Nothing in it shells out to `caelestia`.
- The mode is a carousel of wallpapers, not a list of rows. Each card draws the
  wallpaper the theme would apply, 460x259, name captioned over the picture,
  with the centred card at full scale and its neighbours at 0.8. It opens parked
  on the theme in use.
- A card draws the theme's **wallpaper**, not the `preview.png` omarchy's own
  switcher shows. Omarchy's preview is a desktop screenshot for a stock theme
  and a painted palette grid for a generated one, and a grid of swatches says
  nothing a theme picker needs to say. `preview.png` is only the fallback, for a
  theme carrying no wallpaper at all.
- One `find -L` resolves the lot: every theme directory plus
  `~/.config/omarchy/backgrounds`, at depth 2, rather than a `FileSystemModel`
  per theme. That reaches `<theme>/backgrounds/*`,
  `<config>/backgrounds/<theme>/*` and `<theme>/preview.*` in one read. The two
  background directories are sorted by full path, which is the order
  `omarchy-theme-set` picks from, so the card shows the wallpaper that applying
  the theme would actually set. Preview matching is on the whole file name,
  because nine themes also ship a `preview-unlock.png`.
- Picking a card runs `OmarchyTheme.apply(name, wallpaper)`, so the theme and
  the wallpaper the card drew land together. A theme with no wallpaper of its
  own falls back to `setTheme` and lets omarchy choose.
- The `colors.toml` grep went with the swatch it fed. A card showing a wallpaper
  has no use for three sampled colours.
- One and a half themes either side, not three. The trick is the `Path`: it runs
  half a slot past each edge of the view, so the outermost pair is centred on
  the edges and half of each is drawn. Narrowing the view instead would pack
  every card tighter, because a PathView spaces its items at path length over
  `pathItemCount` rather than at a fixed pitch.
- `Tokens.sizes.launcher.schemeWidth` (390) is the only size: the picture, the
  card, the carousel slot and the panel height all derive from it, because a
  wallpaper is 16:9. There is no scheme height token. `Config.launcher.maxSchemes`
  (5) caps the cards on the path.
- The two axes ask different questions. Left and right, and Ctrl+H/L, choose a
  theme; up and down, and Ctrl+J/K, walk the centred theme's own wallpapers, with
  the count in the caption. Picking a card applies the theme and the wallpaper it
  was drawing together, so every wallpaper a theme has is reachable from here.
  Picking the theme already in use moves only the background, and only when a
  different one of its wallpapers is showing.
- `Content.qml` gates the arrows on a carousel being open, because everywhere
  else those keys belong to the text caret.
- The menu's Theme row opens this carousel. SUPER+SHIFT+SPACE, type `theme`,
  Enter. `ScreenState.launcherQuery` carries the mode across: the menu sets it,
  the launcher's search bar consumes and clears it on the way in.
- Scrolling applies nothing. The wallpaper carousel applies as it scrolls, but
  the theme equivalent is `omarchy-theme-set`, which rewrites the terminal, btop
  and GTK configs along with the shell's. A theme lands on click or on Enter.
  Scrolling does retint this shell -- see "Live preview in the theme carousel"
  below -- but that is a preview, not an apply.
- `Schemes.list` sorts by name itself. `Variants.instances` comes out in
  creation order and the theme list is rebuilt as each themes directory loads,
  so without the sort the picker was ordered by discovery: user themes first,
  stock ones after.
- The mode moved up a level to get there. A carousel cannot be a delegate of
  `AppList`, which is a `StyledListView`, so `modules/launcher/SchemeList.qml`
  is a sibling of `WallpaperList.qml` behind a third `ContentList` state, and
  `AppList.qml` lost its `"scheme"` state, delegate and query branch. The
  `>theme `/`>scheme ` prefixes are matched in `ContentList.qml`, because
  AppList is not loaded while the carousel is showing.
- Enter is handled in `Content.qml` beside the wallpaper branch, for the same
  reason it is there: a `PathView` card carries no `onClicked` on its model
  object.
- The active theme's name is read from a file, so it can arrive after the
  carousel is built. `SchemeList` re-parks on `Schemes.currentTheme` changing
  rather than only on the way in.
- `>variant` is gone: `services/M3Variants.qml` and `items/VariantItem.qml` are
  deleted and the mode is out of `AppList.qml`. A variant is a Material You
  regeneration knob and these schemes are fixed token maps, so the mode picked
  from a list that could not change anything.
- The launcher's "Theme" action in `~/.config/caelestia/shell.json` autocompletes
  `>theme ` instead of opening the omarchy menu's theme page.

The menu's own `style.theme` row is untouched. It runs `omarchy-theme-switcher`,
omarchy's walker picker, and still lists everything -- deliberately left as the
route that does not depend on this shell.

### Known gaps

- All 29 generated themes borrow real wallpapers now. Seven families had no
  omarchy theme of the same name and used to get nothing but the painted
  gradient: darkgreen, dracula, everblush, oldworld, onedark, shadotheme,
  solarized. `omarchy-caelestia-themes` points each at the omarchy theme whose
  `colors.toml` is nearest its own, measured as RGB distance across background,
  foreground and accent. Caelestia itself ships exactly one wallpaper
  (`assets/wallpaper.webp`) and 29 colour-only scheme files, so borrowing is the
  only way these get a photograph. Re-measure with that rule, not by taste, if
  omarchy's theme set changes.
- The plugin carries the size and count, so changing either means
  `cmake --build ~/shell/build` and a shell restart, not a QML reload.

## Live preview in the theme carousel (2026-09-10)

Scrolling the theme carousel retints this shell as it goes, and closing it
without picking puts the old theme back. Picking a card still runs
`omarchy-theme-set`, unchanged.

`Colours` already carried the whole mechanism and the theme picker was not
using it. `showPreview` swaps `Colours.palette` from `current` to a second
`M3Palette` called `preview`, and `Colours.load(json, true)` fills that one.
`Wallpapers.qml` has driven it for wallpaper previews since upstream. So a
theme preview needs no process to apply anything, no file write and no
`omarchy-theme-set`: parse the scheme the theme would install, load it into the
spare palette, and every binding in the shell follows on the next frame.

- `Schemes.preview(theme)` and `Schemes.stopPreview()` are the whole interface.
  `SchemeList` calls the first when the centred theme changes and the second in
  `Component.onDestruction`, the same shape `WallpaperList` uses.
- The centred theme is read from the model, not from `currentItem`. A PathView's
  `currentItem` is still null while the delegate for a freshly changed index is
  being built, so previewing off it drops the first step of a flick.
- The theme already in use is not previewed. Its palette is the one the shell is
  already wearing, so `preview()` treats it as a stop.

### Where a theme's palette comes from

`omarchy-caelestia-scheme --theme <name>` is new. It prints the scheme that
theme would install on stdout and writes nothing -- not `scheme.json`, not the
wallpaper state, not the Discord theme. The default no-argument behaviour is
byte-identical to what it did before.

That flag covers both kinds of theme through one path, which is why the shell
does not read `caelestia-scheme.json` itself:

- The 29 generated `caelestia-*` themes ship a `caelestia-scheme.json`, and the
  bridge passes it straight through.
- The other 24 have only a `colors.toml`, and the bridge derives the Material 3
  tokens from it -- the same 291 lines that run on a real theme switch, so a
  preview cannot disagree with what applying the theme gives.

Two alternatives were on the table and both lose to this. Porting the derivation
into QML duplicates those 291 lines and invites drift. Precomputing every
theme's scheme into `~/.cache` buys nothing measurable and adds an invalidation
story. Measured: 41 ms for a theme that ships a scheme, 54 ms for one that has
to be derived, most of it Python startup.

- Reads are debounced 120 ms, so a flick through ten themes asks for one scheme,
  not ten. A read already in flight defers the next rather than running two
  bridges at once.
- Every scheme read is kept for the rest of the session, keyed by theme name, so
  walking back over the carousel repaints with no process and no wait.
- A theme the bridge cannot resolve prints on stderr and nothing on stdout, and
  is left uncached so a later visit tries again.

### Holding the preview across an apply

Picking a card would otherwise flash: the preview drops, the shell snaps back to
the old theme, and a second or two later `omarchy-theme-set` lands the new one.
Two transitions, one of them backwards.

So `Schemes.apply` holds the preview open instead. `Colours` gained a
`currentLoaded` signal, emitted when the scheme file it watches has been
re-read, and the hold releases on that -- by which point the applied palette and
the held preview are the same colours, so nothing moves on screen. A 15 s
failsafe releases the hold anyway, since `omarchy-theme-set` or its hook can
fail and leave nothing coming.

### The limit

A preview retints **this shell only**. The terminal, btop, GTK, Chromium and
everything else keep the theme in use until a card is picked. That is the trade
on purpose: the alternative is a full `omarchy-theme-set` per scroll step, which
copies 19 MB, renders 19 templates and starts sixteen login shells.

Previewing the wallpaper alongside the colours would change nothing here.
`background.enabled` is false in `~/.config/caelestia/shell.json` -- omarchy-shell
paints the desktop, this shell does not -- so `Wallpapers.preview()` would only
move `Colours.wallLuminance`. The card already shows the wallpaper the theme
would apply.

### Known gaps

- The hold across an apply is not runtime-tested. Testing it means running
  `omarchy-theme-set` for real, which retints the live desktop, and the sandbox
  shares the user's state. The preview, the revert on close, light and dark
  themes, both palette sources and a ten-step flick were all checked in the
  sandbox.
- `~/.local/bin/omarchy-caelestia-scheme` is copy-mode in `~/dotfiles`, not a
  symlink. Both copies were updated; an edit to one alone silently diverges.

## The omarchy menu is drawn by this shell (2026-09-10)

SUPER+SHIFT+SPACE opens a caelestia drawer rather than omarchy-shell's menu
plugin. The tree is the same tree: `services/scripts/MenuModel.js` is copied
verbatim from `/usr/share/omarchy/shell/plugins/menu/MenuModel.js`, and both
readers parse the same `omarchy-menu.jsonc` (the packaged default merged under
`~/.config/omarchy/extensions/omarchy-menu.jsonc`). Only the drawing is new.

- `services/OmarchyMenu.qml` holds the model: the two `FileView`s, the merge,
  the guard batch, the providers, and `rowsFor(page, filter)`. It is a
  singleton, but the open page and the search text are not in it -- they live in
  `modules/menu/MenuList.qml`, which the drawer destroys on close, so every open
  starts at the route it was asked for.
- `modules/menu/` is the panel: `Wrapper.qml`, `Content.qml`, `MenuList.qml`,
  `items/MenuRow.qml`. It is the launcher's shape -- bottom-centred, search bar
  under the rows -- with a breadcrumb header, because the menu is a tree and the
  launcher is not.
- Icons are omarchy's. Every item in the JSONC carries a Nerd Font codepoint, so
  the icon column is `Tokens.font.mono` text rather than a `MaterialIcon`. App
  rows draw their desktop icon instead.
- Guards work: the 144 `when:` and 39 `checked:` bash expressions run as one
  batched `bash -lc` per load, so Setup > Defaults > Browser lists only the
  browsers that are installed and marks the current one.
- Providers: `fonts` and `power-profiles` are omarchy's bash one-liners, run on
  entering their page (fonts is volatile and re-runs). `apps` is filled from
  caelestia's own `Apps` list, so it carries real desktop icons.
- IPC is `menu open|toggle|close|refresh [route]`, and `drawers toggle menu`
  works too because `ScreenState` grew a `menu` flag and the drawers handler
  derives its list from those.
- Wiring: `components/ScreenState.qml`, `modules/drawers/Panels.qml`,
  `Regions.qml`, `ContentWindow.qml` (keyboard focus, focus grab, the panel
  background) and the fullscreen guard list in `modules/Shortcuts.qml`.
- Keys: up/down and Ctrl+J/K/N/P move, Tab/Shift+Tab move, Enter opens, Ctrl+L
  opens, Ctrl+H and backspace-on-empty go back, Escape goes back one page and
  closes at the top. The vim keys need control because the surface is a text
  field.

`omarchy.menu` stays enabled in `~/.config/omarchy/shell.json`, so
`omarchy-menu toggle <route>` still opens omarchy's own menu. That is the
fallback, and it is what the omarchy bar's menu button still uses when
SUPER+ALT+SPACE brings that bar back.

### Known gaps

- The menu and the launcher are both bottom-centred and neither closes the
  other, so opening one over the other overlaps them. Same as tasks and the
  calendar today.
- A page whose rows are enumerated on demand shows no row count until it has
  been opened once. Apps and Fonts are the two.
- `MenuModel.js` is a copy of a system file. An omarchy update replaces the
  original without touching the copy; diff the two after an update that changes
  the menu.

## The lock screen is caelestia's (2026-09-10)

`omarchy.lock` is in `disabledPlugins`. Caelestia's `modules/lock` takes the
`ext-session-lock` instead: wallpaper blur behind a Material 3 card with the
clock, weather, `caelestiafetch`, media transport, notification dock and the
password field, all on the live omarchy palette. PAM comes from the shell's own
`assets/pam.d/passwd` (pam_unix + faillock), so nothing under `/etc/pam.d` is
involved and `omarchy-apply-lock` no longer matters. `enableFprint` and
`enableHowdy` are off because neither fprintd nor howdy is installed.

Omarchy still decides *when* to lock. `omarchy.idle` keeps the screensaver at
150s and the lock at 300s, `SUPER+CTRL+I` still gates idling, and the
pre-suspend inhibitor still holds logind off until the session is secure. Only
the call at the end of each of those paths changed.

### Why five scripts instead of one

The calls into omarchy's lock come from processes with two different PATHs.
`systemctl --user show-environment` puts `/usr/share/omarchy/bin` first, and
Hyprland inherits that, so anything the compositor spawns finds omarchy's own
script. A login shell (`bash -lc`, which is how `omarchy.idle` shells out) puts
`~/.local/bin` first. So shadowing alone does not cover everything, and
absolute paths alone do not cover what omarchy hardcodes.

| Path                            | Reached by                                        | How it is repointed                                          |
| ------------------------------- | ------------------------------------------------- | ------------------------------------------------------------ |
| `SUPER+CTRL+L`                  | Hyprland bind                                     | `bindings.lua` names `omarchy-caelestia-lock` absolutely      |
| Lid close                       | Hyprland switch bind                              | `bindings.lua` names `omarchy-caelestia-lid-close` absolutely |
| Idle at 300s                    | `omarchy.idle` via `bash -lc omarchy-system-lock` | `~/.local/bin/omarchy-system-lock` shadow forwards            |
| Screensaver at 150s             | `omarchy.idle` via `bash -lc`                     | `~/.local/bin/omarchy-launch-screensaver` shadow guards       |
| Pre-suspend                     | `omarchy-sleep-lock.service`                      | systemd user drop-in replaces the whole `ExecStart`           |

- `~/.local/bin/omarchy-caelestia-lock` does the work: `lock lock` over IPC,
  then the xkb reset, the 1Password lock and the ttfx kill that omarchy's
  script did. A failed IPC raises a critical notification rather than leaving
  the desktop quietly open.
- `~/.local/bin/omarchy-system-lock` is a two-line forwarder to it, there only
  so the login-shell callers land in the right place.
- `~/.local/bin/omarchy-caelestia-lid-close` mirrors omarchy's, including the
  docked carve-out: a lid close with an external monitor attached is clamshell
  mode and must not lock.
- `~/.local/bin/omarchy-launch-screensaver` refuses to start when
  `lock isLocked` is true. omarchy's idle service guards the screensaver with
  `omarchy-shell lock isLocked`, which now answers "Target not found.", so
  without this a mouse twitch under the lock spawns a ttfx nobody can see.
- `~/.local/bin/omarchy-caelestia-sleep-{monitor,lock}` plus
  `~/.config/systemd/user/omarchy-sleep-lock.service.d/caelestia.conf` replace
  omarchy's pre-suspend pair. omarchy's monitor hardcodes
  `$OMARCHY_PATH/bin/omarchy-system-sleep-lock`, so it cannot be redirected and
  the drop-in swaps the whole ExecStart. The budget logic is ported verbatim:
  ask logind for `InhibitDelayMaxUSec`, keep four fifths of it, poll until
  secure, and send a critical notification if the deadline passes unsecured.
- Since 2026-09-30 the sleep-lock skips the lock for a plain hibernate. It reads
  logind's `ScheduledShutdown`, which names the pending operation while the
  delay inhibitor holds, and only exits early on `hibernate` with a nonzero
  deadline. Resume from hibernate already asks for the LUKS passphrase, so the
  lock only made you type it twice. Suspend, suspend-then-hibernate and
  hybrid-sleep still lock. The hibernates in practice come from caelestia's
  `BatteryMonitor` at `criticalLevel`.

### Why `isSecure()`

`modules/lock/Lock.qml` gained one IPC function. `isLocked` returns
`WlSessionLock.locked`, which is true the instant the lock is *requested*.
Suspending on that races the compositor and can sleep into an exposed desktop.
`secure` is the compositor confirming every output is covered, and that is what
the pre-suspend poll waits on. The only local patch to the lock module.

### Why not caelestia's own idle and sleep handling

`general.idle.timeouts` is left empty and `lockBeforeSleep` off. Caelestia's
`SessionManager` does listen for `PrepareForSleep` (and for logind's
`Session.Lock`, which is a usable second entry point), but it holds no delay
inhibitor, so locking from that signal races the suspend. Omarchy's inhibitor
is the thing that makes the pre-suspend lock reliable, and driving idle from
caelestia would also throw away the screensaver and the `SUPER+CTRL+I` toggle.

### Getting out of a bad lock

From a TTY: `qs -p ~/shell ipc call lock unlock` drops it without a password.
`omarchy restart shell` no longer helps, because omarchy-shell is not the lock
client any more.

### Known gaps

- The omarchy menu's System page still lists Lock, and it runs
  `omarchy-system-lock` from the compositor's PATH, so it reaches omarchy's
  script and does nothing. `SUPER+CTRL+L` and the session drawer's lock button
  are the working manual routes.

## Lock is manual only (2026-10-25)

Nothing locks the session on its own any more. The lock comes up only from the
session drawer's lock button, the omarchy menu's System > Lock and
SUPER+CTRL+L. Backups of every touched file are in
~/config-backups/lock-manual-only-20261025-082457.

- Idle: `idle.lock` in `~/.config/omarchy/shell.json` is 2000000 s (23 days),
  because omarchy's idle service has no "off" value and 0 locks at once. The
  screensaver at 150 s is unchanged. `~/.local/bin/omarchy-system-lock` is now a
  no-op that logs to `journalctl --user -t omarchy-system-lock`, in case the
  timer ever fires.
- Menu: `system.lock` in `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  calls `omarchy-caelestia-lock` by absolute path. This also fixes the dead
  menu entry listed under "Known gaps" above.
- Lid close: `omarchy-caelestia-lid-close` only reconciles clamshell state.
- Pre-suspend: `omarchy-sleep-lock.service` is disabled and masked. The
  `caelestia.conf` drop-in and the `omarchy-caelestia-sleep-*` scripts stay on
  disk, unused. Undo with `systemctl --user unmask omarchy-sleep-lock.service`
  then `systemctl --user enable --now omarchy-sleep-lock.service`.
- logind `Session.Lock` (`loginctl lock-session`): `modules/IdleMonitors.qml`
  ignores `onLockRequested`. `lockBeforeSleep` stays false and
  `general.idle.timeouts` stays empty.

## Lock screen trimmed, session drawer locks (2026-09-11)

- `modules/lock/Center.qml` drops `ProfilePic`. It wanted `~/.face`, which does
  not exist here, so it drew a placeholder emoji. Its margins moved onto
  `PasswordInput` so the date does not sit on top of the field.
- `modules/lock/center/Clock.qml` grew: hours 7 to 9, minutes 3.8 to 4.9 in
  12-hour mode (7 to 9 in 24-hour), the AM/PM box 2 to 2.6. Same ratios,
  spending the room the avatar freed. It still fits `sizes.lock.centerWidth`.
- `modules/session/Content.qml` replaces the logout button with a lock button,
  in the same slot, so it keeps the initial focus. Enter on a freshly opened
  drawer now locks instead of ending the session.
  - The C++ `SessionConfig` carries only the four upstream verbs, so there is
    no `session.icons.lock` or `session.commands.lock` to read. The button
    names its icon and `omarchy-caelestia-lock` directly. Adding the config
    keys would mean a plugin rebuild for one button.
  - `SessionButton.exec()` now closes the drawer afterwards. The other four
    take the session with them so it never mattered; unlocking would otherwise
    reveal the drawer still open.
  - `session.commands.logout` and `session.icons.logout` are gone from
    `~/.config/caelestia/shell.json`, because nothing reads them any more.
    Logout is still on the omarchy menu (`SUPER+SHIFT+SPACE`).

## Pomodoro timer on the bar (2026-09-29)

- A `"pomodoro"` bar entry, placed above the tray in `shell.json`, ported from
  the `pnkm0nk.omodoro` omarchy plugin without its task list and stats. The
  tasks board already covers tasks. The entry shows the session's icon, plus
  the minutes left once a session is underway: primary while focusing,
  tertiary on a break, dimmed when paused. Clicking it starts or pauses.
  Hovering opens the full timer, which has a wavy ring, the cycle dots,
  reset / play / +1 min / skip, and the settings.
- `services/PomodoroTimer.qml` owns all of it. The name is not `Pomodoro`
  because the bar entry and the popout already use that name, and a singleton
  sharing it makes the popout's `Content.qml` fail to load ("Composite
  Singleton Type Pomodoro is not creatable"). The countdown is a deadline read
  against `Time`, so a suspend or a shell restart mid-session loses nothing.
  `ServiceLoader` warms it, so a restored session still ends on time with the
  entry turned off.
- Settings live in `~/.config/caelestia/pomodoro.json`, next to `shell.json`,
  so they are in dotfiles. The popout writes that file and hand edits
  hot-reload. They are not `shell.json` keys because those would need a plugin
  rebuild. The running session lives in
  `~/.local/state/caelestia/pomodoro.json`, and the service writes it on
  transitions only.
- When a session ends, the shell plays `alarm-clock-elapsed.oga` through
  `pw-play` and sends one `notify-send`. If the next session auto-starts, the
  notification is normal. If it waits for you, it is critical and carries an
  `omarchy-exec-argv` hint, so clicking it runs `ipc call pomodoro start`.
- IPC: `qs -p ~/shell ipc call pomodoro toggle | start | pause | reset | skip |
  addMinutes <n> | status`. SUPER+P opens the drawer (below).

### Pomodoro drawer on SUPER+P (2026-09-29)

- The hover popout is the clock and its four buttons, nothing else. The
  durations and switches moved to a drawer, `modules/pomodoro/`, that rises
  from the bottom edge in the calendar's slot and has two tabs: Timer and
  Settings. `drawers toggle pomodoro` opens it, and SUPER+P runs that.
- The popout and the drawer's Timer tab are the same component,
  `modules/pomodoro/TimerView.qml`. The popout file is a ten-line wrapper
  around it. The tab strip is the dashboard's own `Tabs.qml`, imported rather
  than copied.
- Keys. Tab switches tabs, escape closes. On Timer: h/l pick a button (it gets
  a ring), enter presses it, space starts or pauses, 0 resets, +/- move the end
  by a minute. On Settings: j/k pick a row, h/l step a number or flip a switch,
  0 puts the row back to its default, enter types a number (enter saves, escape
  abandons). The defaults live in `PomodoroTimer.defaults`, which the file
  loader now reads from too.
- Closing rules are the calendar's. Opened by key with the pointer elsewhere,
  it stays until the pointer has been on it. After that, leaving closes it
  (`pomodoroShortcutActive` in `drawers/Interactions.qml`). A change of focused
  window closes it, and so does the launcher, the tasks board or the calendar
  opening, since they share the bottom edge.
- The drawer takes each tab's height and animates between them, like the
  dashboard does. A shared height left the clock floating in a page sized for
  the settings list.
- `~/.config/hypr/bindings.lua`: SUPER+P unbound from pseudotile and bound to
  the drawer. Pseudotile moved to SUPER+SHIFT+P, which drops omarchy's Google
  Photos webapp binding.
- Untested: the close-on-leave rule with a real pointer. In the sandbox,
  `movecursor` warps never reach a drawer holding a focus grab. The calendar
  fails the same warp test, so the test says nothing either way. Focus change,
  keys, tabs and the drawer handoffs were tested in the sandbox.

## Three tabs on the top border (2026-11-24)

- `bar.layout` picks the bar per screen: `tabs`, the default, or `vertical`,
  upstream's bar down the left edge. The enum is C++
  (`plugin/src/Caelestia/Config/enums.hpp`, `barconfig.hpp`), so adding a
  layout needs a plugin rebuild; switching between the two does not. Switch
  with the shell stopped: switching under a running shell can strand a
  popout's blob until the next restart.
- `modules/bar/TabBar.qml` cuts `bar.entries` at its first two spacers into
  three tabs hanging from the top border. With the usual entries that is the
  workspaces and minimised windows on the left, the clock in the centre, and
  pomodoro, tray, status icons and power on the right. The active window
  entry has no horizontal form and is left out. Each tab is a blob in
  `drawers/ContentWindow.qml`, `Tokens.sizes.bar.tabHeight` (32px) deep, so
  the frame's own fillets join it to the border.
- The entries are new files in `modules/bar/components/tabs/`. The omarchy
  workspace logic moved out of `Workspaces.qml` into `WorkspaceSlots.qml`, and
  both layouts use it. Only one layout may run on a screen: two copies would
  run two adopt timers that fight.
- Popouts drop out of the tab under the pointer instead of sliding out of the
  bar (`popouts/ClipWrapper.qml`, `fromTop`). Power has no popout; a click
  still toggles the session drawer. A popout may only grow as wide as its side
  of the screen, short of the centre tab, so its blob never fuses with the
  clock's. Long audio device names are what reach that far, so the audio
  popout cuts them short (`AudioPopout.qml`; `StyledRadioButton.qml` elides).
- The dashboard grows out of the clock like a dynamic island instead of
  dropping below it. `dashboard/Wrapper.qml` moves its own rect from the
  centre tab's to its resting one, top pinned to the border. The content is
  laid out once at its final size and shows through a clip inset by its own
  padding, so the cut edge stays inside the rounded corners while it grows.
  The clock fades out over the first 40% of the growth and the content fades
  in over the second half. The centre tab's blob steps aside while the
  dashboard is out, so one blob draws the shape, and that blob never deforms.
  It opens from the clock, or from the top border along its width, never from
  a side tab. On a narrow screen it rests left of centre to stay clear of the
  right tab.
- Notifications, the sidebar and the messages column start under the right
  tab. The sidebar opens from the rightmost 200px of the bottom border, since
  the right tab now covers the top-right corner. Windows keep clear of the
  whole tab strip (`Exclusions.qml`), and a fullscreen window folds the tabs
  away.
- The wheel over the workspace dots walks the workspaces; elsewhere over the
  tabs it is volume on the right half of the screen and brightness on the
  left.
- `drawers/Panels.qml`: a drawer folded to no width no longer counts as under
  a popout. The closed OSD and session drawer sit on the right edge, so a
  popout from the right tab put on its opaque square-cornered backing for
  nothing.
- `~/.config/caelestia/shell.json`: the microphone status icon is on, and
  bluetooth sits before network.
- `~/shell/build` was reconfigured with the uv-installed cmake, since the
  system `/usr/bin/cmake` that generated it is gone; it still builds with
  `/usr/bin/ninja`.
- Seen at rest on all three monitors, the 1.25x laptop panel included. Only
  the sandbox has driven the hover, the island and the popouts so far. Not
  checked anywhere yet: notification popups (the sandbox cannot own the
  notification DBus name) and the minimised popout (the sandbox has nothing
  minimised).
- 2026-11-24, round 3. The tabs are shallower: `tabHeight` went from 32 to 24
  in `plugin/src/Caelestia/Config/tokens.hpp` (it can also be set per user in
  `shell-tokens.json`), so the visible strip is 34px instead of 42. Each tab
  centres its row over the whole visible shape, border included, instead of
  only the part below the border, which had the text sitting low. The centre
  tab was about 7px deeper and wider than the others because the closed
  dashboard still stood on it as a second blob of the same rect, and the two
  bulged where they met. `dashBg` in `drawers/ContentWindow.qml` now draws
  nothing until the dashboard opens, and starts at the tab's rounding, so the
  hand-over is one blob swapping for an identical one. The clock and date use
  `m3tertiary`, the accent the vertical bar's clock uses. The pomodoro is off
  in `bar.entries` (`enabled: false`, the code stays), so the right tab's
  separator now sits between the tray and the status icons. Measured in the
  sandbox at 1536 wide: the right tab is 291px and the open dashboard sits
  334px and 333px from the edges, centred. That leaves 6px before it gets
  nudged left, and "100%" battery takes one more digit than "99%".
- 2026-11-24, round 4. The island no longer stutters on open. Building the
  dashboard on every open held up the first frame of the growth by 441ms
  (measured with `QSG_RENDER_TIMING=1` on the live shell), so the island
  froze and then jumped. It is now built once, synchronously, when the shell
  starts, and kept. Closed, it is disabled and fully transparent rather than
  invisible, because layouts drop invisible children; built in the
  background or held invisible, it came back with an empty tab strip and the
  calendar rows piled up. Everything in it that polls or animates keys off
  `enabled`: the CPU, GPU, memory, storage, network and audio `ServiceRef`s,
  the media position timers, the bongo cat GIF, the lyrics spinner, and the
  endless animations in `CoverArt`, `CircularProgress`, `StyledSlider` and
  `StyledProgressBar`. Weather and agent limits refresh on open instead of
  on creation. `Menu` only takes a layer while it fades (folded, it held a
  window-sized texture for as long as its owner lived), and `SplitButton`
  folds its menu when it is disabled. The dashboard now reopens on the tab
  it closed on. It costs about 45MB per screen, and the shell sits idle while
  it is closed. A missed GIF had it waking four times a second, at about 1% of
  a core.
- 2026-11-24, round 4. The workspace dots were never the slow part: the
  shell renders a steady 60fps through a switch, at under 1ms a frame.
  Hyprland's window slide is gone instead. `workspaces` in
  `~/.config/hypr/looknfeel.lua` is a 200ms fade (`speed = 2`,
  `style = "fade"`); the old line is in `looknfeel.lua.bak.*`.
- 2026-11-24, round 4. The dashboard rests centred on every tab. A wide tab
  (media, performance) used to be pushed left to clear the right tab; now it
  reaches over the side tabs. The entries it covers fade out over the first
  40% of the growth and stop taking the pointer
  (`TabBar.underDashboard`), so hovering there keeps the dashboard open.
- 2026-11-24, round 4. A popout, the sidebar or a notification popup wider
  than its tab no longer leaves its top corner hanging in the gap beside the
  tab. The tab grows out over the panel's width as the panel drops, fully
  grown once the panel is two corners deep (`TabBg.leftReach`/`rightReach`
  in `drawers/ContentWindow.qml`). Once grown, the tab's bottom corner and
  the panel's top corner on that side go square and the pair stops
  blending, because a smooth union of two edges in line bulges about 4px
  where they meet. The panel also reaches up into the tab, since two
  unblended shapes that only touch leave a faint seam.
- 2026-11-24, round 4. The top inner corners match the windows. Where a side
  tab meets a side wall, the corner came from the 18px smoothing fillet. A
  new `BlobRect.sideWallSmoothing` (plugin, `Blobs/`) sets the radius a rect
  blends into the left and right walls with; the tabs use `border.rounding`,
  like the frame's bottom corners, and keep the smoothing against the top
  border. Measured on eDP-1, the top and bottom inner corners trace the same
  curve.
- 2026-11-25, round 6. A tab comes and goes in the right gap
  (`TabBar.GapTab`), centred there and kept three smoothings clear of its
  neighbours. It drops out of the border as it comes (`TabBg.reveal`), folds
  away while a neighbour grows out into it, and folds with the rest under a
  fullscreen window. The closed dashboard's `CoverVisualiser` holds its bars
  still while disabled, so it never redraws for nothing while CAVA runs.
- 2026-11-25, round 6. In the tabs layout a notification no longer pops up
  as a card under the right tab. It drops in as a one-line tab in the right
  gap (`components/tabs/TabNotification.qml`): icon, app name, summary.
  Popups take turns (`Notifs.queued`/`head`): the oldest still up shows,
  the rest wait, and a popup's expiry only starts counting once it shows
  (`NotifData.timer`). Hovering holds the expiry, a left click runs the
  default action or dismisses one with none, a right click dismisses, and a
  critical one stays until dismissed. `notifs dismissOne` dismisses the one
  showing. The old card list stays empty while queued. The new token
  `bar.notifTabWidth` caps its width at 400px.
- 2026-11-25, round 7. The notification tab folds into the border while the
  open dashboard comes within three smoothings of it
  (`GapTab.nearDashboard`). Faded under the island instead, it left a bump on
  the island's side.
- 2026-11-25, round 7. The dashboard opens faster. Only the current dashboard
  tab is enabled and only the tabs in view are drawn (`dashboard/Content.qml`).
  `dashboard/Wrapper.qml` draws the content once, faintly, at startup, so the
  first open does not pay for it. The CPU, memory, storage and GPU services
  take one reading at startup through a `ServiceRef` (`ServiceLoader.qml`), so
  the first open has numbers to show. `AgentUsage` skips files that have not
  changed (`rawRecords`), and the agents tab's provider chips are keyed by id
  through a `ScriptModel` (`agents/ProviderPicker.qml`). Measured in the
  sandbox at 1920x1200 and 1.25x: the first open after start went from
  300-670ms, with freezes of 84-270ms, to 194-199ms with no frame over 26ms.
  Later opens take 192-202ms.
- 2026-11-25, round 8. The visualiser along the gaps and the now playing tab
  are gone, for CPU. With a quiet rain stream playing, the always-on
  visualiser had the shell at about 57% of one core across three monitors:
  CAVA ran all the time, and its auto-sensitivity turned near silence into
  moving bars, so the strip never stopped redrawing. Removed: `StripVisualiser`
  (`Components/stripvisualiser.cpp`), `TabNowPlaying.qml`, the tokens
  `bar.nowPlayingWidth`, `visualiserBarWidth` and `visualiserLineHeight`,
  the config key `bar.scrollActions.seek`, `ScreenState.dashboardTabRequested`
  and the per-tab `key` in `dashboard/Content.qml`. The left gap is empty
  again. Measured on the live shell with the same stream playing and the
  pointer resting: 0-1% of a core, in 10s windows. While the pointer moved
  over the bar and the dashboard, windows read 19-44%. CAVA now runs only
  while the open dashboard's Media cover holds it; the background visualiser
  that could also hold it is off by default and the whole background layer is
  off in shell.json.

- 2026-11-26, round 9. A popout wider than its tab now drops out of it as
  one shape, at real speed too. Three things broke it. The tab grew out over
  a popout only as the popout deepened, so in the first and last frames the
  popout's own background hung past the tab as a dark sliver. The popout
  squashed sideways as it dropped (its deform) while the tab ran straight,
  so their shared edge stepped by a few pixels until it settled. And while
  shallow, the tab's corner and the popout's were both half rounded at the
  same x, which wiggled the edge. Now `TabBg.leftReach`/`rightReach` carry
  `joined` (how far the two run on as one shape, from how far the panel
  reaches past the tab) apart from `grown` (how far the tab has grown out,
  from how deep the panel is too). A popout much wider than its tab is
  joined from its first frame: square where they meet, no blending between
  them, no deform. Its background reaches no further than the tab does
  while shallow (`PanelBg.clampLeft`/`clampRight`, untrimmed span in
  `spanX`/`spanWidth`), and `ClipWrapper` hides the same strip of its
  content (`insetLeft`/`insetRight`). Measured in the sandbox at real speed
  over six opens and closes: the shared edge stays straight within a pixel
  from about 58px deep on.
- 2026-11-26, round 9. The messages column joins the right tab like the
  sidebar does: `messagesBg` is in the right tab's `hanging` list. Only the
  part of a panel inside the walls counts as reaching past a tab: the
  column, and the sidebar, slide in from beyond the right wall, and that
  off-screen part used to read as reaching past the right tab on the right,
  joining them from the first frame with a hard corner and a 1px step. Now
  they blend like any two blobs until the panel's edge is a couple of
  corners past the tab's, and the tab then runs on into it.
- 2026-11-26, round 9. The dashboard opens only from the clock tab
  (`Interactions.inDashboard`). It used to open from the top border along
  the whole width it rests at, so pushing the pointer up anywhere near the
  middle of the screen opened it. Once out, the island as it stands, plus
  the border rounding around it, keeps it open.
- 2026-11-26, round 10. The right tab shows the battery icon without the
  percentage next to it (`TabStatusIcons.qml`, battery delegate), and the
  microphone icon is off (`bar.statusIcons` in shell.json). The audio popout
  still has the mic controls.

## Omarchy 4.5 update (2026-11-24)

- `omarchy-system-{logout,reboot,shutdown}` are gone, replaced by
  `omarchy-system <verb>`. The session drawer's shutdown and reboot named the
  old binaries and did nothing; `shell.json` now passes
  `["omarchy-system", "reboot"]` and `["omarchy-system", "shutdown"]`.
- Omarchy now ships its own per-monitor workspaces,
  `default/hypr/monitor-workspaces.lua`, numbered in blocks of ten. It
  reconciles on start, config reload and hotplug, and treats the named
  `<monitor>:<slot>` workspaces as foreign, so every theme switch
  (`hyprctl reload`) and every monitor plug pushed monitors onto 1/11/21 before
  the per-monitor plugin pulled them back. `~/.config/hypr/hyprland.lua` sets
  `o.workspaces.reconcile` to a no-op. The `SUPER+N` keys stay on the plugin,
  which unbinds omarchy's.
- Omarchy now binds `ALT + SPACE` to dictation; `bindings.lua` unbinds it.

