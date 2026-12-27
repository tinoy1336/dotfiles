local mod = "SUPER"

-- The compositor's own colours come from the palette table rendered beside this
-- config, so no colour is written here: a palette change reaches the compositor
-- the next time it reads its configuration.
local palette = require("palette")

local terminal = "kitty --single-instance"
-- `--class` sets the Wayland app_id, so the kitty-float rule matches only the
-- Shift-launched process.
local terminalFloat = "kitty --single-instance --instance-group=float --class=kitty-float"
local mainBrowser = "firefox"
local altBrowser = "chromium"
local musicApp = "youtube-music"

local volumeStep = "2%"
local brightnessStep = "5%"

-- GPU-wake pins: the RTX 4060 Max-Q is runtime-suspended, and session-wide env
-- keeps exec_cmd-spawned apps from waking the dGPU by probing the NVIDIA Vulkan
-- ICD at startup. The launcher's prime-run button unsets both for an NVIDIA launch.
hl.env("VK_ICD_FILENAMES", "/usr/share/vulkan/icd.d/radeon_icd.json")
hl.env("__EGL_VENDOR_LIBRARY_FILENAMES", "/usr/share/glvnd/egl_vendor.d/50_mesa.json")
-- sudo-approve resolves the promptd router from SUDO_APPROVE_ROUTE and has no
-- home-directory default, so without this the approval path refuses by name.
hl.env("SUDO_APPROVE_ROUTE", "/home/tinoy/.local/bin/tinshell-route")

-- Pinned monitor rule: the panel stays auto-configured without one, which
-- leaves the output on an 8-bit XRGB8888 buffer. Colour management is on by
-- default in 0.57, and a client that asks for a wide-gamut surface then
-- composites nothing on that 8-bit output (fullscreen video goes black), so
-- the output requests a 10-bit buffer and the `auto` preset resolves to wide.
hl.monitor({
    output   = "eDP-1",
    mode     = "2880x1800@60",
    position = "0x0",
    scale    = 2,
    bitdepth = 10,
})

hl.config({
    -- The panel is 2880x1800 at scale 2, and by default Xwayland is handed a
    -- 1440x900 screen that the compositor then stretches back up, so every X11
    -- client renders at half resolution and its pixels are doubled. Zero scaling
    -- gives X clients the real pixel count instead; the scale reaches them as the
    -- Xft.dpi resource, merged from the start hook below.
    xwayland = {
        force_zero_scaling = true,
    },
    cursor = {
        -- A touch or tablet mode hides the pointer and the next pointer motion
        -- brings it back. In tablet mode the internal touchpad is suspended, so
        -- a switch state left stuck by a spurious edge keeps it hidden until a
        -- hinge cycle or an external mouse provides motion.
        hide_on_touch = true,
        hide_on_tablet = true,
        hide_on_key_press = false,
        inactive_timeout = 0,
        -- Hardware cursors: the previous default was software cursors because the
        -- hardware cursor plane could stop drawing the pointer after a stretch of
        -- idle on this GPU. Software cursors are drawn INTO the scene, so every
        -- screencopy carries the pointer — a region selection bakes the reticle
        -- in at the corner the drag ended on. Back on the hardware plane, which
        -- the compositor leaves out of the copied buffer unless grim is asked.
        no_hardware_cursors = false
    },
    general = {
        gaps_out = 10,
        gaps_in = 4,
        border_size = 1,
        col = {
            active_border   = palette.border_active,
            inactive_border = palette.border_inactive,
        },
    },
    decoration = {
        rounding = 14,
        shadow = {
            enabled = false,
        },
        blur = {
            enabled = true,
            size = 4,
            passes = 2,
            new_optimizations = true,
            -- Popup surfaces (menus, tooltips, dropdowns) frost too, which is what
            -- gives the browser's and the shell's menus their glass ground.
            popups = true,
        }
    },
    -- A fullscreen video marked as high dynamic range switches the panel into HDR
    -- mode, where brightness stops following the brightness keys. The panel is an
    -- OLED, so that trade is worth taking for content that earns it; browsers are
    -- exempted from the switch by the window rule below instead.
    render = {
        -- Auto-switch the output into HDR when a fullscreen client presents HDR
        -- content. 0 = off, 1 = on, 2 = decide from the display's own EDID.
        cm_auto_hdr = 1,
    },
    input = {
        accel_profile = "flat",
        touchpad = {
            tap_to_click = false,
            natural_scroll = true
        }
    },
    -- Tablet/touch mode: swipe from the touchscreen edge to move through workspaces
    gestures = {
        workspace_swipe_touch = true,
    },
    -- Route Hyprland's log to $XDG_RUNTIME_DIR/hypr/.../hyprland.log, not /dev/tty1.
    debug = {
        enable_stdout_logs = false,
    },
    misc = {
        -- ANR dialog: the default 5 missed pings fires on merely-busy apps
        -- (VS Code under load); 10 keeps the Terminate/Wait choice for real hangs.
        anr_missed_pings = 10,
        -- Apply the global min_size window rule to tiled windows too, not only
        -- floating ones.
        size_limits_tiled = true,
        -- The compositor paints its own logo over the background until the first
        -- window maps; the wallpaper service already covers the desktop, so the
        -- logo only shows as an unwanted flash at session start.
        disable_hyprland_logo = true,
	bell_sound = "none"
    },
})

