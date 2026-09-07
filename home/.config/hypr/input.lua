-- Personal input overrides, ported from the legacy hypr_legacy/input.conf.
-- Uncommented settings below replace Omarchy's defaults.

-- https://wiki.hypr.land/Configuring/Basics/Variables/#input
hl.config({
  input = {
    kb_layout = "us",

    -- Caps Lock acts as another Control.
    kb_options = "ctrl:nocaps",

    repeat_rate = 40,
    repeat_delay = 600,
    numlock_by_default = true,

    -- Pointer sensitivity (-1.0 - 1.0, 0 means no modification).
    sensitivity = 0.3,

    touchpad = {
      natural_scroll = true,
      scroll_factor = 0.9,
      clickfinger_behavior = false,

      -- Left, right, middle click with 1/2/3 fingers.
      tap_to_click = true,
      tap_button_map = "lrm",
      middle_button_emulation = false,
      disable_while_typing = true,
    },
  },
})

-- Hardware-specific: only present on the other machine.
-- hl.device({ name = "logitech-m350-1", sensitivity = -0.6 })

-- Scroll nicely in the terminal.
o.window("(Alacritty|kitty|foot)", { scroll_touchpad = 1.5 })
o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })
