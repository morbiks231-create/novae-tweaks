-- Пользовательские правки Hyprland (переживают обновление dotfiles)

-- Hyprland 0.57 + NVIDIA 620.85: color management/HDR ломает atomic commit на DP-1
hl.config({
    render = {
        cm_enabled  = false,
        cm_auto_hdr = 0,
    },
})

hl.config({
    input = {
        kb_layout  = "us,ru",
        kb_options = "grp:alt_shift_toggle",
    },
})

-- Раскладка мониторов как в GNOME: основной KTC (DP-1) слева, LG (HDMI-A-1) справа
hl.monitor({
    output   = "DP-1",
    mode     = "1920x1080@144",
    position = "0x0",
    scale    = 1,
})

hl.monitor({
    output   = "HDMI-A-1",
    mode     = "preferred",
    position = "1920x0",
    scale    = 1,
})

-- Основной монитор DP-1: курсор и фокус на нём при старте сессии
hl.config({
    cursor = {
        default_monitor = "DP-1",
    },
})

local focus_debounce = nil
local focus_settle = nil
local dp1_ready = false

local function focus_main_monitor()
    if not dp1_ready then return end
    local mon = hl.get_monitor("DP-1")
    if mon and not mon.focused then
        hl.dispatch(hl.dsp.focus({ monitor = "DP-1" }))
    end
end

local function focus_main_monitor_soon()
    if not dp1_ready then return end
    if focus_debounce then focus_debounce:set_enabled(false) end
    focus_debounce = hl.timer(focus_main_monitor, { timeout = 350, type = "oneshot" })
end

local function hyprland_pid()
    local f = io.open("/proc/self/stat", "r")
    if not f then return nil end
    local stat = f:read("*l") or ""
    f:close()
    return stat:match("^(%d+)")
end

-- Inside Hyprland, HYPRLAND_INSTANCE_SIGNATURE can hold the signature of the
-- process that launched it, not the active instance. Key the marker by the
-- Hyprland PID, which ~/.local/bin/qs resolves via `hyprctl instances -j`.
local function dp1_marker_path()
    local runtime = os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000"
    local pid = hyprland_pid()
    if pid then
        return runtime .. "/caelestia-dp1-ready-" .. pid
    end
    return runtime .. "/caelestia-dp1-ready"
end
-- The marker belongs to this Hyprland PID: absent on a fresh start, kept on a
-- config reload so a shell restart does not wait for a DP-1 cycle that is
-- already done.

local function mark_dp1_ready()
    local f = io.open(dp1_marker_path(), "w")
    if f then
        f:write("ready\n")
        f:close()
    end
end

-- Hyprland 0.57 + NVIDIA: initial atomic commit of the second output (DP-1)
-- fails with EINVAL and is retried forever (Hyprland issue #16728). Cycling
-- the output once after startup makes the next modeset succeed.
-- The marker is written only after re-enable; ~/.local/bin/qs waits for it,
-- so Quickshell is not running while the output disappears (issue #1596).
local function finish_dp1_reenable()
    dp1_ready = true
    mark_dp1_ready()
    focus_main_monitor()
    focus_main_monitor_soon()
    if focus_settle then focus_settle:set_enabled(false) end
    focus_settle = hl.timer(focus_main_monitor, { timeout = 2500, type = "oneshot" })
end

local function dp1_reenable()
    hl.monitor({
        output   = "DP-1",
        disabled = false,
        mode     = "1920x1080@144",
        position = "0x0",
        scale    = 1,
    })
    hl.timer(finish_dp1_reenable, { timeout = 500, type = "oneshot" })
end

local function dp1_cycle_after_start()
    hl.monitor({ output = "DP-1", disabled = true })
    hl.timer(dp1_reenable, { timeout = 700, type = "oneshot" })
end

hl.on("hyprland.start", function()
    hl.timer(dp1_cycle_after_start, { timeout = 700, type = "oneshot" })
end)
hl.on("monitor.added", focus_main_monitor_soon)
hl.on("monitor.removed", focus_main_monitor_soon)
hl.on("monitor.layout_changed", focus_main_monitor_soon)

-- Рабочий стол 1 всегда на основном мониторе
hl.workspace_rule({ workspace = "1", monitor = "DP-1", default = true })
hl.workspace_rule({ workspace = "2", monitor = "HDMI-A-1", default = true })

-- >>> caelestia input settings
hl.config({
    input = {
        accel_profile = "flat",
        force_no_accel = true,
        sensitivity = 1,
    },
})
-- <<< caelestia input settings
