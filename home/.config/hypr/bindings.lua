-- Personal keybinding overrides, ported from the legacy hypr_legacy/bindings.conf.
--
-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- Per-monitor workspaces: SUPER+N acts on the focused monitor.
-- Added by the Per-monitor Workspaces bar widget. Loaded first so that the
-- unbinds below reach its keys too: it claims some of ours -- SUPER+L for
-- "Toggle workspace layout" -- and o.bind appends rather than replaces, so a
-- key it holds has to be unbound after it loads, not before. pcall so that a
-- missing or broken plugin costs its own bindings rather than this file.
pcall(dofile, os.getenv("HOME") .. "/.config/omarchy/plugins/mmsbrggr.per-monitor-workspaces/hypr/init.lua")

-- Free up the keys the legacy config repurposed. Arrows lose window focus
-- because hjkl takes over, and the vim keys lose their Omarchy defaults.
hl.unbind("SUPER + LEFT")
hl.unbind("SUPER + RIGHT")
hl.unbind("SUPER + UP")
hl.unbind("SUPER + DOWN")
hl.unbind("SUPER + G")
hl.unbind("SUPER + J")
hl.unbind("SUPER + K")
hl.unbind("SUPER + L")
hl.unbind("SUPER + SLASH")
hl.unbind("SUPER + ALT + SLASH")
hl.unbind("SUPER + ALT + G")

-- Defaults replaced further down.
hl.unbind("SUPER + SHIFT + A")
hl.unbind("SUPER + SHIFT + B")
hl.unbind("SUPER + SHIFT + E")
hl.unbind("SUPER + SHIFT + C")
hl.unbind("SUPER + SHIFT + W")
hl.unbind("SUPER + SHIFT + G")
hl.unbind("SUPER + SHIFT + M")
hl.unbind("SUPER + SHIFT + N")
hl.unbind("SUPER + SHIFT + P")
hl.unbind("SUPER + SHIFT + S")
hl.unbind("SUPER + SHIFT + SLASH")
hl.unbind("SUPER + SHIFT + SPACE")
hl.unbind("SUPER + ALT + SPACE")
hl.unbind("SUPER + CTRL + A")
hl.unbind("SUPER + CTRL + B")
hl.unbind("SUPER + CTRL + T")
hl.unbind("SUPER + CTRL + V")
hl.unbind("SUPER + CTRL + W")
hl.unbind("SUPER + P")
hl.unbind("XF86Calculator")

-- Focus with vim keys.
o.bind("SUPER + H", "Focus left", hl.dsp.focus({ direction = "l" }))
o.bind("SUPER + L", "Focus right", hl.dsp.focus({ direction = "r" }))
o.bind("SUPER + K", "Focus up", hl.dsp.focus({ direction = "u" }))
o.bind("SUPER + J", "Focus down", hl.dsp.focus({ direction = "d" }))

-- Throw the current workspace at another monitor.
o.bind("SUPER + SHIFT + H", "Move workspace to left monitor", hl.dsp.window.move({ monitor = "l" }))
o.bind("SUPER + SHIFT + L", "Move workspace to right monitor", hl.dsp.window.move({ monitor = "r" }))
o.bind("SUPER + SHIFT + K", "Move workspace to up monitor", hl.dsp.window.move({ monitor = "u" }))
o.bind("SUPER + SHIFT + J", "Move workspace to down monitor", hl.dsp.window.move({ monitor = "d" }))

-- Menus and bar. These two are swapped relative to the Omarchy defaults.
-- SUPER+SHIFT+SPACE is bound further down, with the rest of the caelestia keys.
o.bind_toggle("SUPER + ALT + SPACE", "Toggle top bar", "bar")
o.bind("SUPER + SLASH", "Keybindings menu", "omarchy-menu-keybindings")

-- Applications.
o.bind("SUPER + B", "Browser", "omarchy-launch-browser")
-- spf draws images only over the kitty protocol, which neither Alacritty nor
-- foot speaks, so the default terminal is as good as any. BAT_THEME matches
-- the fish spf wrapper, which this launch bypasses.
o.bind("SUPER + E", "Superfile", "omarchy-launch-tui --app-id=org.omarchy.spf env BAT_THEME=ansi spf")
o.bind("SUPER + N", "Notes", { launch = "obsidian", focus = "^obsidian$" })
o.bind("SUPER + SHIFT + E", "File manager", { omarchy = "nautilus" })
o.bind("SUPER + SHIFT + N", "Obsidian", { launch = "obsidian", focus = "^obsidian$" })
o.bind("SUPER + SHIFT + T", "Activity", { tui = "btop" })
o.bind("SUPER + SHIFT + SLASH", "Passwords", { launch = "bitwarden" })
o.bind("SUPER + SHIFT + SEMICOLON", "TempFile", os.getenv("HOME") .. "/dotfiles/scripts/tempfile")
o.bind("SUPER + ALT + T", "Tag current song",
    "xdg-terminal-exec --app-id=TUI.float -e " .. os.getenv("HOME") .. "/scripts/tagsong")
