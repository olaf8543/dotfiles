-- Extra autostart processes, ported from the legacy hypr_legacy/autostart.conf.
-- Each is guarded so a machine without the app still starts cleanly.

if o.cmd_present("kanata") then
    o.exec_on_start("kanata -c ~/.config/kanata.kbd")
end

if o.cmd_present("clipse") then
    o.exec_on_start("clipse -listen")
end

-- Caelestia shell (omarchified, built from ~/shell): bar, dashboard,
-- notifications, OSD, sidebar and session drawer. Runs beside omarchy-shell,
-- which keeps menu, lock, idle, polkit, wallpaper and the panels. The omarchy
-- bar plus its notification and OSD plugins are turned off (bar-off toggle,
-- disabledPlugins in ~/.config/omarchy/shell.json).
o.exec_on_start(os.getenv("HOME") .. "/.local/bin/caelestia-shell-omarchy")

-- EasyEffects as a windowless background service. The shell's equaliser OSD
-- (services/Equaliser.qml) talks to its socket and does nothing without it.
-- Opening EasyEffects later attaches to this instance, and closing the window
-- leaves the service running.
if o.cmd_present("easyeffects") then
    o.exec_on_start("easyeffects --service-mode --hide-window")
end

-- Aquamarine 0.15.0 leaves the kernel CRTC of a removed connector active, so a
-- DisplayPort output unplugged and plugged back in inside one session comes up
-- at 0x0 and stays black (hyprwm/aquamarine#386). The watcher notices that and
-- bounces through a console VT, which releases the CRTC.
o.exec_on_start(os.getenv("HOME") .. "/.local/bin/omarchy-display-recover watch")

-- The omarchy bar stays hidden (bar-off) and parks above the screen by its own
-- height. After a dock hotplug Hyprland can lay it out inside caelestia's top
-- strip instead, leaving its 1px bottom edge as a line under the tabs on the
-- externals. The watcher checks after each hotplug and re-parks it only when
-- it overlaps a screen.
o.exec_on_start(os.getenv("HOME") .. "/.local/bin/omarchy-bar-repark watch")

-- Thumb buttons on the Elecom HUGE trackball. xremap grabs event9 only, so
-- kanata keeps the keyboards and every other pointer is left alone. The three
-- bindings live in ~/.config/xremap/config.yml, and --watch=config rereads that
-- file on save, so a rebind needs no restart of anything.
--
-- Per-window bindings go in that same YAML, not here. Add a keymap block with
-- an `application` filter and it beats the global block for matching windows:
--
--     - name: Browsers keep back and forward
--       application:
--         only: [chromium, firefox]
--       remap:
--         BTN_FORWARD: M-Right
--         BTN_BACK: M-Left
--
-- `only` takes the Hyprland window class, which `hyprctl activewindow | grep
-- class` prints for the focused window. `not:` inverts the filter.
if o.cmd_present("xremap") then
    o.exec_on_start([[xremap --device "Getech HUGE TrackBall" --mouse --watch=config,device ~/.config/xremap/config.yml]])
end

-- Claude desktop app, kept running only so its Remote Control environment for
-- ~/Work stays online. The "Daily standup (laptop)" cloud scheduled task runs
-- in that environment and fails with ENVIRONMENT_UNAVAILABLE whenever the app
-- is closed. The window goes to a hidden special workspace (window-rules.lua).
if o.cmd_present("claude-desktop") then
    o.launch_on_start("claude-desktop")
end
