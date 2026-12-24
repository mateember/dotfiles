hl.config({
    input = {
        kb_layout = "hu",
        kb_variant = "",
        kb_model = "",
        kb_options = "fkeys:basic_13-24",

        kb_rules = "",

        follow_mouse = 1,

        touchpad = {
            natural_scroll = false,
        },

        sensitivity = -0.35, -- -1.0 to 1.0
	accel_profile = "flat",
    },
})

local mainMod = "SUPER"
local browser = "ardia"
local term = "kitty"
local filemanager = "nautilus --new-window"
local capture = os.getenv("HOME") .. "/.config/quickshell/scripts/capture.sh"

hl.bind(mainMod .. " + C", hl.dsp.exec_cmd(term), { description = "Open terminal" })
hl.bind(mainMod .. " + Q", hl.dsp.window.close(), { description = "Close active window" })
-- Exit UWSM session cleanly when active, otherwise exit Hyprland directly
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("uwsm check is-active && uwsm stop || hyprctl dispatch 'hl.dsp.exit()'"), { description = "Exit Hyprland session" })
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(filemanager), { description = "Open file manager" })
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle floating window" })
-- Maximize keeps bar and gaps; real fullscreen is SUPER SHIFT F (conf/scrolling.lua)
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }), { description = "Toggle maximize window" })

-- Quickshell IPC
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd(HCS_QS .. " ipc call launcher toggle"), { release = true, description = "Toggle app launcher" })
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd(HYPR .. "/scripts/restart-shell.sh --reload-hyprland"), { description = "Restart shell & reload Hyprland" })
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("loginctl lock-session"), { description = "Lock screen" })
hl.bind("SUPER + SHIFT + C", hl.dsp.exec_cmd(HCS_QS .. " ipc call clipboard toggle"), { description = "Toggle clipboard history" })
hl.bind("SUPER + N", hl.dsp.exec_cmd(HCS_QS .. " ipc call notifications toggle"), { description = "Toggle notification center" })
hl.bind("SUPER + Tab", hl.dsp.exec_cmd(HCS_QS .. " ipc call overview toggle"), { description = "Toggle workspace overview" })
hl.bind("SUPER + W", hl.dsp.exec_cmd(HCS_QS .. " ipc call overview toggle"), { description = "Toggle workspace overview" })
hl.bind("SUPER + CTRL + L", hl.dsp.exec_cmd(HCS_QS .. " ipc call power toggle"), { description = "Toggle power menu" })
hl.bind("SUPER + comma", hl.dsp.exec_cmd(HCS_QS .. " ipc call quicksettings toggle"), { description = "Toggle quick settings" })
hl.bind("SUPER + period", hl.dsp.exec_cmd(HCS_QS .. " ipc call launcher emoji"), { description = "Open emoji picker" })
hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd(HCS_QS .. " ipc call picker color"), { description = "Pick screen color" })
hl.bind("SUPER + PRINT", hl.dsp.exec_cmd(HCS_QS .. " ipc call capture toggle"), { description = "Open capture studio" })

hl.bind(mainMod .. " + P", hl.dsp.window.pseudo(), { description = "Toggle pseudotile" })
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"), { description = "Toggle split orientation" })
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser), { description = "Open web browser" })

hl.bind("PRINT", hl.dsp.exec_cmd(HCS_QS .. " ipc call capture snip output"), { description = "Capture screen" })
hl.bind("ALT + PRINT", hl.dsp.exec_cmd(HCS_QS .. " ipc call capture snip window"), { description = "Capture window" })
hl.bind("SHIFT + PRINT", hl.dsp.exec_cmd(HCS_QS .. " ipc call capture snip region"), { description = "Capture region" })
hl.bind("CTRL + PRINT", hl.dsp.exec_cmd("bash " .. capture .. " shot output copy 0 0"), { description = "Quick screenshot screen to clipboard" })
hl.bind("CTRL + SHIFT + PRINT", hl.dsp.exec_cmd("bash " .. capture .. " shot region copy 0 0"), { description = "Quick screenshot region to clipboard" })

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true, description = "Volume up (+5%)" })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%-"), { repeating = true, description = "Volume down (-5%)" })
hl.bind("xf86audiomute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { description = "Toggle audio mute" })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { description = "Toggle microphone mute" })
hl.bind("xf86audioplay", hl.dsp.exec_cmd("playerctl play-pause"), { description = "Play / pause media" })
hl.bind("CTRL + ALT + Tab", hl.dsp.exec_cmd("playerctl play-pause"), { description = "Play / pause media" })
hl.bind("ALT + P", hl.dsp.exec_cmd("playerctl play-pause"), { description = "Play / pause media" })
hl.bind("xf86audionext", hl.dsp.exec_cmd("playerctl next"), { description = "Next media track" })
hl.bind("xf86audioprev", hl.dsp.exec_cmd("playerctl previous"), { description = "Previous media track" })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd('brightnessctl --min-value="$(( ($(brightnessctl m) + 99) / 100 ))" s 10%-'), { description = "Screen brightness down" })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl s +10%"), { description = "Screen brightness up" })

