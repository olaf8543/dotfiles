-- Change the default Omarchy look'n'feel.
--
-- Ported from caelestia's hypr/hyprland/{general,decoration,animations,misc,
-- group}.lua and hypr/variables.lua. Colours come from the Material 3 scheme
-- caelestia writes, which omarchy-caelestia-scheme regenerates from the active
-- Omarchy theme on every `omarchy theme set`, so borders follow the theme
-- instead of pinning caelestia's purple.
--
-- Behaviour is deliberately untouched: no layout, keybinding, input, or gesture
-- settings were carried over from caelestia, only appearance.

hl.env("HYPRCURSOR_THEME", "rose-pine-hyprcursor")
hl.env("HYPRCURSOR_SIZE", "24")

-- The scheme file is generated. A missing one must not take the whole config
-- down, so fall back to the Omarchy defaults' neutral border pair.
local ok, scheme = pcall(require, "hypr.scheme.current")
if not ok then
    scheme = {
        primary = "33ccff",
        onSurfaceVariant = "ffffff",
        inversePrimary = "000000",
        surfaceContainer = "1a1a1a",
        onPrimary = "000000",
        outline = "595959",
        secondary = "595959",
    }
end

-- Caelestia's window decorations: a 1px border in the accent at 90% alpha, and
-- an inactive border so faint it reads as an edge rather than a frame.
local active_border = "rgba(" .. scheme.primary .. "e6)"
local inactive_border = "rgba(" .. scheme.onSurfaceVariant .. "11)"

-- https://wiki.hypr.land/Configuring/Basics/Variables/#general
hl.config({
    general = {
        gaps_in = 3,
        gaps_out = 6,
        border_size = 1,

        col = {
            active_border = active_border,
            inactive_border = inactive_border,
        },
    },

    -- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
    decoration = {
        rounding = 5,
        rounding_power = 3,

        blur = {
            enabled = true,
            size = 10,
            passes = 4,
            ignore_opacity = true, -- Allows opacity blurring
            xray = false,
            new_optimizations = true,
        },

        shadow = {
            enabled = true,
            range = 15,
            render_power = 4,
            color = "rgba(" .. scheme.inversePrimary .. "10)",
        },
    },

    group = {
        col = {
            border_active = active_border,
            border_inactive = inactive_border,
            border_locked_active = active_border,
            border_locked_inactive = inactive_border,
        },

        groupbar = {
            font_family = "JetBrains Mono NF",
            font_size = 15,
            gradients = true,
            gradient_round_only_edges = false,
            gradient_rounding = 5,
            height = 25,
            indicator_height = 0,
            gaps_in = 3,
            gaps_out = 3,
            text_color = "rgb(" .. scheme.onPrimary .. ")",
            col = {
                active = "rgba(" .. scheme.primary .. "d4)",
                inactive = "rgba(" .. scheme.outline .. "d4)",
                locked_active = "rgba(" .. scheme.primary .. "d4)",
                locked_inactive = "rgba(" .. scheme.secondary .. "d4)",
            },
        },
    },

    master = {
        new_status = "slave",
    },

    misc = {
        -- What shows in the gap around windows and behind the wallpaper.
        background_color = "rgb(" .. scheme.surfaceContainer .. ")",

        animate_manual_resizes = false,
        animate_mouse_windowdragging = false,
    },

    animations = {
        enabled = true,
    },
})

-- Caelestia's Material 3 motion curves.
hl.curve("specialWorkSwitch", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("emphasizedAccel", { type = "bezier", points = { { 0.3, 0 }, { 0.8, 0.15 } } })
hl.curve("emphasizedDecel", { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("standard", { type = "bezier", points = { { 0.2, 0 }, { 0, 1 } } })

hl.animation({ leaf = "layersIn", enabled = true, speed = 5, bezier = "emphasizedDecel", style = "slide" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 4, bezier = "emphasizedAccel", style = "slide" })
hl.animation({ leaf = "fadeLayers", enabled = true, speed = 5, bezier = "standard" })

hl.animation({ leaf = "windowsIn", enabled = true, speed = 5, bezier = "emphasizedDecel" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "emphasizedAccel" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "standard" })

hl.animation({
    leaf = "specialWorkspace",
    enabled = true,
    speed = 4,
    bezier = "specialWorkSwitch",
    style = "slidefadevert 15%",
})
hl.animation({ leaf = "fade", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "border", enabled = true, speed = 6, bezier = "standard" })

-- Caelestia sets only the `fade` and `fadeLayers` parents and lets Hyprland's
-- defaults cover their children. Omarchy pins those children, and a child wins
-- over its parent, so the parent values above have to be restated per child or
-- the Omarchy timings survive.
hl.animation({ leaf = "fadeIn", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 6, bezier = "standard" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 5, bezier = "standard" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 5, bezier = "standard" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 6, bezier = "standard" })