hl.on("hyprland.start", function()
    -- awww wallpaper daemon (awww-daemon.service) over ~/wallpapers, which
    -- wallpapers-sync pulls/pushes and wallpaper-cycle.timer rotates; started
    -- first so the wallpaper paints as early as possible after the greeter handoff.
    hl.exec_cmd("systemctl --user start awww-daemon")
    -- The same wallpaper the greeter showed, applied at once to avoid the
    -- near-black flash between DRM takeover and the wallpaper layer mapping.
    hl.exec_cmd("sh -c '$HOME/.local/bin/wallpapers-sync apply-greeter'")
    -- The shell (tinshell-shell.service) is not autostarted from here, and the
    -- per-app dev units never are either: a stray island would run beside it.
    -- Auto-rotate: auto-rotate.service rotates eDP-1 + touch input in tablet mode
    -- (iio-sensor-proxy + the SW_TABLET_MODE switch, applied via hyprctl eval);
    -- a closed lid or an in-flight suspend holds transform 0.
    hl.exec_cmd("systemctl --user start auto-rotate")
    -- hyprgrass: the `plugin =` keyword is gone in 0.56, so hyprgrass-load.sh
    -- runtime-loads the plugin after config parse and applies its settings.
    hl.exec_cmd("sh -c '$HOME/.config/hypr/hyprgrass-load.sh'")
    -- hypridle runs as hypridle.service (journalctl --user -u hypridle,
    -- Restart=on-failure); it has no config hot-reload, and graphical-session
    -- .target is inactive here, so its WantedBy= wiring needs this explicit start.
    hl.exec_cmd("systemctl --user start hypridle")
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    -- Xwayland reads its scale from the Xft.dpi resource, never from the
    -- compositor, so zero-scaled X11 clients need it merged (192 = 2x). Xwayland
    -- appears a couple of seconds after the compositor, hence the retry.
    hl.exec_cmd("sh -c 'for i in $(seq 60); do echo \"Xft.dpi: 192\" | xrdb -merge - 2>/dev/null && exit 0; sleep 0.5; done'")
end)

hl.bind(mod .. " + Return", hl.dsp.exec_cmd(terminal))
-- SUPER+SHIFT+Return: floating terminal. Its own instance group keeps repeated
-- presses in the float process, whose app_id the kitty-float rule matches.
hl.bind(mod .. " + SHIFT + Return", hl.dsp.exec_cmd(terminalFloat))
hl.bind(mod .. " + Q", hl.dsp.window.close())
hl.bind(mod .. " + F", hl.dsp.exec_cmd(mainBrowser))
hl.bind(mod .. " + G", hl.dsp.exec_cmd(altBrowser))
hl.bind(mod .. " + Y", hl.dsp.exec_cmd(musicApp))

-- SUPER+SHIFT+M: re-arm the hardware cursor plane. aquamarine 0.16.0 can accept
-- a cursor buffer and then drop it on every commit without telling the
-- compositor, so the pointer stops being drawn while it still moves and clicks.
-- Remove this bind and ~/.local/bin/hypr-cursor-fix once the installed
-- aquamarine carries hyprwm/aquamarine#499.
hl.bind(mod .. " + SHIFT + M", hl.dsp.exec_cmd("sh -c '$HOME/.local/bin/hypr-cursor-fix'"))

-- Float decoration: border, frame and corner radius for every floating window.
hl.window_rule({
    name     = "float-decorations",
    match    = { float = true },
    rounding = 14,
    decorate = true,
    border_size = 1,
})
-- A pinned window carries a three-stop gradient while it is NOT focused. Without
-- this it takes `border_inactive`, which is transparent, so a pinned window reads
-- as borderless the moment focus moves off it. `focus = false` scopes the gradient
-- to the inactive state; the focused state is set by the rule below.
hl.window_rule({
    name         = "pinned-border-inactive",
    match        = { pin = true, focus = false },
    border_color = { colors = { palette.surface_raised, palette.accent, palette.accent_tertiary }, angle = 45 },
})
-- Focused pinned windows take the tertiary accent as a flat 1px border, which
-- separates a focused pinned window from the grey active border on an ordinary
-- window without thickening the ring.
hl.window_rule({
    name         = "pinned-border-active",
    match        = { pin = true, focus = true },
    border_color = palette.accent_tertiary,
})
-- Global minimum window size: no window can shrink below 50x50.
hl.window_rule({
    name     = "global-min-size",
    match    = { class = ".*" },
    min_size = { 50, 50 },
})
-- App-owned compositor rules are rendered into a directory beside this config, so
-- a rule belonging to an app travels with that app. Mounted directly after the
-- float rule above. The mount is guarded because a wildcard require matching
-- nothing raises, which would abort the rest of this file.
local configDir = os.getenv("HOME") .. "/.config/hypr"
pcall(require, configDir .. "/rules/*.lua")