hl.bind(mainMod .. " + SHIFT + f23", hl.dsp.send_shortcut({ mods = "", key = "Control_R" }), { description = "Send Right Control (Copilot key)" })

hl.bind(mainMod .. " + left", hl.dsp.focus({ direction = "l" }), { description = "Focus left" })
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "r" }), { description = "Focus right" })
hl.bind(mainMod .. " + up", hl.dsp.focus({ direction = "u" }), { description = "Focus up" })
hl.bind(mainMod .. " + down", hl.dsp.focus({ direction = "d" }), { description = "Focus down" })

-- Global MRU Alt+Tab switcher (switches across all workspaces and monitors).
-- Quick Alt+Tab toggles between the two latest windows; holding Alt and pressing
-- Tab / Shift+Tab cycles further back in MRU order without polluting MRU with
-- intermediate stepped-over windows.
local mru_windows = {}
local alt_tab = { active = false, list = {}, index = 1, gen = 0 }

local function normalize_addr(addr)
    local a = tostring(addr or ""):lower()
    if a == "" then return "" end
    if not a:match("^0x") then a = "0x" .. a end
    return a
end

local function is_alt_tab_eligible(w)
    if not w or not w.mapped or w.hidden then return false end
    if tostring(w.class or "") == "xwaylandvideobridge" then return false end
    local ws = w.workspace
    if not ws or not ws.id then return false end
    if ws.id > 0 then return true end
    local ok, sp = pcall(hl.get_active_special_workspace)
    return ok and sp and sp.id == ws.id or false
end

local function mru_promote(addr)
    if addr == "" then return end
    for i = #mru_windows, 1, -1 do
        if mru_windows[i] == addr then
            table.remove(mru_windows, i)
        end
    end
    table.insert(mru_windows, 1, addr)
end

local function mru_remove(addr)
    if addr == "" then return end
    for i = #mru_windows, 1, -1 do
        if mru_windows[i] == addr then
            table.remove(mru_windows, i)
        end
    end
end

