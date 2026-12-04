-- Keep only your personal input overrides here. Uncommented settings below
-- replace Omarchy's defaults.
-- Linked from ~/linux-files/dotfiles/omarchy/hypr/input.lua by setup.sh.

-- Reverse (natural) touchpad scrolling.
hl.config({
  input = {
    touchpad = {
      natural_scroll = true,
    },
  },
})

-- Layouts: us first, so Omarchy's Latin shortcuts work in every layout.
-- Super+Space cycles them (bindings.lua). Options keep Omarchy's defaults.
hl.config({
  input = {
    kb_layout = "us,ua,ru,pl",
    kb_variant = ",,,",
    kb_options = "compose:caps,shift:both_capslock_cancel",
  },
})

-- Keyboard layout and options.
-- See https://wiki.hypr.land/Configuring/Basics/Variables/#input
-- hl.config({
--   input = {
--     -- Use multiple keyboard layouts and switch between them with Left Alt + Right Alt.
--     kb_layout = "us,dk,eu",
--     kb_options = "compose:caps,shift:both_capslock_cancel,grp:alts_toggle",
--
--     -- Use a specific keyboard variant if needed (e.g. intl for international keyboards).
--     kb_variant = "intl",
--
--     -- Change speed of keyboard repeat.
--     repeat_rate = 40,
--     repeat_delay = 250,
--
--     -- Start with numlock on by default.
--     numlock_by_default = true,
--
--     -- Increase sensitivity for mouse/trackpad (default: 0).
--     sensitivity = 0.35,
--
--     -- Turn off mouse acceleration (default: adaptive).
--     accel_profile = "flat",
--
--     touchpad = {
--       -- Use natural (inverse) scrolling.
--       natural_scroll = true,
--
--       -- Use two-finger clicks for right-click instead of lower-right corner.
--       clickfinger_behavior = true,
--
--       -- Control the speed of your scrolling.
--       scroll_factor = 0.4,
--
--       -- Enable the touchpad while typing.
--       disable_while_typing = false,
--
--       -- Left-click-and-drag with three fingers.
--       drag_3fg = 1,
--     },
--   },
-- })

-- App-specific touchpad scroll speeds.
-- o.window("(Alacritty|kitty|foot)", { scroll_touchpad = 1.5 })
-- o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })

-- Enable touchpad gestures for changing workspaces.
-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Gestures/
-- hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Enable touchpad gestures for moving focus (helpful on scrolling layout).
-- hl.gesture({ fingers = 3, direction = "left", action = function() hl.dispatch(hl.dsp.focus({ direction = "l" })) end })
-- hl.gesture({ fingers = 3, direction = "right", action = function() hl.dispatch(hl.dsp.focus({ direction = "r" })) end })

-- Three-finger swipes resize the active floating window by 100 px per swipe:
-- right/left change the width, down/up change the height.
local function resize_floating(x, y)
  return function()
    local w = hl.get_active_window()
    if w and w.floating then
      hl.dispatch(hl.dsp.window.resize({ x = x, y = y, relative = true }))
    end
  end
end
hl.gesture({ fingers = 3, direction = "right", action = resize_floating(100, 0) })
hl.gesture({ fingers = 3, direction = "left", action = resize_floating(-100, 0) })
hl.gesture({ fingers = 3, direction = "down", action = resize_floating(0, 100) })
hl.gesture({ fingers = 3, direction = "up", action = resize_floating(0, -100) })