o.bind("SUPER + Q", "Quick Question",
    "xdg-terminal-exec --app-id=TUI.float -e pi --model gpt-6-luna")

-- Web apps.
o.bind("SUPER + SHIFT + G", "Gmail", { webapp = "https://mail.google.com" })
o.bind("SUPER + SHIFT + M", "Google Messages", { webapp = "https://messages.google.com/web/conversations", focus = true })
o.bind("SUPER + SHIFT + CTRL + M", "WhatsApp", { webapp = "https://web.whatsapp.com/", focus = true })
o.bind("SUPER + SHIFT + R", "Tasks", { webapp = "https://calendar.google.com/calendar/u/0/r/tasks", focus = true })
o.bind("SUPER + CTRL + M", "Music", { webapp = "https://music.youtube.com/" })
o.bind("XF86Calculator", "Calculator", { webapp = "https://www.desmos.com/scientific" })

-- Notifications.
o.bind("SUPER + CTRL + T", "Show time", "omarchy-notification-time")
o.bind("SUPER + CTRL + B", "Show battery remaining", "omarchy-notification-battery")

-- Capture and clipboard.
o.bind("SUPER + SHIFT + S", "Screenshot region to clipboard", "omarchy-capture-screenshot region")
o.bind("SUPER + CTRL + V", "Clipboard", "xdg-terminal-exec --app-id=clipse -e clipse")

-- Pseudotile moves off SUPER+P, which opens the pomodoro drawer below. It
-- takes the key Google Photos had.
o.bind("SUPER + SHIFT + P", "Pseudo window", hl.dsp.window.pseudo())

-- Special workspaces.
o.bind("SUPER + G", "Minimize window", hl.dsp.window.move({
    workspace = "special:omarchy-minimized",
    follow = false,
}))

-- Caelestia shell (omarchified, ~/shell): omarchy's notification and OSD
-- plugins are disabled in ~/.config/omarchy/shell.json, so the keys that
-- talked to them now talk to the caelestia instance. Same keys, same effect.
local caelestia_ipc = "qs -p " .. os.getenv("HOME") .. "/shell ipc call "
local caelestia_lock = os.getenv("HOME") .. "/.local/bin/omarchy-caelestia-lock"

hl.unbind("SUPER + comma")
hl.unbind("SUPER + SHIFT + comma")
hl.unbind("SUPER + CTRL + comma")
hl.unbind("SUPER + ALT + comma")
hl.unbind("SUPER + SHIFT + ALT + comma")
o.bind("SUPER + comma", "Dismiss last notification", caelestia_ipc .. "notifs dismissOne")
o.bind("SUPER + SHIFT + comma", "Dismiss all notifications", caelestia_ipc .. "notifs dismissAllPopups")
o.bind("SUPER + CTRL + comma", "Toggle silencing notifications", caelestia_ipc .. "notifs toggleDnd")
o.bind("SUPER + ALT + comma", "Invoke last notification", caelestia_ipc .. "notifs invokeLast")
o.bind("SUPER + SHIFT + ALT + comma", "Open notification history", caelestia_ipc .. "drawers toggle sidebar")

-- The Omarchy menu, drawn by the caelestia shell instead of omarchy-shell's
-- own plugin. Same tree, read from the same omarchy-menu.jsonc, so a route
-- works here exactly as `omarchy-menu toggle <route>` does -- which still
-- works too, and opens the omarchy-shell menu, if this one ever misbehaves.
o.bind("SUPER + SHIFT + SPACE", "Omarchy menu", caelestia_ipc .. "menu toggle root")

-- Hardware panels stay on SHIFT so CTRL is free for the notification binds
-- above. Each opens the caelestia nexus page as a detached popout (Esc or
-- focus loss closes it).
o.bind("SUPER + SHIFT + A", "Audio", caelestia_ipc .. "popouts toggle audio")
o.bind("SUPER + SHIFT + B", "Bluetooth", caelestia_ipc .. "popouts toggle bluetooth")
o.bind("SUPER + SHIFT + W", "Wifi", caelestia_ipc .. "popouts toggle network")

-- Equaliser. A face of the caelestia OSD rather than a nexus page, so it opens
-- on the right edge where the volume sliders live and takes the keyboard while
-- it is up: left/right pick a band, up/down move it, 0 flattens all three.
--
-- code:21 is the "=" key. Omarchy's resize cluster binds it that way in
-- default/hypr/bindings/tiling.lua, so the unbind has to use the same form --
-- "SUPER + equal" is a different key string and does not match it.
-- Replaces "Shrink window left".
hl.unbind("SUPER + code:21")
o.bind("SUPER + code:21", "Equaliser", caelestia_ipc .. "drawers toggle osdEqualiser")