local function seed_mru()
    local wins = {}
    for _, w in ipairs(hl.get_windows()) do
        if is_alt_tab_eligible(w) then
            local fhid = tonumber(w.focus_history_id)
            if not fhid or fhid < 0 then fhid = math.huge end
            wins[#wins + 1] = { addr = normalize_addr(w.address), fhid = fhid }
        end
    end
    table.sort(wins, function(a, b) return a.fhid < b.fhid end)
    mru_windows = {}
    for _, item in ipairs(wins) do
        mru_windows[#mru_windows + 1] = item.addr
    end
end

local function build_mru_snapshot()
    local live = {}
    local live_list = {}
    for _, w in ipairs(hl.get_windows()) do
        if is_alt_tab_eligible(w) then
            local addr = normalize_addr(w.address)
            local fhid = tonumber(w.focus_history_id)
            if not fhid or fhid < 0 then fhid = math.huge end
            live[addr] = true
            live_list[#live_list + 1] = { addr = addr, fhid = fhid }
        end
    end
    table.sort(live_list, function(a, b) return a.fhid < b.fhid end)

    local ordered = {}
    local seen = {}
    local cur = hl.get_active_window()
    local cur_addr = (cur and is_alt_tab_eligible(cur)) and normalize_addr(cur.address) or ""
    if cur_addr ~= "" and live[cur_addr] then
        ordered[#ordered + 1] = cur_addr
        seen[cur_addr] = true
    end
    for _, addr in ipairs(mru_windows) do
        if live[addr] and not seen[addr] then
            ordered[#ordered + 1] = addr
            seen[addr] = true
        end
    end
    for _, item in ipairs(live_list) do
        if not seen[item.addr] then
            ordered[#ordered + 1] = item.addr
            seen[item.addr] = true
        end
    end
    mru_windows = ordered
    local snap = {}
    for i = 1, #ordered do snap[i] = ordered[i] end
    return snap
end

local function focus_window_anywhere(addr)
    local sel = "address:" .. addr
    local w = hl.get_window(sel)
    if not w then return false end
    if w.workspace and w.workspace.id and w.workspace.id > 0 then
        local cur_ws = hl.get_active_workspace()
        if not cur_ws or cur_ws.id ~= w.workspace.id then
            hl.dispatch(hl.dsp.focus({ workspace = w.workspace.id }))
        end
    end
    hl.dispatch(hl.dsp.focus({ window = sel }))
    return true
end

local function alt_is_down()
    return hl.is_key_down("Alt_L") or hl.is_key_down("Alt_R")
end

local function finish_alt_tab()
    local landed = alt_tab.list[alt_tab.index]
    local cur = hl.get_active_window()
    if cur and is_alt_tab_eligible(cur) then
        landed = normalize_addr(cur.address)
    end
    alt_tab.active = false
    alt_tab.list = {}
    alt_tab.index = 1
    if landed and landed ~= "" then
        mru_promote(landed)
    end
end

local function watch_alt_release(gen)
    hl.timer(function()
        if not alt_tab.active or alt_tab.gen ~= gen then return end
        if not alt_is_down() then
            finish_alt_tab()
            return
        end
        watch_alt_release(gen)
    end, { timeout = 20, type = "oneshot" })
end

local function step_alt_tab(dir)
    if not alt_tab.active then
        local snap = build_mru_snapshot()
        if #snap == 0 then return end
        local cur = hl.get_active_window()
        local cur_addr = cur and normalize_addr(cur.address) or ""
        local start_idx
        if cur_addr == snap[1] then
            if #snap < 2 then return end
            start_idx = (dir > 0) and 2 or #snap
        else
            start_idx = (dir > 0) and 1 or #snap
        end
        alt_tab.active = true
        alt_tab.list = snap
        alt_tab.index = start_idx
        alt_tab.gen = alt_tab.gen + 1
        focus_window_anywhere(snap[start_idx])
        if alt_is_down() then
            watch_alt_release(alt_tab.gen)
        else
            finish_alt_tab()
        end
        return
    end

    -- Still holding Alt: prune any closed windows and step through the snapshot.
    local i = 1
    while i <= #alt_tab.list do
        if not hl.get_window("address:" .. alt_tab.list[i]) then
            table.remove(alt_tab.list, i)
            if i < alt_tab.index then
                alt_tab.index = alt_tab.index - 1
            elseif i == alt_tab.index and alt_tab.index > #alt_tab.list then
                alt_tab.index = #alt_tab.list
            end
        else
            i = i + 1
        end
    end
    if #alt_tab.list == 0 then
        finish_alt_tab()
        return
    end
    alt_tab.index = ((alt_tab.index - 1 + dir) % #alt_tab.list) + 1
    focus_window_anywhere(alt_tab.list[alt_tab.index])
end

seed_mru()
hl.on("window.active", function(w)
    if not alt_tab.active and w and is_alt_tab_eligible(w) then
        mru_promote(normalize_addr(w.address))
    end
end)
hl.on("window.close", function(w)
    if w and w.address then mru_remove(normalize_addr(w.address)) end
end)
hl.on("window.destroy", function(w)
    if w and w.address then mru_remove(normalize_addr(w.address)) end
end)

_G.hcs_alt_tab_next = function() step_alt_tab(1) end
_G.hcs_alt_tab_prev = function() step_alt_tab(-1) end

hl.bind("ALT + Tab", _G.hcs_alt_tab_next, { description = "Switch to latest window (across workspaces & monitors)" })
hl.bind("ALT + SHIFT + Tab", _G.hcs_alt_tab_prev, { description = "Switch to previous window in MRU order" })

if HCS_HOSTNAME == "matenix" then
    -- matenix dual-monitor workspace banks:
    --   1–10  -> Left Samsung (DP-3)
    --   11–20 -> Right Dell (HDMI-A-1)
    -- SUPER + 1..0 switches within the focused monitor's bank;
    -- SUPER + ALT + 1..0 jumps directly to the other monitor's bank.
    local mon1_desc = "Samsung Electric Company LF22T370F H4LT900057"
    local mon2_desc = "Dell Inc. DELL U2412M 0FFXD4152LWL"
    local mon1_rule = "desc:" .. mon1_desc
    local mon2_rule = "desc:" .. mon2_desc

    for i = 1, 10 do
        local r1 = { workspace = tostring(i), monitor = mon1_rule }
        local r2 = { workspace = tostring(10 + i), monitor = mon2_rule }
        if i == 1 then
            r1.default = true
            r2.default = true
        end
        hl.workspace_rule(r1)
        hl.workspace_rule(r2)
    end

    local function matenix_bank_offset(other)
        local m = hl.get_active_monitor()
        local on_mon2 = m and (m.description == mon2_desc or m.name == "HDMI-A-1")
        if other then on_mon2 = not on_mon2 end
        return on_mon2 and 10 or 0
    end

    for i = 1, 10 do
        local key = i % 10 -- 10th slot on key 0
        hl.bind(mainMod .. " + " .. key, function()
            hl.dispatch(hl.dsp.focus({ workspace = matenix_bank_offset(false) + i }))
        end, { description = "Switch to workspace slot " .. i .. " on active monitor" })

        hl.bind(mainMod .. " + SHIFT + " .. key, function()
            hl.dispatch(hl.dsp.window.move({ workspace = matenix_bank_offset(false) + i, follow = true }))
        end, { description = "Move window to workspace slot " .. i .. " on active monitor" })

        hl.bind(mainMod .. " + ALT + " .. key, function()
            hl.dispatch(hl.dsp.focus({ workspace = matenix_bank_offset(true) + i }))
        end, { description = "Switch to workspace slot " .. i .. " on other monitor" })

        hl.bind(mainMod .. " + ALT + SHIFT + " .. key, function()
            hl.dispatch(hl.dsp.window.move({ workspace = matenix_bank_offset(true) + i, follow = true }))
        end, { description = "Move window to workspace slot " .. i .. " on other monitor" })
    end
else
    for i = 1, 10 do
        local key = i % 10 -- workspace 10 on key 0
        hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }), { description = "Switch to workspace " .. i })
        hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i, follow = true }), { description = "Move window to workspace " .. i })
    end
end

hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"), { description = "Toggle scratchpad workspace" })
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic", follow = true }), { description = "Move window to scratchpad" })

hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { description = "Next workspace" })
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }), { description = "Previous workspace" })

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Move window (drag)" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window (drag)" })
hl.bind("SUPER + CTRL + mouse:272", hl.dsp.window.resize(), { mouse = true, description = "Resize window (drag)" })

