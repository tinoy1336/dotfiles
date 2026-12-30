#!/usr/bin/env bash
# Load the hyprgrass touchscreen-gesture plugin at hyprland startup and apply
# its settings + gesture binds.
#
# Not config lines: Hyprland 0.56 removed the `plugin =` keyword, the plugin only
# loads after config parse, and `hyprctl keyword` is locked — so the plugin is
# loaded at runtime and everything else goes through `hyprctl eval`.
#
# PLUGIN is hyprpm's own build output (sudo hyprpm add); loading it directly
# avoids a hyprpm dependency at boot.
#
# Usage: hyprgrass-load.sh    (no options — a bare run loads the plugin)
#
# An argument this script does not know is refused rather than ignored: a bare
# run dispatches to the compositor, so a mistyped flag must not start it.
case "${1:-}" in
  '') ;;
  -h | --help)
    echo 'usage: hyprgrass-load.sh    (no options; loads the plugin and applies its settings)'
    exit 0
    ;;
  *)
    echo "hyprgrass-load.sh: unknown argument '$1' — this script takes no options" >&2
    exit 2
    ;;
esac

PLUGIN=/var/cache/hyprpm/tinoy/hyprgrass/hyprgrass.so

hyprctl plugin load "$PLUGIN" >/dev/null 2>&1 || true   # already loaded on re-runs
# Registration is asynchronous and posts no completion signal: 0.2 s is the window
# the load takes here. An eval that ever runs too early is fixed by polling
# `hyprctl plugin list` first, not by lengthening this.
sleep 0.2  # let the plugin register its options/dispatchers

# sensitivity 25 cancels the one-finger long press on smaller scrub movement.
# resize_on_border_long_press is disabled so the one-finger long-press bind below
# does not lose to the default border/gap resize gesture.
hyprctl eval "hl.config({ plugin = { hyprgrass = { sensitivity = 25, long_press_delay = 400, resize_on_border_long_press = false } } })" >/dev/null 2>&1 || true

# 3-finger swipe anywhere on the touchscreen = 1:1 workspace swipe; hyprgrass's
# duplicate-guard rejects a second bind of the same gesture.
hyprctl eval "hl.plugin.hyprgrass.gesture({ pattern = { kind = 'swipe', fingers = 3, direction = 'horizontal' }, action = 'workspace' })" >/dev/null 2>&1 || true

# One-finger hold on the touchscreen = right click at the touch point. mouse = true
# makes hyprgrass warp the pointer to the gesture centre and pass press/release
# state, so the right button is held until the finger lifts.
hyprctl eval "hl.plugin.hyprgrass.bind({ pattern = { kind = 'longpress', fingers = 1 }, mouse = true, action = hl.dsp.send_shortcut({ mods = '', key = 'mouse:273' }) })" >/dev/null 2>&1 || true

# Two-finger pinch is left unbound so no hyprgrass gesture claims it and native
# touchscreen pinch events reach apps.
