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