-- Lid switch: suspend if no external physical monitor is connected and no Sunshine stream
-- (REMOTE output) is active, otherwise disable laptop panel
hl.bind("switch:on:Lid Switch", function()
    local external, remote = 0, false
    for _, m in ipairs(hl.get_monitors()) do
        local name = tostring(m.name or "")
        if name == "REMOTE" then
            remote = true
        elseif not m.disabled and name ~= "eDP-1" and not name:match("^HEADLESS%-") then
            external = external + 1
        end
    end
    if external == 0 and not remote then
        hl.exec_cmd("systemctl suspend")
    else
        hl.monitor({ output = "eDP-1", disabled = true })
    end
end, { locked = true })

hl.bind("switch:off:Lid Switch", function()
    -- Re-enable the panel, then force DPMS on and restore the cursor. Re-adding the
    -- output alone can leave it dark if DPMS was off (hypridle screen-off / lid-close),
    -- so the explicit dpms enable is what actually wakes the screen on lid open.
    -- hl.dsp.* builds a dispatcher action rather than running it, so shell out to
    -- hyprctl dispatch (Lua form) the same way hypridle's after_sleep_cmd does.
    hcs_enable_laptop_panel()
    hl.exec_cmd("timeout 3 hyprctl dispatch 'hl.dsp.dpms({ action = \"enable\", output = \"eDP-1\" })'; ~/.config/hypr/scripts/reassert-cursor.sh")
end, { locked = true })
