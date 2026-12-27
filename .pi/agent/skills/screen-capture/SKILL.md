---
name: screen-capture
description: Use when the user asks for any screenshot, screengrab, or screen-region capture — includes window grabs, grim/slurp region shots, and the machine's Print-key pipeline. Load this skill whenever the trigger matches; the rules below are binding for that task.
---

# Screen capture

Load this skill whenever the trigger matches; the rules below are binding for that task.

## Permission protocol

**SCREENSHOTS — STANDING PERMISSION:** the user grants full machine access and screenshots with no per-instance permission asks, including mid-task. Keep the hygiene: resolve real geometry, capture the exact rect only, delete the file after use; don't browse the screen without a task reason. If occluded, ask the user for a shot.

## Keys and pipeline quirks

**Screenshot keys (ASUS firmware):** Fn+F11 emits Print. `Print` runs `~/.local/bin/tinshell-ensure-screengrab`, which calls `tinshell-route --no-start dock screengrab capture still select` in the live dock instance that hosts the screen grab applet. It refuses to cold-start (exit 2 → a notice on both channels through `~/.local/bin/tinshell-notify-failed`), so the key fails fast when no instance hosts the dock. The capture runs in-process so the dock keeps the capture menu and clipboard state: the command copies a saved still to the clipboard. Storage dir and name template come from the dock's `screengrab` config.

**Selection and output:** `crates/tinshell-applets/src/domains/screengrab.rs` resolves geometry per mode. `select` runs `slurp` directly and rejects any selection narrower or shorter than 2 px. `fullscreen` reads the focused monitor from `hyprctl -j monitors`, falling back to the first monitor. `window` reads `hyprctl -j activewindow`, falling back to the focused monitor when no window is mapped. A cancelled or too-small select returns `cancelled` and saves nothing. `dock screengrab capture <still|video> <fullscreen|window|select>` writes stills with `grim` and videos with `wf-recorder`. **NO SHIFT+Print / fullscreen bind** — `Print` is the only screenshot key. **grim quirk: NO output arg = timestamped file in $GRIM_DEFAULT_DIR→$XDG_PICTURES_DIR (NOT stdout)** — stdout requires explicit `-` (same as `grim -g - -`).
