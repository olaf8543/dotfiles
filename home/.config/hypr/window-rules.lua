-- Personal window rules, ported from the legacy hypr_legacy/window-rules.conf.
-- See https://wiki.hypr.land/Configuring/Basics/Window-Rules/

o.window("xdg-desktop-portal-gtk", {
    name = "float-file-picker",
    float = true,
    size = { "(monitor_w*0.6)", "(monitor_h*0.7)" },
})

o.window("org.omarchy.yazi", {
    name = "float-yazi",
    float = true,
    size = { "(monitor_w*0.6)", "(monitor_h*0.7)" },
})

o.window("clipse", {
    name = "float-clipboard",
    float = true,
    size = { "(monitor_w*0.5)", "(monitor_h*0.6)" },
})

o.window("chrome-www.desmos.com__scientific-Default", {
    name = "float-calculator",
    float = true,
    size = { "(monitor_w*0.3)", "(monitor_h*0.5)" },
})

o.window({ initial_title = "Edit track information — Strawberry Music Player" }, {
    name = "float-strawberry",
    float = true,
    size = { "(monitor_w*0.5)", "(monitor_h*0.9)" },
})

-- Terminals launched with --app-id=TUI.float, e.g. the Pybpm launcher.
o.window("^TUI\\.float$", {
    name = "float-tui",
    float = true,
    size = { "(monitor_w*0.4)", "(monitor_h*0.5)" },
})

o.window("ticktick", {
    name = "pseudosmaller",
    pseudo = true,
    size = { "(monitor_w*0.95)", "(monitor_h*0.9)" },
})

o.window("chrome-calendar.google.com__calendar_u_0_r_tasks-Profile_2", {
    name = "pseudosmallercal",
    pseudo = true,
    size = { "(monitor_w*0.95)", "(monitor_h*0.9)" },
})

-- Everything that shows the POS under test lands on the built-in panel's
-- workspace 5, whatever is focused, so a test run never takes over the
-- monitor being worked on. `silent` keeps focus where it is.
--
-- Per-monitor workspaces name each workspace "<monitor description>:<n>",
-- so the target is eDP-1's description rather than "5" (which would follow
-- the focused monitor) or the connector name (see monitors.lua).
local pos_workspace = "name:Lenovo Group Limited 0x41B5:5 silent"

-- The POS screen served by the pos-dev VM (./ign/vm/view.sh). Class only:
-- virt-viewer maps its window before it knows which guest it is attached
-- to, so neither `title` nor `initial_title` matches "pos-dev" in time.
-- Any other VM viewed with virt-viewer lands here too.
o.window("^virt-viewer$", {
    name = "pos-vm-screen",
    workspace = pos_workspace,
})

-- The GUI container run on the laptop instead of in the VM
-- (./ign/vm/hybrid.sh): Front of House and Back of House are two windows.

o.window("^(Desktop)$", {
    name = "pos-front-of-house",
    workspace = pos_workspace,
})

o.window("^(Backoffice)$", {
    name = "pos-back-of-house",
    workspace = pos_workspace,
})
