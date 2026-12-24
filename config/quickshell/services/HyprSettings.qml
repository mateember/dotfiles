pragma Singleton

import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// Live Hyprland settings reader/writer with persistent Lua overrides.
// Only settings explicitly modified in HCS Settings are written to
// `~/.local/state/quickshell/hypr-overrides.lua` (sourced safely at the end of
// `config/hypr/hyprland.lua`), so personal edits in `conf/*.lua` stay untouched.
Singleton {
    id: root

    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/quickshell"
    readonly property string stateFile: stateDir + "/hypr-settings.json"
    readonly property string luaOverrideFile: stateDir + "/hypr-overrides.lua"

    // ---- Connected monitors from `hyprctl monitors all -j` ----
    property var monitors: []
    property bool monitorsLoading: false

    // Monitor safety revert countdown (seconds remaining; 0 = none pending)
    property int revertCountdown: 0
    property var _backupMonitors: null
    property var _pendingMonitorPlan: null
    property bool _backupHadMonitorOverride: false
    property var _backupMonitorOverride: null

    // ---- Sunshine / headless virtual monitor ----
    readonly property bool sunshineActive: monitors.some(m => m.name === "REMOTE" && !m.disabled)

    // ---- Keyboard layout state ----
    property string activeKeyboardName: ""
    property string activeKeymap: ""
    property var kbLayouts: ["hu"]
    property string kbOptions: "fkeys:basic_13-24"
    property bool capsLockOn: false
    property bool numLockOn: false
    property bool capsOsdEnabled: true

    // ---- Editable Hyprland visual & input state (loaded from live Hyprland + overrides) ----
    property int gapsIn: 3
    property int gapsOut: 7
    property int borderSize: 2
    property int rounding: 5
    property real inactiveOpacity: 0.75
    property bool blurEnabled: true
    property int blurSize: 3
    property int blurPasses: 1
    property bool animationsEnabled: true

    property real mouseSensitivity: -0.35
    property string mouseAccelProfile: "flat"    // "flat" | "adaptive"
    property bool mouseNaturalScroll: false
    property bool hasTouchpad: false
    property string touchpadName: ""
    property real touchpadSensitivity: 0.03
    property bool touchpadNaturalScroll: true
    property bool touchpadTapToClick: true

    // Overrides map: only keys present here are emitted into hypr-overrides.lua.
    property var overrides: ({})

    // ---- Parsed keybindings (from hyprctl binds -j + Lua comments) ----
    property var keybinds: []
    property bool keybindsLoading: false

    signal layoutSwitched(string layoutName)
    signal lockKeyChanged(string keyName, bool active)

    // ---- Helpers ----

    function luaStr(s): string {
        const str = String(s ?? "");
        let out = '"';
        for (let i = 0; i < str.length; i++) {
            const c = str.charCodeAt(i);
            if (c === 0x5c) out += "\\\\";
            else if (c === 0x22) out += '\\"';
            else if (c === 0x0a) out += "\\n";
            else if (c === 0x0d) out += "\\r";
            else if (c === 0x09) out += "\\t";
            else if (c < 0x20 || c === 0x7f) out += "\\" + String(c).padStart(3, "0");
            else out += str.charAt(i);
        }
        return out + '"';
    }

    function luaNum(v, fallback: real, decimals: int): string {
        const n = Number(v);
        const safe = Number.isFinite(n) ? n : fallback;
        return decimals >= 0 ? safe.toFixed(decimals) : String(safe);
    }

    function hexToHyprRgba(hex: string, alphaHex: string): string {
        let h = String(hex || "").trim().replace(/^#/, "");
        if (h.length === 8) h = h.slice(2); // strip Qt #AARRGGBB alpha
        if (h.length !== 6) h = "ffad00";
        return "rgba(" + h.toLowerCase() + (alphaHex || "ee") + ")";
    }

    function refreshMonitors() {
        if (!monProc.running) {
            root.monitorsLoading = true;
            monProc.running = true;
        }
    }

    function refreshDevices() {
        if (!devProc.running) devProc.running = true;
    }

    function refreshLiveOptions() {
        if (!optProc.running) optProc.running = true;
    }

    function refreshKeybinds() {
        if (!bindsProc.running) {
            root.keybindsLoading = true;
            bindsProc.running = true;
        }
    }

    function refreshAll() {
        refreshMonitors();
        refreshDevices();
        refreshLiveOptions();
    }

    // ---- Apply & Persist Overrides ----

    property bool _stateLoaded: false
    property bool _backingUpState: false
    property bool _pendingSave: false
    property bool _pendingImmediateSave: false
    property var _earlyOverrides: ({})
    property bool _earlyCapsOsdChanged: false
    property bool _earlyCapsOsdVal: true

    function setOverride(key: string, val) {
        const next = Object.assign({}, root.overrides);
        next[key] = val;
        root.overrides = next;
        if (!root._stateLoaded) {
            const early = Object.assign({}, root._earlyOverrides);
            early[key] = { set: true, val: val };
            root._earlyOverrides = early;
        }
        scheduleSave();
    }

    function clearOverride(key: string) {
        if (!root._stateLoaded) {
            const early = Object.assign({}, root._earlyOverrides);
            early[key] = { set: false };
            root._earlyOverrides = early;
        }
        if (!(key in root.overrides)) {
            if (!root._stateLoaded) scheduleSave();
            return;
        }
        const next = Object.assign({}, root.overrides);
        delete next[key];
        root.overrides = next;
        scheduleSave();
    }

    function _reloadAfterSave(refreshDevs: bool, refreshMons: bool) {
        saveNow();
        reloadProc.wantDevs = refreshDevs;
        reloadProc.wantMons = refreshMons;
        // Wait briefly for atomic FileView writes to land before `hyprctl reload`.
        reloadDelay.restart();
    }

    Timer {
        id: reloadDelay
        interval: 80
        onTriggered: {
            reloadProc.running = false;
            reloadProc.running = true;
        }
    }

    Process {
        id: reloadProc
        property bool wantDevs: false
        property bool wantMons: false
        command: ["timeout", "5", "hyprctl", "reload"]
        onExited: {
            root.refreshLiveOptions();
            if (wantDevs) root.refreshDevices();
            if (wantMons) root.refreshMonitors();
        }
    }

    function resetVisualOverrides() {
        const keys = [
            "gaps_in", "gaps_out", "border_size", "rounding",
            "inactive_opacity", "blur_enabled", "blur_size", "blur_passes",
            "animations_enabled", "layout", "active_border", "inactive_border"
        ];
        const next = Object.assign({}, root.overrides);
        const early = !root._stateLoaded ? Object.assign({}, root._earlyOverrides) : null;
        for (const k of keys) {
            delete next[k];
            if (early) early[k] = { set: false };
        }
        if (early) root._earlyOverrides = early;
        root.overrides = next;
        _reloadAfterSave(false, false);
    }

    function resetInputOverrides() {
        const keys = [
            "mouse_sensitivity", "mouse_accel", "mouse_natural_scroll",
            "touchpad_sensitivity", "touchpad_natural_scroll", "touchpad_tap_to_click",
            "kb_layout", "kb_options"
        ];
        const next = Object.assign({}, root.overrides);
        const early = !root._stateLoaded ? Object.assign({}, root._earlyOverrides) : null;
        for (const k of keys) {
            delete next[k];
            if (early) early[k] = { set: false };
        }
        if (early) root._earlyOverrides = early;
        root.overrides = next;
        _reloadAfterSave(true, false);
    }

    function resetMonitorOverrides() {
        clearOverride("monitors");
        _reloadAfterSave(false, true);
    }

    property var _pendingHyprSets: ({})

    function hyprSet(luaExpr: string, k: string, v: string) {
        const key = String(k || luaExpr);
        const next = Object.assign({}, root._pendingHyprSets);
        next[key] = { luaExpr: luaExpr, k: k, v: v };
        root._pendingHyprSets = next;
        hyprSetTimer.restart();
    }

    function _flushHyprSets() {
        if (hyprSetProc.running) return;
        const batch = root._pendingHyprSets;
        const keys = Object.keys(batch);
        if (keys.length === 0) return;
        root._pendingHyprSets = {};
        if (Hypr.lua) {
            const stmts = [];
            for (const key of keys) {
                const expr = batch[key].luaExpr;
                if (expr) stmts.push(expr);
            }
            if (stmts.length === 0) return;
            hyprSetProc.command = ["timeout", "3", "hyprctl", "eval", stmts.join("; ")];
            hyprSetProc.running = true;
        } else {
            const cmds = [];
            for (const key of keys) {
                if (batch[key].k) cmds.push("keyword " + batch[key].k + " " + batch[key].v);
            }
            if (cmds.length === 0) return;
            hyprSetProc.command = ["timeout", "3", "hyprctl", "--batch", cmds.join(" ; ")];
            hyprSetProc.running = true;
        }
    }

    Timer {
        id: hyprSetTimer
        interval: 50
        repeat: false
        onTriggered: root._flushHyprSets()
    }

    Process {
        id: hyprSetProc
        onExited: {
            if (Object.keys(root._pendingHyprSets).length > 0 && !hyprSetTimer.running) {
                Qt.callLater(() => root._flushHyprSets());
            }
        }
    }

    function setGapsIn(v: int) {
        root.gapsIn = Math.max(0, Math.min(32, v));
        hyprSet(`hl.config({ general = { gaps_in = ${root.gapsIn} } })`, "general:gaps_in", String(root.gapsIn));
        setOverride("gaps_in", root.gapsIn);
    }

    function setGapsOut(v: int) {
        root.gapsOut = Math.max(0, Math.min(48, v));
        hyprSet(`hl.config({ general = { gaps_out = ${root.gapsOut} } })`, "general:gaps_out", String(root.gapsOut));
        setOverride("gaps_out", root.gapsOut);
    }

    function setBorderSize(v: int) {
        root.borderSize = Math.max(0, Math.min(8, v));
        hyprSet(`hl.config({ general = { border_size = ${root.borderSize} } })`, "general:border_size", String(root.borderSize));
        setOverride("border_size", root.borderSize);
    }

    function setRounding(v: int) {
        root.rounding = Math.max(0, Math.min(24, v));
        hyprSet(`hl.config({ decoration = { rounding = ${root.rounding} } })`, "decoration:rounding", String(root.rounding));
        setOverride("rounding", root.rounding);
    }

    function setInactiveOpacity(v: real) {
        root.inactiveOpacity = Math.round(Math.max(0.35, Math.min(1.0, v)) * 100) / 100;
        const f = root.inactiveOpacity.toFixed(2);
        hyprSet(`hl.config({ decoration = { inactive_opacity = ${f} } })`, "decoration:inactive_opacity", f);
        setOverride("inactive_opacity", root.inactiveOpacity);
    }

    function setBlurEnabled(on: bool) {
        root.blurEnabled = on;
        Hypr.blurEnabled = on;
        const b = on ? "true" : "false";
        hyprSet(`hl.config({ decoration = { blur = { enabled = ${b} } } })`, "decoration:blur:enabled", b);
        setOverride("blur_enabled", on);
    }

    function setBlurSize(v: int) {
        root.blurSize = Math.max(1, Math.min(16, v));
        hyprSet(`hl.config({ decoration = { blur = { size = ${root.blurSize} } } })`, "decoration:blur:size", String(root.blurSize));
        setOverride("blur_size", root.blurSize);
    }

    function setBlurPasses(v: int) {
        root.blurPasses = Math.max(1, Math.min(5, v));
        hyprSet(`hl.config({ decoration = { blur = { passes = ${root.blurPasses} } } })`, "decoration:blur:passes", String(root.blurPasses));
        setOverride("blur_passes", root.blurPasses);
    }

    function setAnimationsEnabled(on: bool) {
        root.animationsEnabled = on;
        const b = on ? "true" : "false";
        hyprSet(`hl.config({ animations = { enabled = ${b} } })`, "animations:enabled", b);
        setOverride("animations_enabled", on);
    }

    function setDesktopLayout(name: string) {
        Hypr.setLayout(name);
        setOverride("layout", name);
    }

    function applyThemeBorders(accentHex: string, secondaryHex: string, inactiveHex: string, roundingVal: int) {
        const act1 = hexToHyprRgba(accentHex, "ee");
        const act2 = hexToHyprRgba(secondaryHex, "dd");
        const inact = hexToHyprRgba(inactiveHex, "aa");
        hyprSet(
            `hl.config({ general = { col = { active_border = { colors = { ${luaStr(act1)}, ${luaStr(act2)} }, angle = 45 }, inactive_border = ${luaStr(inact)} } } })`,
            "general:col.active_border",
            act1 + " " + act2 + " 45deg"
        );
        if (!Hypr.lua) hyprSet("", "general:col.inactive_border", inact);
        setOverride("active_border", [act1, act2]);
        setOverride("inactive_border", inact);
        if (roundingVal >= 0) {
            setRounding(roundingVal);
        }
    }

    // ---- Input controls ----

    function setMouseSensitivity(v: real) {
        root.mouseSensitivity = Math.round(Math.max(-1.0, Math.min(1.0, v)) * 100) / 100;
        const f = root.mouseSensitivity.toFixed(2);
        hyprSet(`hl.config({ input = { sensitivity = ${f} } })`, "input:sensitivity", f);
        setOverride("mouse_sensitivity", root.mouseSensitivity);
    }

    function setMouseAccelProfile(p: string) {
        root.mouseAccelProfile = (p === "adaptive") ? "adaptive" : "flat";
        hyprSet(`hl.config({ input = { accel_profile = ${luaStr(root.mouseAccelProfile)} } })`, "input:accel_profile", root.mouseAccelProfile);
        setOverride("mouse_accel", root.mouseAccelProfile);
    }

    function setMouseNaturalScroll(on: bool) {
        root.mouseNaturalScroll = on;
        const b = on ? "true" : "false";
        hyprSet(`hl.config({ input = { natural_scroll = ${b} } })`, "input:natural_scroll", b);
        setOverride("mouse_natural_scroll", on);
    }

    function setTouchpadSensitivity(v: real) {
        root.touchpadSensitivity = Math.round(Math.max(-1.0, Math.min(1.0, v)) * 100) / 100;
        const f = root.touchpadSensitivity.toFixed(2);
        if (root.touchpadName)
            hyprSet(`hl.device({ name = ${luaStr(root.touchpadName)}, sensitivity = ${f} })`, "device[" + root.touchpadName + "]:sensitivity", f);
        setOverride("touchpad_sensitivity", root.touchpadSensitivity);
    }

    function setTouchpadNaturalScroll(on: bool) {
        root.touchpadNaturalScroll = on;
        const b = on ? "true" : "false";
        hyprSet(`hl.config({ input = { touchpad = { natural_scroll = ${b} } } })`, "input:touchpad:natural_scroll", b);
        if (root.touchpadName)
            hyprSet(`hl.device({ name = ${luaStr(root.touchpadName)}, natural_scroll = ${b} })`, "device[" + root.touchpadName + "]:natural_scroll", b);
        setOverride("touchpad_natural_scroll", on);
    }

    function setTouchpadTapToClick(on: bool) {
        root.touchpadTapToClick = on;
        const b = on ? "true" : "false";
        hyprSet(`hl.config({ input = { touchpad = { ["tap-to-click"] = ${b} } } })`, "input:touchpad:tap-to-click", b);
        setOverride("touchpad_tap_to_click", on);
    }

    function setKeyboardLayouts(layoutsArr) {
        const cleaned = layoutsArr.map(s => String(s).trim().toLowerCase()).filter(Boolean);
        if (cleaned.length === 0) return;
        root.kbLayouts = cleaned;
        const csv = cleaned.join(",");
        hyprSet(`hl.config({ input = { kb_layout = ${luaStr(csv)} } })`, "input:kb_layout", csv);
        setOverride("kb_layout", csv);
        Qt.callLater(() => refreshDevices());
    }

    function toggleKeyboardLayout(code: string) {
        const c = code.trim().toLowerCase();
        const cur = root.kbLayouts.slice();
        const idx = cur.indexOf(c);
        if (idx >= 0) {
            if (cur.length <= 1) return; // keep at least one layout
            cur.splice(idx, 1);
        } else {
            cur.push(c);
        }
        setKeyboardLayouts(cur);
    }

    function setKeyboardToggleOption(grpOpt: string) {
        // Preserve fkeys:basic_13-24 while swapping grp:* option.
        const parts = root.kbOptions.split(",").map(s => s.trim()).filter(s => s && !s.startsWith("grp:"));
        if (grpOpt) parts.push(grpOpt);
        root.kbOptions = parts.join(",");
        hyprSet(`hl.config({ input = { kb_options = ${luaStr(root.kbOptions)} } })`, "input:kb_options", root.kbOptions);
        setOverride("kb_options", root.kbOptions);
    }

    function currentKbToggleOption(): string {
        const parts = root.kbOptions.split(",").map(s => s.trim());
        for (const p of parts) if (p.startsWith("grp:")) return p;
        return "";
    }

    function switchNextKeyboardLayout() {
        const target = root.activeKeyboardName || "current";
        Quickshell.execDetached(["hyprctl", "switchxkblayout", target, "next"]);
        devRefreshDelay.restart();
    }

    function setCapsOsdEnabled(on: bool) {
        root.capsOsdEnabled = on;
        if (!root._stateLoaded) {
            root._earlyCapsOsdChanged = true;
            root._earlyCapsOsdVal = on;
        }
        scheduleSave();
    }

    // ---- Monitor Arrangement & Apply with 15s Safety Revert ----

    function isTransientMonitor(m): bool {
        const n = String(m?.name || "");
        return n === "REMOTE" || n.startsWith("HEADLESS-");
    }

    function _findOverrideMonitor(list, m) {
        if (!Array.isArray(list) || !m) return null;
        return list.find(o => o && (
            (o.name && m.name && o.name === m.name) ||
            (o.description && m.description && o.description === m.description)
        )) || null;
    }

    function resolvedMonitorVrr(m): int {
        if (!m) return 0;
        const pendingEntry = _findOverrideMonitor(root._pendingMonitorPlan, m);
        if (pendingEntry && pendingEntry.vrr !== undefined && pendingEntry.vrr !== null && Number.isFinite(Number(pendingEntry.vrr)))
            return Math.max(0, Math.round(Number(pendingEntry.vrr)));
        const savedEntry = _findOverrideMonitor(root.overrides?.monitors, m);
        if (savedEntry && savedEntry.vrr !== undefined && savedEntry.vrr !== null && Number.isFinite(Number(savedEntry.vrr)))
            return Math.max(0, Math.round(Number(savedEntry.vrr)));
        if (m.vrrLive !== undefined)
            return m.vrrLive ? 1 : 0;
        if (typeof m.vrr === "number" && Number.isFinite(m.vrr))
            return Math.max(0, Math.round(m.vrr));
        return m.vrr ? 1 : 0;
    }

    function monitorSpecTableFields(m, forceOutputName: string): string {
        const out = forceOutputName || (m.name === "eDP-1" ? "eDP-1" : (m.description ? ("desc:" + m.description) : m.name));
        if (m.disabled) {
            return `output = ${luaStr(out)}, disabled = true`;
        }
        const mx = Number.isFinite(Number(m.x)) ? Math.round(Number(m.x)) : 0;
        const my = Number.isFinite(Number(m.y)) ? Math.round(Number(m.y)) : 0;
        const sc = Number(m.scale);
        const scaleStr = (Number.isFinite(sc) && sc > 0) ? sc.toFixed(2).replace(/\.00$/, "") : "1";
        const parts = [
            `output = ${luaStr(out)}`,
            `disabled = false`,
            `mode = ${luaStr(m.mode || "preferred")}`,
            `position = ${luaStr(mx + "x" + my)}`,
            `scale = ${scaleStr}`
        ];
        if (m.vrr !== undefined && m.vrr !== null && Number.isFinite(Number(m.vrr))) parts.push(`vrr = ${Math.round(Number(m.vrr))}`);
        if (m.transform !== undefined && Number.isFinite(Number(m.transform)) && Number(m.transform) > 0) parts.push(`transform = ${Math.round(Number(m.transform))}`);
        if (m.mirror && m.mirror !== "") parts.push(`mirror = ${luaStr(m.mirror)}`);
        return parts.join(", ");
    }

    function monitorSpecToLua(m): string {
        return `hl.monitor({ ${monitorSpecTableFields(m, "")} })`;
    }

    function laptopPanelOverrideLua(m): string {
        return `_G.hcs_laptop_panel = { ${monitorSpecTableFields(m, "eDP-1")} }`;
    }

    function _applyMonitorPlanLive(planList, clearLaptopPanelOverride: bool) {
        const evalStmts = [];
        if (clearLaptopPanelOverride) evalStmts.push("_G.hcs_laptop_panel = nil");
        for (const m of planList) {
            if (!clearLaptopPanelOverride && m.name === "eDP-1" && !m.disabled)
                evalStmts.push(laptopPanelOverrideLua(m));
            evalStmts.push(monitorSpecToLua(m));
        }
        Quickshell.execDetached(["timeout", "4", "hyprctl", "eval", evalStmts.join("; ")]);
        Hypr.scheduleMonitorsRefresh();
        monRefreshDelay.restart();
    }

    function _persistMonitorPlan(planList) {
        // Persist physical monitors only (never transient Sunshine/headless REMOTE outputs).
        const persistentPlan = planList.filter(m => !isTransientMonitor(m));
        if (persistentPlan.length > 0) setOverride("monitors", persistentPlan);
        else clearOverride("monitors");
    }

    function applyMonitorPlan(planList, withSafetyRevert: bool): bool {
        if (!Array.isArray(planList) || planList.length === 0) return false;
        if (!planList.some(m => m && !m.disabled)) return false;

        const clonedPlan = planList.map(m => Object.assign({}, m));

        if (withSafetyRevert) {
            // Keep the original confirmed backup if re-applying during an active countdown.
            if (root._backupMonitors === null) {
                root._backupHadMonitorOverride = Boolean(root.overrides && ("monitors" in root.overrides));
                root._backupMonitorOverride = root._backupHadMonitorOverride
                    ? JSON.parse(JSON.stringify(root.overrides.monitors))
                    : null;
                root._backupMonitors = root.monitors.map(m => ({
                    name: m.name,
                    description: m.description,
                    disabled: Boolean(m.disabled),
                    mode: `${m.width}x${m.height}@${Number(m.refreshRate).toFixed(2)}`,
                    x: m.x,
                    y: m.y,
                    scale: m.scale,
                    vrr: root.resolvedMonitorVrr(m),
                    transform: m.transform || 0,
                    mirror: (m.mirrorOf && m.mirrorOf !== "none") ? String(m.mirrorOf) : ""
                }));
            }
            root._pendingMonitorPlan = clonedPlan;
            _applyMonitorPlanLive(clonedPlan, false);
            root.revertCountdown = 15;
            revertTimer.restart();
        } else {
            _applyMonitorPlanLive(clonedPlan, false);
            _persistMonitorPlan(clonedPlan);
        }
        return true;
    }

    function confirmMonitors() {
        revertTimer.stop();
        root.revertCountdown = 0;
        const pending = root._pendingMonitorPlan;
        root._pendingMonitorPlan = null;
        root._backupMonitors = null;
        root._backupHadMonitorOverride = false;
        root._backupMonitorOverride = null;
        if (Array.isArray(pending) && pending.length > 0) {
            _persistMonitorPlan(pending);
        }
    }

    function revertMonitors() {
        revertTimer.stop();
        root.revertCountdown = 0;
        if (!root._backupMonitors) return;
        const backup = root._backupMonitors;
        const hadOverride = root._backupHadMonitorOverride;
        const prevOverride = root._backupMonitorOverride;
        root._backupMonitors = null;
        root._pendingMonitorPlan = null;
        root._backupHadMonitorOverride = false;
        root._backupMonitorOverride = null;

        _applyMonitorPlanLive(backup, !hadOverride);

        if (hadOverride) {
            if (JSON.stringify(root.overrides?.monitors) !== JSON.stringify(prevOverride))
                setOverride("monitors", prevOverride);
        } else {
            clearOverride("monitors");
        }
    }

    // ---- Sunshine Headless Virtual Display ----

    function toggleSunshineVirtualDisplay() {
        // Same script Sunshine uses as prep-cmd (~/dotfiles/scripts/sunshine.sh); `vnc` = no inhibitor.
        const script = Quickshell.env("HOME") + "/.scripts/sunshine.sh";
        Quickshell.execDetached([script, root.sunshineActive ? "stop" : "vnc"]);
        monRefreshDelay.restart();
    }

    // ---- Generate ~/.local/state/quickshell/hypr-overrides.lua ----

    function generateLuaOverrides(): string {
        const o = root.overrides || {};
        const lines = [
            "-- Auto-generated by HCS Settings (Quickshell). Do not hand-edit.",
            "-- Delete this file or click Reset in Settings to restore defaults."
        ];

        const cfg = [];
        // general
        const gen = [];
        if (o.gaps_in !== undefined) gen.push(`        gaps_in = ${luaNum(o.gaps_in, 3, 0)},`);
        if (o.gaps_out !== undefined) gen.push(`        gaps_out = ${luaNum(o.gaps_out, 6, 0)},`);
        if (o.border_size !== undefined) gen.push(`        border_size = ${luaNum(o.border_size, 2, 0)},`);
        if (o.layout !== undefined) gen.push(`        layout = ${luaStr(o.layout)},`);
        if (o.active_border !== undefined || o.inactive_border !== undefined) {
            gen.push("        col = {");
            if (Array.isArray(o.active_border) && o.active_border.length >= 2)
                gen.push(`            active_border = { colors = { ${luaStr(o.active_border[0])}, ${luaStr(o.active_border[1])} }, angle = 45 },`);
            if (o.inactive_border !== undefined)
                gen.push(`            inactive_border = ${luaStr(o.inactive_border)},`);
            gen.push("        },");
        }
        if (gen.length > 0) cfg.push("    general = {\n" + gen.join("\n") + "\n    },");

        // decoration
        const dec = [];
        if (o.rounding !== undefined) dec.push(`        rounding = ${luaNum(o.rounding, 8, 0)},`);
        if (o.inactive_opacity !== undefined) dec.push(`        inactive_opacity = ${luaNum(o.inactive_opacity, 1.0, 2)},`);
        const blur = [];
        if (o.blur_enabled !== undefined) blur.push(`            enabled = ${o.blur_enabled ? "true" : "false"},`);
        if (o.blur_size !== undefined) blur.push(`            size = ${luaNum(o.blur_size, 6, 0)},`);
        if (o.blur_passes !== undefined) blur.push(`            passes = ${luaNum(o.blur_passes, 3, 0)},`);
        if (blur.length > 0) dec.push("        blur = {\n" + blur.join("\n") + "\n        },");
        if (dec.length > 0) cfg.push("    decoration = {\n" + dec.join("\n") + "\n    },");

        // animations
        if (o.animations_enabled !== undefined) {
            cfg.push(`    animations = { enabled = ${o.animations_enabled ? "true" : "false"} },`);
        }

        // input
        const inp = [];
        if (o.kb_layout !== undefined) inp.push(`        kb_layout = ${luaStr(o.kb_layout)},`);
        if (o.kb_options !== undefined) inp.push(`        kb_options = ${luaStr(o.kb_options)},`);
        if (o.mouse_sensitivity !== undefined) inp.push(`        sensitivity = ${luaNum(o.mouse_sensitivity, 0.0, 2)},`);
        if (o.mouse_accel !== undefined) inp.push(`        accel_profile = ${luaStr(o.mouse_accel)},`);
        if (o.mouse_natural_scroll !== undefined) inp.push(`        natural_scroll = ${o.mouse_natural_scroll ? "true" : "false"},`);
        const tp = [];
        if (o.touchpad_natural_scroll !== undefined) tp.push(`            natural_scroll = ${o.touchpad_natural_scroll ? "true" : "false"},`);
        if (o.touchpad_tap_to_click !== undefined) tp.push(`            ["tap-to-click"] = ${o.touchpad_tap_to_click ? "true" : "false"},`);
        if (tp.length > 0) inp.push("        touchpad = {\n" + tp.join("\n") + "\n        },");
        if (inp.length > 0) cfg.push("    input = {\n" + inp.join("\n") + "\n    },");

        if (cfg.length > 0) {
            lines.push("hl.config({\n" + cfg.join("\n") + "\n})");
        }

        // touchpad device override
        if (root.touchpadName && (o.touchpad_sensitivity !== undefined || o.touchpad_natural_scroll !== undefined)) {
            const devLines = [`    name = ${luaStr(root.touchpadName)},`];
            if (o.touchpad_natural_scroll !== undefined)
                devLines.push(`    natural_scroll = ${o.touchpad_natural_scroll ? "true" : "false"},`);
            if (o.touchpad_sensitivity !== undefined)
                devLines.push(`    sensitivity = ${luaNum(o.touchpad_sensitivity, 0.03, 2)},`);
            lines.push("hl.device({\n" + devLines.join("\n") + "\n})");
        }

        // monitors (skip transient REMOTE / HEADLESS-* outputs)
        if (Array.isArray(o.monitors) && o.monitors.length > 0) {
            for (const m of o.monitors) {
                if (isTransientMonitor(m)) continue;
                if (m.name === "eDP-1" && !m.disabled) lines.push(laptopPanelOverrideLua(m));
                lines.push(monitorSpecToLua(m));
            }
        }

        return lines.join("\n") + "\n";
    }

    function scheduleSave() {
        root._pendingSave = true;
        if (!root._stateLoaded || root._backingUpState) return;
        saveTimer.restart();
    }

    function saveNow() {
        saveTimer.stop();
        if (!root._stateLoaded || root._backingUpState) {
            root._pendingSave = true;
            root._pendingImmediateSave = true;
            return;
        }
        root._pendingSave = false;
        root._pendingImmediateSave = false;
        jsonStore.setText(JSON.stringify({
            overrides: root.overrides,
            capsOsdEnabled: root.capsOsdEnabled
        }, null, 2));
        luaStore.setText(generateLuaOverrides());
    }

    function _finishStateLoad(d) {
        let mergedOverrides = {};
        if (d && typeof d === "object") {
            if (d.overrides && typeof d.overrides === "object") {
                mergedOverrides = Object.assign({}, d.overrides);
            }
            if (d.capsOsdEnabled !== undefined) {
                root.capsOsdEnabled = Boolean(d.capsOsdEnabled);
            }
        }
        const earlyKeys = Object.keys(root._earlyOverrides);
        for (const k of earlyKeys) {
            const entry = root._earlyOverrides[k];
            if (entry.set) mergedOverrides[k] = entry.val;
            else delete mergedOverrides[k];
        }
        root._earlyOverrides = {};
        if (root._earlyCapsOsdChanged) {
            root.capsOsdEnabled = root._earlyCapsOsdVal;
            root._earlyCapsOsdChanged = false;
        }
        root.overrides = mergedOverrides;
        if (mergedOverrides.touchpad_sensitivity !== undefined && Number.isFinite(Number(mergedOverrides.touchpad_sensitivity)))
            root.touchpadSensitivity = Number(mergedOverrides.touchpad_sensitivity);
        if (root.monitors.length > 0 && Array.isArray(mergedOverrides.monitors)) {
            root.monitors = root.monitors.map(m => Object.assign({}, m, {
                vrr: root.resolvedMonitorVrr(m)
            }));
        }
        root._stateLoaded = true;
        if (root._pendingSave) {
            if (root._pendingImmediateSave) root.saveNow();
            else saveTimer.restart();
        }
    }

    Component.onDestruction: {
        if (root._pendingSave && root._stateLoaded && !root._backingUpState) {
            root.saveNow();
        }
    }

    // ---- Timers & Persistence ----

    Timer {
        id: saveTimer
        interval: 200
        onTriggered: root.saveNow()
    }

    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.revertCountdown <= 1) {
                root.revertMonitors();
            } else {
                root.revertCountdown = root.revertCountdown - 1;
            }
        }
    }

    Timer {
        id: monRefreshDelay
        interval: 450
        onTriggered: root.refreshMonitors()
    }

    Timer {
        id: devRefreshDelay
        interval: 250
        onTriggered: root.refreshDevices()
    }

    Process {
        running: !Config.passiveMode
        command: ["mkdir", "-p", root.stateDir]
    }

    Process {
        id: stateBackupProc
        onExited: Qt.callLater(() => {
            root._backingUpState = false;
            root._finishStateLoad(null);
        })
    }

    FileView {
        id: jsonStore
        path: root.stateFile
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root._finishStateLoad(d);
            } catch (e) {
                console.warn("HyprSettings: failed to parse", root.stateFile, e);
                if (Config.passiveMode) {
                    root._finishStateLoad(null);
                    return;
                }
                root._backingUpState = true;
                const ts = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss-zzz");
                const dst = root.stateFile + ".corrupt-" + ts;
                console.warn("HyprSettings: backing up corrupt state file to", dst);
                stateBackupProc.command = ["cp", "--", root.stateFile, dst];
                stateBackupProc.running = true;
            }
        }
        onLoadFailed: root._finishStateLoad(null)
    }

    FileView {
        id: luaStore
        path: root.luaOverrideFile
        atomicWrites: true
        printErrors: false
    }

    // ---- Hyprland Socket Events (layout switches, monitor hotplug) ----
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const name = event.name;
            if (name === "activelayout") {
                const parts = String(event.data || "").split(",");
                const kbName = parts.length >= 2 ? parts[0].trim().toLowerCase() : "";
                // Ignore ephemeral Wayland virtual keyboards (e.g. wtype -> hl-virtual-keyboard-wtype),
                // whose unnamed synthetic XKB keymaps emit a bogus "error" layout name.
                if (kbName.startsWith("hl-virtual-keyboard") || kbName.includes("virtual-keyboard"))
                    return;
                const layout = parts.length >= 2 ? parts.slice(1).join(",").trim() : String(event.data || "").trim();
                const lower = layout.toLowerCase();
                if (!layout || lower === "error" || lower === "unknown")
                    return;
                if (layout !== root.activeKeymap) {
                    root.activeKeymap = layout;
                    root.layoutSwitched(layout);
                }
            } else if (name === "monitoradded" || name === "monitorremoved" || name === "configreloaded") {
                monRefreshDelay.restart();
            }
        }
    }

    // ---- Monitor Query (`hyprctl monitors all -j`) ----
    Process {
        id: monProc
        command: ["timeout", "4", "hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.monitorsLoading = false;
                try {
                    const list = JSON.parse(text.trim());
                    if (Array.isArray(list)) {
                        root.monitors = list.map(m => {
                            const mirrorRaw = String(m.mirrorOf || "").trim();
                            const mirrorOf = (mirrorRaw && mirrorRaw.toLowerCase() !== "none") ? mirrorRaw : "";
                            const monObj = {
                                id: m.id,
                                name: m.name || "",
                                description: m.description || "",
                                make: m.make || "",
                                model: m.model || "",
                                width: Number(m.width) || 1920,
                                height: Number(m.height) || 1080,
                                refreshRate: Number(m.refreshRate) || 60,
                                x: Number(m.x) || 0,
                                y: Number(m.y) || 0,
                                scale: Number(m.scale) || 1,
                                transform: Number(m.transform) || 0,
                                focused: Boolean(m.focused),
                                disabled: Boolean(m.disabled),
                                vrrLive: Boolean(m.vrr),
                                vrr: 0,
                                mirrorOf: mirrorOf,
                                availableModes: Array.isArray(m.availableModes) ? m.availableModes : []
                            };
                            monObj.vrr = root.resolvedMonitorVrr(monObj);
                            return monObj;
                        });
                    }
                } catch (e) {}
            }
        }
        onExited: root.monitorsLoading = false
    }

    // ---- Input Devices Query (`hyprctl devices -j`) ----
    Process {
        id: devProc
        command: ["timeout", "4", "hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim());
                    if (d && Array.isArray(d.keyboards)) {
                        const realKbs = d.keyboards.filter(k => {
                            const n = String(k.name || "").toLowerCase();
                            return !n.startsWith("hl-virtual-keyboard") && !n.includes("virtual-keyboard");
                        });
                        const mainKb = realKbs.find(k => k.main) || realKbs[0] || d.keyboards.find(k => k.main) || d.keyboards[0];
                        if (mainKb) {
                            root.activeKeyboardName = mainKb.name || "";
                            const km = String(mainKb.active_keymap || "").trim();
                            if (km && km.toLowerCase() !== "error" && km.toLowerCase() !== "unknown")
                                root.activeKeymap = km;
                            if (mainKb.layout)
                                root.kbLayouts = String(mainKb.layout).split(",").map(s => s.trim()).filter(Boolean);
                            if (mainKb.options !== undefined)
                                root.kbOptions = String(mainKb.options || "");
                            root._applyLockKeyState("caps", Boolean(mainKb.capsLock));
                            root._applyLockKeyState("num", Boolean(mainKb.numLock));
                        }
                    }
                    if (d && Array.isArray(d.mice)) {
                        const tp = d.mice.find(m => {
                            const n = (m.name || "").toLowerCase();
                            return n.includes("touchpad") || n.includes("trackpad");
                        });
                        root.hasTouchpad = Boolean(tp && tp.name);
                        root.touchpadName = (tp && tp.name) ? tp.name : "";
                    }
                } catch (e) {}
            }
        }
    }

    // ---- Sysfs Caps Lock / Num Lock LED Polling (works in both shell.qml and lock.qml) ----
    property bool _capsLockInitialized: false
    property bool _numLockInitialized: false
    property var _capsLedPaths: []
    property var _numLedPaths: []
    property var _capsLedValues: ({})
    property var _numLedValues: ({})

    function _applyLockKeyState(kind: string, active: bool) {
        if (kind === "caps") {
            if (!root._capsLockInitialized) {
                root.capsLockOn = active;
                root._capsLockInitialized = true;
            } else if (active !== root.capsLockOn) {
                root.capsLockOn = active;
                root.lockKeyChanged("Caps Lock", active);
            }
        } else if (kind === "num") {
            if (!root._numLockInitialized) {
                root.numLockOn = active;
                root._numLockInitialized = true;
            } else if (active !== root.numLockOn) {
                root.numLockOn = active;
                root.lockKeyChanged("Num Lock", active);
            }
        }
    }

    function _recordLedValue(kind: string, ledPath: string, active: bool) {
        const map = kind === "caps" ? root._capsLedValues : root._numLedValues;
        const paths = kind === "caps" ? root._capsLedPaths : root._numLedPaths;
        map[ledPath] = active;
        if (Object.keys(map).length < paths.length) return;
        let anyOn = false;
        for (const p of paths) {
            if (map[p]) { anyOn = true; break; }
        }
        root._applyLockKeyState(kind, anyOn);
    }

    function _handleLedLoadFailed(kind: string, ledPath: string) {
        const map = kind === "caps" ? root._capsLedValues : root._numLedValues;
        delete map[ledPath];
        if (!ledRediscoverDelay.running) ledRediscoverDelay.restart();
    }

    Timer {
        id: ledRediscoverDelay
        interval: 2000
        onTriggered: {
            if (!ledDiscoverProc.running) ledDiscoverProc.running = true;
        }
    }

    Process {
        id: ledDiscoverProc
        command: ["sh", "-c", "for p in /sys/class/leds/*::capslock/brightness /sys/class/leds/*::numlock/brightness; do [ -r \"$p\" ] && printf '%s\\n' \"$p\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const caps = [];
                const nums = [];
                for (const raw of text.split("\n")) {
                    const p = raw.trim();
                    if (!p) continue;
                    if (p.includes("::capslock/")) caps.push(p);
                    else if (p.includes("::numlock/")) nums.push(p);
                }
                root._capsLedValues = {};
                root._numLedValues = {};
                root._capsLedPaths = caps;
                root._numLedPaths = nums;
            }
        }
    }

    Instantiator {
        id: capsLedViews
        model: root._capsLedPaths
        delegate: FileView {
            required property string modelData
            path: modelData
            printErrors: false
            onLoaded: root._recordLedValue("caps", path, (parseInt(text().trim(), 10) || 0) > 0)
            onLoadFailed: root._handleLedLoadFailed("caps", path)
        }
    }

    Instantiator {
        id: numLedViews
        model: root._numLedPaths
        delegate: FileView {
            required property string modelData
            path: modelData
            printErrors: false
            onLoaded: root._recordLedValue("num", path, (parseInt(text().trim(), 10) || 0) > 0)
            onLoadFailed: root._handleLedLoadFailed("num", path)
        }
    }

    Timer {
        id: ledPollTimer
        interval: 400
        repeat: true
        running: root._capsLedPaths.length > 0 || root._numLedPaths.length > 0
        onTriggered: {
            for (let i = 0; i < capsLedViews.count; i++) {
                const v = capsLedViews.objectAt(i);
                if (v) v.reload();
            }
            for (let i = 0; i < numLedViews.count; i++) {
                const v = numLedViews.objectAt(i);
                if (v) v.reload();
            }
        }
    }

    // ---- Live Hyprland Options Query (single batched IPC call) ----
    readonly property var _optionKeys: [
        "general:gaps_in", "general:gaps_out", "general:border_size",
        "decoration:rounding", "decoration:inactive_opacity",
        "decoration:blur:enabled", "decoration:blur:size", "decoration:blur:passes",
        "animations:enabled",
        "input:sensitivity", "input:accel_profile", "input:natural_scroll",
        "input:touchpad:natural_scroll", "input:touchpad:tap-to-click",
        "input:kb_layout", "input:kb_options"
    ]

    Process {
        id: optProc
        command: ["timeout", "3", "hyprctl", "--batch", root._optionKeys.map(k => "j/getoption " + k).join(" ; ")]
        stdout: StdioCollector {
            onStreamFinished: {
                // hyprctl --batch concatenates JSON objects separated by blank lines.
                const chunks = text.trim().split(/\n\s*\n+/);
                for (let i = 0; i < chunks.length; i++) {
                    const raw = chunks[i].trim();
                    if (!raw || raw[0] !== "{") continue;
                    try {
                        const o = JSON.parse(raw);
                        const k = o.option || root._optionKeys[i] || "";
                        const customStr = o.custom ?? o.css;
                        if (k === "general:gaps_in" && customStr) root.gapsIn = parseInt(String(customStr).split(" ")[0]) || 0;
                        else if (k === "general:gaps_out" && customStr) root.gapsOut = parseInt(String(customStr).split(" ")[0]) || 0;
                        else if (k === "general:border_size" && o.int !== undefined) root.borderSize = Number(o.int);
                        else if (k === "decoration:rounding" && o.int !== undefined) root.rounding = Number(o.int);
                        else if (k === "decoration:inactive_opacity" && o.float !== undefined) root.inactiveOpacity = Number(o.float);
                        else if (k === "decoration:blur:enabled" && o.int !== undefined) root.blurEnabled = Boolean(o.int);
                        else if (k === "decoration:blur:size" && o.int !== undefined) root.blurSize = Number(o.int);
                        else if (k === "decoration:blur:passes" && o.int !== undefined) root.blurPasses = Number(o.int);
                        else if (k === "animations:enabled" && o.int !== undefined) root.animationsEnabled = Boolean(o.int);
                        else if (k === "input:sensitivity" && o.float !== undefined) root.mouseSensitivity = Number(o.float);
                        else if (k === "input:accel_profile" && o.str !== undefined) root.mouseAccelProfile = o.str || "flat";
                        else if (k === "input:natural_scroll" && o.int !== undefined) root.mouseNaturalScroll = Boolean(o.int);
                        else if (k === "input:touchpad:natural_scroll" && o.int !== undefined) root.touchpadNaturalScroll = Boolean(o.int);
                        else if (k === "input:touchpad:tap-to-click" && o.int !== undefined) root.touchpadTapToClick = Boolean(o.int);
                        else if (k === "input:kb_layout" && o.str) root.kbLayouts = String(o.str).split(",").map(s => s.trim()).filter(Boolean);
                        else if (k === "input:kb_options" && o.str !== undefined) root.kbOptions = String(o.str);
                    } catch (e) {}
                }
            }
        }
    }

    // ---- Keybinds Query (`hyprctl binds -j`) ----
    function modmaskToString(mask: int): string {
        const mods = [];
        if (mask & 64) mods.push("SUPER");
        if (mask & 4)  mods.push("CTRL");
        if (mask & 8)  mods.push("ALT");
        if (mask & 1)  mods.push("SHIFT");
        return mods.join(" + ");
    }

    function normalizeDispatcher(dispatcher: string): string {
        const raw = String(dispatcher || "").trim();
        const m = raw.match(/^HL\.Dispatcher\(([^)]+)\)$/);
        if (m) return m[1];
        if (raw.startsWith("function:")) return "lua";
        return raw;
    }

    function categorizeBind(rawDispatcher: string, rawArg: string, key: string, rawDesc: string): var {
        const rawD = String(rawDispatcher || "").trim();
        const isLuaBind = rawD.startsWith("HL.Dispatcher(") || rawD.startsWith("function:");
        const disp = normalizeDispatcher(rawD);
        const arg = isLuaBind ? "" : String(rawArg || "");
        const d = disp.toLowerCase();
        const a = arg.toLowerCase();
        const k = String(key || "").toLowerCase();
        const desc = String(rawDesc || "").trim();
        const dl = desc.toLowerCase();

        if (k.includes("print") || a.includes("capture") || dl.includes("screenshot") || dl.includes("capture"))
            return { cat: "Screenshots & Capture", desc: desc || describeCaptureBind(arg) || disp };

        if (a.includes("ipc call") || a.includes("lock-session") || a.includes("restart-shell")
            || dl.includes("launcher") || dl.includes("clipboard") || dl.includes("notification")
            || dl.includes("overview") || dl.includes("power menu") || dl.includes("quick settings")
            || dl.includes("emoji") || dl.includes("color") || dl.includes("lock screen")
            || dl.includes("restart shell") || dl.includes("exit hyprland"))
            return { cat: "Desktop Shell", desc: desc || describeIpcBind(arg) || disp };

        if (k.startsWith("xf86") || d === "send_shortcut" || a.includes("wpctl") || a.includes("playerctl")
            || a.includes("brightnessctl") || dl.includes("volume") || dl.includes("mute")
            || dl.includes("media") || dl.includes("track") || dl.includes("brightness")
            || dl.includes("copilot"))
            return { cat: "Media & Hardware", desc: desc || describeMediaBind(arg, key) || disp };

        if (d.includes("workspace") || d === "toggle_special" || a.includes("workspace")
            || /\bworkspace\b/.test(dl) || dl.includes("scratchpad"))
            return { cat: "Workspaces", desc: desc || (isLuaBind ? disp : describeWsBind(disp, arg)) };

        if ((d === "exec" && !isLuaBind)
            || ((d === "exec_cmd" || d === "exec") && (dl.startsWith("open ") || dl.startsWith("launch "))))
            return { cat: "Applications", desc: desc || (arg ? ("Launch " + arg.split(" ")[0]) : disp) };

        if (d.includes("layout") || a.includes("col") || a.includes("movewindow") || a.includes("focus")
            || d === "close" || d === "float" || d === "fullscreen" || d === "pseudo"
            || d === "focus" || d === "move" || d === "drag" || d === "resize")
            return { cat: "Windows & Layout", desc: desc || (isLuaBind ? disp : describeWindowBind(disp, arg)) };

        return { cat: "Windows & Layout", desc: desc || (isLuaBind ? disp : (disp + " " + arg).trim()) };
    }

    function describeIpcBind(arg: string): string {
        if (arg.includes("launcher toggle")) return "Toggle App Launcher";
        if (arg.includes("launcher emoji")) return "Open Emoji Picker";
        if (arg.includes("overview")) return "Toggle Workspace Overview";
        if (arg.includes("quicksettings")) return "Toggle Quick Settings";
        if (arg.includes("clipboard")) return "Toggle Clipboard History";
        if (arg.includes("notifications")) return "Toggle Notification Center";
        if (arg.includes("power")) return "Open Power Menu";
        if (arg.includes("picker color")) return "Pick Pixel Color";
        if (arg.includes("capture toggle")) return "Open Capture Studio";
        if (arg.includes("capture snip")) return "Interactive Screen Capture (" + arg.split(" ").pop() + ")";
        if (arg.includes("settings")) return "Open HCS Settings";
        if (arg.includes("lock-session")) return "Lock Screen";
        if (arg.includes("restart-shell")) return "Restart Shell & Reload Hyprland";
        return arg;
    }

    function describeCaptureBind(arg: string): string {
        if (arg.includes("snip output")) return "Freeze & Capture Screen";
        if (arg.includes("snip window")) return "Freeze & Capture Window";
        if (arg.includes("snip region")) return "Freeze & Capture Region";
        if (arg.includes("shot output")) return "Quick Screenshot Output to Clipboard";
        if (arg.includes("shot region")) return "Quick Screenshot Region to Clipboard";
        return arg;
    }

    function describeMediaBind(arg: string, key: string): string {
        if (arg.includes("5%+")) return "Volume Up (+5%)";
        if (arg.includes("5%-")) return "Volume Down (-5%)";
        if (arg.includes("DEFAULT_AUDIO_SINK") && arg.includes("toggle")) return "Toggle Audio Mute";
        if (arg.includes("DEFAULT_AUDIO_SOURCE")) return "Toggle Microphone Mute";
        if (arg.includes("play-pause")) return "Play / Pause Media";
        if (arg.includes("next")) return "Next Track";
        if (arg.includes("previous")) return "Previous Track";
        if (arg.includes("10%-")) return "Screen Brightness Down";
        if (arg.includes("+10%")) return "Screen Brightness Up";
        return arg || key;
    }

    function describeWsBind(dispatcher: string, arg: string): string {
        if (dispatcher === "togglespecialworkspace") return "Toggle Scratchpad (" + arg + ")";
        if (dispatcher === "movetoworkspace") return "Move Window to Workspace " + arg;
        if (dispatcher === "workspace") return "Switch to Workspace " + arg;
        return (dispatcher + " " + arg).trim();
    }

    function describeWindowBind(dispatcher: string, arg: string): string {
        if (dispatcher === "killactive") return "Close Active Window";
        if (dispatcher === "togglefloating") return "Toggle Window Floating";
        if (dispatcher === "fullscreen") return arg === "1" ? "Toggle Maximize" : "Toggle Fullscreen";
        if (dispatcher === "pseudo") return "Toggle Pseudotile";
        if (dispatcher === "movefocus") return "Focus Direction (" + arg + ")";
        if (dispatcher === "movewindow") return "Move Window (" + arg + ")";
        return (dispatcher + " " + arg).trim();
    }

    Process {
        id: bindsProc
        command: ["timeout", "4", "hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.keybindsLoading = false;
                try {
                    const list = JSON.parse(text.trim());
                    if (!Array.isArray(list)) return;
                    const out = [];
                    const seen = {};
                    for (const b of list) {
                        if (!b.key || b.key.startsWith("switch:")) continue;
                        const modStr = root.modmaskToString(Number(b.modmask) || 0);
                        const combo = modStr ? (modStr + " + " + b.key) : b.key;
                        const rawDisp = String(b.dispatcher || "");
                        const isLuaBind = rawDisp.startsWith("HL.Dispatcher(") || rawDisp.startsWith("function:");
                        const disp = root.normalizeDispatcher(rawDisp);
                        const cleanArg = isLuaBind ? "" : String(b.arg || "");
                        const rawDesc = b.description ? String(b.description).trim() : "";
                        const dedupeKey = combo + "|" + disp + "|" + (rawDesc || b.arg || "");
                        if (seen[dedupeKey]) continue;
                        seen[dedupeKey] = true;
                        const meta = root.categorizeBind(rawDisp, b.arg || "", b.key || "", rawDesc);
                        const desc = rawDesc !== "" ? rawDesc : meta.desc;
                        out.push({
                            combo: combo,
                            key: b.key,
                            category: meta.cat,
                            description: desc,
                            dispatcher: disp,
                            arg: cleanArg
                        });
                    }
                    root.keybinds = out;
                } catch (e) {}
            }
        }
        onExited: root.keybindsLoading = false
    }

    // Light polling for Caps/Num lock LED state via sysfs (in-process FileView, zero subprocesses)
    // and initial refresh on startup.
    Component.onCompleted: {
        refreshMonitors();
        refreshDevices();
        refreshLiveOptions();
        ledDiscoverProc.running = true;
    }
}