-- Power/system and calendar keys open the caelestia equivalents: the session
-- drawer replaces the omarchy system menu, the dashboard carries the calendar.
hl.unbind("SUPER + ESCAPE")
hl.unbind("XF86PowerOff")
hl.unbind("SUPER + CTRL + ALT + D")
o.bind("SUPER + ESCAPE", "Power menu", caelestia_ipc .. "drawers toggle session")
o.bind("XF86PowerOff", "Power menu", caelestia_ipc .. "drawers toggle session", { locked = true })
-- SUPER+D is the everyday key; the omarchy default stays bound so muscle
-- memory still works. A dashboard opened by either takes the keyboard, where
-- h and l walk its tabs and Escape closes it.
o.bind("SUPER + D", "Dashboard (calendar)", caelestia_ipc .. "drawers toggle dashboard")
o.bind("SUPER + CTRL + ALT + D", "Dashboard (calendar)", caelestia_ipc .. "drawers toggle dashboard")

-- Calendar. A caelestia drawer of its own rather than the dashboard's calendar
-- card: a month grid with the Google Calendar events the
-- omarchy-calendar-sync timer writes, the selected day's agenda beside it, and
-- a day cursor that the arrow keys, hjkl and the pointer all drive. Replaces
-- the hey.com webapp that used to hold this key.
o.bind("SUPER + SHIFT + C", "Calendar", caelestia_ipc .. "drawers toggle calendar")

-- Google Tasks. SUPER+R used to toggle the worrylist scratchpad holding the
-- gtasks TUI; the caelestia panel replaces that window, drives the same board
-- through `gtasks serve`, and answers to the same keys.
o.bind("SUPER + R", "Tasks", caelestia_ipc .. "drawers toggle tasks")

-- Pomodoro. The bar entry's hover popout shows the clock; this drawer has the
-- clock on one tab and the durations and switches on the other, and takes the
-- keyboard.
o.bind("SUPER + P", "Pomodoro", caelestia_ipc .. "drawers toggle pomodoro")

-- Google Messages. SUPER+M used to toggle the msgpad scratchpad; the caelestia
-- panel replaces that window, drives a paired Messages-web session through
-- `gmessagesd serve`, and shows the same texts as the phone and the webapp on
-- SUPER+SHIFT+M.
o.bind("SUPER + M", "Messages", caelestia_ipc .. "drawers toggle messages")

-- One launcher: SUPER+SPACE opens the caelestia launcher instead of the
-- omarchy menu, which stays reachable on SUPER+SHIFT+SPACE.
hl.unbind("SUPER + SPACE")
o.bind("SUPER + SPACE", "App launcher", caelestia_ipc .. "drawers toggle launcher")

-- Display brightness through caelestia so its OSD shows; caelestia cannot see
-- brightnessctl changes made behind its back. Pinned to eDP-1: the externals
-- have no working DDC through the dock, so only the laptop backlight is real
-- (matches the omarchy scripts). Keyboard backlight keys stay on the omarchy
-- scripts (caelestia does not manage keyboard backlight).
hl.unbind("XF86MonBrightnessUp")
hl.unbind("XF86MonBrightnessDown")
hl.unbind("SHIFT + XF86MonBrightnessUp")
hl.unbind("SHIFT + XF86MonBrightnessDown")
o.bind("XF86MonBrightnessUp", "Brightness up", caelestia_ipc .. "brightness setFor eDP-1 +5%",
    { locked = true, repeating = true })
o.bind("XF86MonBrightnessDown", "Brightness down", caelestia_ipc .. "brightness setFor eDP-1 5%-",
    { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessUp", "Brightness maximum", caelestia_ipc .. "brightness setFor eDP-1 100%",
    { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessDown", "Brightness minimum", caelestia_ipc .. "brightness setFor eDP-1 1%",
    { locked = true, repeating = true })

-- Lock screen. The omarchy.lock plugin is disabled in
-- ~/.config/omarchy/shell.json and caelestia's lock takes the session instead,
-- so both keys point at the wrapper that requests it. Absolute paths, not bare
-- names: Hyprland spawns with /usr/share/omarchy/bin ahead of ~/.local/bin, so
-- a bare "omarchy-system-lock" would find omarchy's own script and reach the
-- plugin that is no longer loaded. (Anything started through a login shell,
-- such as the omarchy idle service, does find the ~/.local/bin shadow.)
--
-- Replaces "Lock system" and the lid-close handler. The lock is manual only,
-- so the lid handler just reconciles clamshell state and never locks.
hl.unbind("SUPER + CTRL + L")
hl.unbind("switch:on:Lid Switch")
o.bind("SUPER + CTRL + L", "Lock system", caelestia_lock)
o.bind("switch:on:Lid Switch", nil, os.getenv("HOME") .. "/.local/bin/omarchy-caelestia-lid-close",
    { locked = true })

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
-- Omarchy 4.5 binds ALT + SPACE to dictation; apps use that key here.
hl.unbind("ALT + SPACE")
if o.dictation_installed and o.dictation_installed() then
  o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end
