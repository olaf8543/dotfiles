-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("hypr.window-rules")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- Theme Qt apps from the current Omarchy palette instead of GTK's Adwaita.
-- qt6ct reads ~/.config/qt6ct/, which omarchy-qt-theme regenerates on every
-- theme switch. Overrides the gtk3 default set in default/hypr/envs.lua.
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")

-- Omarchy 4.5's default/hypr/monitor-workspaces.lua numbers workspaces in
-- blocks of ten per monitor and reconciles on start, config reload (every
-- theme switch) and monitor hotplug. It counts only positive ids as a monitor's
-- own, so the named "<monitor>:<slot>" workspaces of the per-monitor plugin
-- and the caelestia bar never qualify: each reconcile pushed every monitor onto
-- workspace 1, 11 or 21, then the plugin pulled it back. Its hooks call
-- M.reconcile through the table, so a no-op here disables all of them.
if o.workspaces then
  o.workspaces.reconcile = function() end
end

-- Omarchy 4.6 puts a titlebar on every floating window (toggles.lua loads
-- them). No floating window gets one here. This sits after toggles so it
-- also beats Omarchy's own per-app no_bar rules, Chromium's "csd" included.
hl.window_rule({ match = { class = ".*" }, ["hyprbars:no_bar"] = true })