-- The Shift-launched terminal only (its own app_id); 1200x760 at map, centred.
-- Decorations are NOT pinned here: this rule matches by class ALONE, so it also
-- matches while the window is tiled, and a window rule out-ranks the smart-gaps
-- workspace rule (PRIORITY_WINDOW_RULE over PRIORITY_WORKSPACE_RULE) — pinning
-- rounding/border here leaves a lone tiled window with corners and an outline.
-- The decoration belongs to `float-decorations` above, which matches float=true
-- and therefore covers this window exactly while it IS floating.
hl.window_rule({
    name     = "kitty-float",
    match    = { class = "^(kitty-float)$" },
    float    = true,
    size     = { 1200, 760 },
    center   = true,
})
-- Browsers advertise HDR for ordinary video and drag the whole output into HDR
-- mode with them, which pins the panel's luminance and ignores the brightness
-- keys. Exempt the browser so auto HDR stays available for content that earns it.
hl.window_rule({
    name        = "chromium-no-auto-hdr",
    match       = { class = "^(chromium)$" },
    no_auto_hdr = true,
})
-- VS Code (class "code") frost is app-side (Vibrancy Continued makes the window
-- transparent + frameless); the global blur frosts through its own alpha. An
-- opacity rule would dim its glyphs, so there is none.

-- LOCKED media keys: the session lock is an ext-session-lock surface and takes
-- the seat, after which Hyprland skips every bind without the `locked` flag (the
-- key goes to the lock surface instead). The flag only relaxes that gate, so the
-- dispatcher and step are unchanged; volume and brightness can serve the lock
-- screen because logind authorizes writes from the owner of the active session.
-- The mic-mute and transport binds below stay session-only on purpose.
-- `repeating` re-runs a held adjustment key; the mute toggles are not repeating.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ " .. volumeStep .. "+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ " .. volumeStep .. "-"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))

hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"))
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"))
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"))
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"))

-- Same `locked` gate as the volume binds: brightness works without unlocking first.
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl set " .. brightnessStep .. "+"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set " .. brightnessStep .. "-"), { locked = true, repeating = true })

hl.bind(mod .. " + Left", hl.dsp.focus({ direction = "left" }))
hl.bind(mod .. " + Right", hl.dsp.focus({ direction = "right" }))
hl.bind(mod .. " + Up", hl.dsp.focus({ direction = "up" }))
hl.bind(mod .. " + Down", hl.dsp.focus({ direction = "down" }))
hl.bind(mod .. " + V", hl.dsp.window.float({ action = "toggle" }))
-- Pinned floats stay on screen while switching workspaces; same bind unpins.
hl.bind(mod .. " + C", hl.dsp.window.pin())

hl.bind(mod .. " + SHIFT + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind(mod .. " + SHIFT + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind(mod .. " + SHIFT + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind(mod .. " + SHIFT + Down", hl.dsp.window.move({ direction = "d" }))

-- Generic window move/resize for EVERY window: SUPER+LMB drag = move,
-- SUPER+SHIFT+LMB drag = resize, SUPER+CTRL+arrows = 60px keyboard resize.
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + SHIFT + mouse:272", hl.dsp.window.resize(), { mouse = true })
hl.bind(mod .. " + CTRL + Left",  hl.dsp.window.resize({ x = -60, y = 0, relative = true }))
hl.bind(mod .. " + CTRL + Right", hl.dsp.window.resize({ x = 60,  y = 0, relative = true }))
hl.bind(mod .. " + CTRL + Up",    hl.dsp.window.resize({ x = 0, y = -60, relative = true }))
hl.bind(mod .. " + CTRL + Down",  hl.dsp.window.resize({ x = 0, y = 60,  relative = true }))

-- Smart gaps: zero gaps + no decorations while a single tiled window is visible;
-- floated windows keep the global rounding (14) + border, so they still match tiled.
hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0, no_border = true, no_rounding = true, decorate = false })

-- Resize/open animation: subtle spring
hl.curve("subtleSpring", { type = "spring", mass = 1, stiffness = 400, dampening = 25 })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 4, spring = "subtleSpring", style = "slide" })
hl.animation({ leaf = "windowsIn",   enabled = true, speed = 4, spring = "subtleSpring", style = "popin 80%" })

-- Workspace transition: slidefade with a light spring bounce
hl.curve("wsSpring", { type = "spring", mass = 1, stiffness = 400, dampening = 30 })
hl.animation({ leaf = "workspaces", enabled = true, speed = 1.94, spring = "wsSpring", style = "slidefade" })

for workspace = 1, 9 do
    hl.bind(mod .. " + " .. workspace, hl.dsp.focus({ workspace = workspace }))
    hl.bind(mod .. " + SHIFT + " .. workspace, hl.dsp.window.move({ workspace = workspace }))
end

-- Tablet/tent mode: trackpad 3-finger swipe left/right through workspaces
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
