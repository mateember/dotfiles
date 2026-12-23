-- Hyprland >= 0.55 Lua config (COSMIC-themed Quickshell desktop in ~/.config/quickshell).
-- `require` resolves relative to this file's directory.

HYPR = os.getenv("HOME") .. "/.config/hypr"
HCS_QS = "qs"   -- prefix for shell IPC calls in binds

local function read_hostname()
    for _, path in ipairs({ "/proc/sys/kernel/hostname", "/etc/hostname" }) do
        local f = io.open(path, "r")
        if f then
            local h = (f:read("*l") or ""):match("^%s*(.-)%s*$")
            f:close()
            if h ~= "" then return h end
        end
    end
    return ""
end

HCS_HOSTNAME = read_hostname()

-- Single source of truth for the built-in laptop panel (eDP-1).
-- Persisted monitor overrides in hypr-overrides.lua may set `_G.hcs_laptop_panel`
-- so lid-open, wake-panel.sh, sunshine.sh, and Brightness 60/120 Hz toggles all
-- preserve the user's configured resolution, scale, position, VRR, and transform.
HCS_LAPTOP_DEFAULTS = {
    output = "eDP-1",
    disabled = false,
    mode = "2880x1800@120",
    position = "0x0",
    scale = 2,
    vrr = 1,
}

function hcs_enable_laptop_panel(opts)
    local spec = {}
    for k, v in pairs(HCS_LAPTOP_DEFAULTS) do spec[k] = v end
    if type(_G.hcs_laptop_panel) == "table" then
        for k, v in pairs(_G.hcs_laptop_panel) do spec[k] = v end
    end
    spec.output = "eDP-1"
    spec.disabled = false
    if type(opts) == "table" then
        if opts.hz then
            local res = tostring(spec.mode or "2880x1800@120"):match("^([^@]+)") or "2880x1800"
            spec.mode = res .. "@" .. tostring(opts.hz)
        end
        for k, v in pairs(opts) do
            if k ~= "hz" then spec[k] = v end
        end
    end
    hl.monitor(spec)
end

hcs_enable_laptop_panel()
hl.monitor({ output = "desc:Dell Inc. DELL U2412M 0FFXD4152LWL", mode = "1920x1200@59.9500", position = "320x-1200", scale = 1, vrr = 0 })
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

require("conf.environment")
require("conf.autostart")
require("conf.looks")
require("conf.keybinds")
require("conf.rules")

hl.device({
    name = "ftcs0038:00-2808:0105-touchpad",
    natural_scroll = true,
    sensitivity = 0.03,
})

require("conf.scrolling") -- scrolling layout + touchpad gestures (comment out for dwindle)

-- Load optional user overrides persisted by HCS Settings (Quickshell), if present.
local hcs_state = (os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state"))
    .. "/quickshell/hypr-overrides.lua"
local f = io.open(hcs_state, "r")
if f then
    f:close()
    local ok, err = pcall(dofile, hcs_state)
    if not ok then
        print("hyprland.lua: failed to load " .. hcs_state .. ": " .. tostring(err))
    end
end
