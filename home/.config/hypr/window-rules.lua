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

-- Hyprland creates a missing named workspace on whichever monitor has focus,
-- so launching view.sh from the middle monitor put "eDP-1:5" there, and the
-- laptop bar's slot 5 jumped across screens. Pin the name to the panel.
hl.workspace_rule({
    workspace = "name:Lenovo Group Limited 0x41B5:5",
    monitor = "desc:Lenovo Group Limited 0x41B5",
})

-- The POS screen served by the pos-dev VM (./ign/vm/view.sh). Class only:
-- virt-viewer maps its window before it knows which guest it is attached
-- to, so neither `title` nor `initial_title` matches "pos-dev" in time.
-- Any other VM viewed with virt-viewer lands here too. view.sh runs it under
-- XWayland, where the class is "Virt-viewer"; native Wayland says "virt-viewer".
o.window("^[Vv]irt-viewer$", {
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


-- ---------------------------------------------------------------------------
-- Caelestia look'n'feel
--
-- Ported from caelestia's hypr/hyprland/rules.lua. Appearance only: nothing
-- here floats, sizes, or moves a window that Omarchy did not already, and no
-- workspace assignment came across.
-- ---------------------------------------------------------------------------

-- Caelestia's flat 95% window opacity, in place of Omarchy's 0.985 active /
-- 0.96 inactive pair. Omarchy tags every window `default-opacity` and lets
-- apps.lua drop the tag, so reusing the tag keeps its opt-out list intact.
o.window({ tag = "default-opacity", fullscreen = false }, { opacity = "0.95" })

-- A fullscreen window is the content, so it gets no transparency. Omarchy's
-- rule does not exclude fullscreen, so this has to put it back to opaque.
o.window({ fullscreen = true }, { opacity = "1" })

-- Apps whose own colours are the point: text, pixels, and video frames all
-- lie when something else shows through them.
for _, class in ipairs({
    "foot",                          -- Terminal
    "org.quickshell",                -- Quickshell
    "feh|imv|swappy",                -- Image viewers
    "krita|gimp|inkscape|darktable", -- Image editors
    "resolve|kdenlive|shotcut",      -- Video editors
    "blender|godot",                 -- 3D editors
}) do
    o.window(class, { opaque = true })
end

-- XWayland popups (menus, tooltips) are windows as far as Hyprland is
-- concerned, so they pick up window shadow, dim, and blur. Caelestia also
-- clamps their corner radius; at the 5px rounding this config keeps, there is
-- nothing to clamp, so they just inherit it.
for _, match in ipairs({
    { xwayland = true, title = "win[0-9]+" },
    { xwayland = true, title = "", class = "", initial_title = "", initial_class = "" },
}) do
    o.window(match, {
        opaque = true,
        no_dim = true,
        no_shadow = true,
        no_blur = true,
    })
end

-- Caelestia-shell's own surfaces. The bar's exclusion shim and the picker
-- must not animate at all; the drawers fade rather than slide.
hl.layer_rule({ match = { namespace = "caelestia-(border-exclusion|area-picker)" }, no_anim = true })
hl.layer_rule({ match = { namespace = "caelestia-(drawers|background)" }, animation = "fade" })

-- Transient overlays that should not slide in from an edge.
hl.layer_rule({ match = { namespace = "hyprpicker" }, animation = "fade" })
hl.layer_rule({ match = { namespace = "wayfreeze" }, animation = "fade" })
hl.layer_rule({ match = { namespace = "logout_dialog" }, animation = "fade" })

-- The Claude desktop app starts at login (autostart.lua) only to serve the
-- standup's Remote Control environment, so its window opens on a hidden
-- special workspace. `silent` keeps focus where it is. Show it with
-- `hyprctl dispatch 'hl.dsp.workspace.toggle_special("claude-desktop")'`. Every window of
-- this class lands there, a sign-in prompt included.
o.window("^com\\.anthropic\\.Claude$", {
    name = "claude-desktop-hidden",
    workspace = "special:claude-desktop silent",
})
