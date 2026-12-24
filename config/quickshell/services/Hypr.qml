pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Hyprland helpers that work with both config modes.
// In Lua mode (hyprland.lua) Hyprland only accepts Lua dispatchers; in hyprlang mode
// (hyprland.conf) only the old "dispatcher args" strings. Hyprland.usingLua tells which.
// Use these instead of calling Hyprland.dispatch() directly.
Singleton {
    id: root

    readonly property bool lua: Hyprland.usingLua
    property string layout: "dwindle"
    property bool blurEnabled: true
    readonly property var layouts: ["dwindle", "master", "scrolling", "monocle"]

    // Live monitor refresh rates synced with Hyprland (`hyprctl monitors -j`).
    property var monitorRefreshRates: ({})
    property real activeRefreshRate: 120
    property real maxRefreshRate: 120
    readonly property int targetFps: Math.max(24, Math.round(maxRefreshRate > 0 ? maxRefreshRate : 60))

    function refreshRateFor(screenName: string): real {
        if (screenName && typeof root.monitorRefreshRates[screenName] === "number"
                && root.monitorRefreshRates[screenName] > 0) {
            return root.monitorRefreshRates[screenName];
        }
        return root.activeRefreshRate > 0 ? root.activeRefreshRate : 60;
    }

    function fpsFor(screenName: string): int {
        return Math.max(24, Math.round(refreshRateFor(screenName)));
    }
    property bool overviewOpen: false
    property bool overviewSwiping: false
    property real overviewProgress: 0.0
    property real _swipeStartProgress: 0.0
    property string overviewScreen: ""

    function _captureOverviewScreen() {
        root.overviewScreen = Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
    }

    function openOverview() {
        if (!root.overviewOpen && !root.overviewSwiping)
            root._captureOverviewScreen();
        WidgetHistory.clear();
        Popups.closeModals("overview");
        root.overviewSwiping = false;
        root.overviewOpen = true;
        root.overviewProgress = 1.0;
    }

    function closeOverview() {
        root.overviewSwiping = false;
        root.overviewOpen = false;
        root.overviewProgress = 0.0;
    }

    function toggleOverview() {
        if (root.overviewOpen) root.closeOverview();
        else root.openOverview();
    }

    // Lua string/number literal (escapes control bytes as Lua decimal escapes, never JS \uXXXX).
    function luaValue(v): string {
        if (typeof v === "number") return Number.isFinite(v) ? String(v) : "0";
        const s = String(v ?? "");
        let out = '"';
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i);
            if (c === 0x5c) out += "\\\\";
            else if (c === 0x22) out += '\\"';
            else if (c === 0x0a) out += "\\n";
            else if (c === 0x0d) out += "\\r";
            else if (c === 0x09) out += "\\t";
            else if (c < 0x20 || c === 0x7f) out += "\\" + String(c).padStart(3, "0");
            else out += s.charAt(i);
        }
        return out + '"';
    }

    function normalizeAddress(addr: string): string {
        const s = String(addr ?? "");
        return s.startsWith("0x") ? s : ("0x" + s);
    }

    // Focus a workspace by selector: 3, "e+1", "m-1", "special:magic", ...
    function focusWorkspace(selector) {
        if (root.lua) Hyprland.dispatch("hl.dsp.focus({ workspace = " + luaValue(selector) + " })");
        else Hyprland.dispatch("workspace " + selector);
    }

    // Focus a monitor by name (e.g. "eDP-1", "DP-1", "REMOTE").
    function focusMonitor(monName: string) {
        if (!monName) return;
        if (root.lua) Hyprland.dispatch("hl.dsp.focus({ monitor = " + luaValue(monName) + " })");
        else Hyprland.dispatch("focusmonitor " + monName);
    }

    // Focus a workspace on a specific monitor. When creating a brand-new workspace on an
    // unfocused monitor, focus the monitor first so Hyprland creates the workspace there.
    function focusWorkspaceOnMonitor(wsId: int, monName: string, isNew: bool) {
        if (!isNew || !monName) {
            root.focusWorkspace(wsId);
            return;
        }
        if (root.lua) {
            Quickshell.execDetached([
                "hyprctl", "eval",
                "hl.dispatch(hl.dsp.focus({ monitor = " + luaValue(monName) + " })); "
                + "hl.dispatch(hl.dsp.focus({ workspace = " + wsId + " }))"
            ]);
        } else {
            Hyprland.dispatch("focusmonitor " + monName);
            Hyprland.dispatch("workspace " + wsId);
        }
    }

    property var _pendingWindow: null
    property var _pendingSwitch: null

    function switchToWorkspace(wsId: int, monName, isNew) {
        root._pendingWindow = null;
        root._pendingSwitch = { type: "workspace", wsId: wsId, monName: String(monName ?? ""), isNew: Boolean(isNew) };
        root.closeOverview();
        switchAfterCloseTimer.restart();
    }

    function switchToMonitor(monName: string) {
        if (!monName) return;
        root._pendingWindow = null;
        root._pendingSwitch = { type: "monitor", monName: monName };
        root.closeOverview();
        switchAfterCloseTimer.restart();
    }

    Timer {
        id: switchAfterCloseTimer
        interval: 30
        onTriggered: {
            const p = root._pendingSwitch;
            root._pendingSwitch = null;
            if (!p) return;
            if (p.type === "monitor") root.focusMonitor(p.monName);
            else if (p.type === "workspace") root.focusWorkspaceOnMonitor(p.wsId, p.monName, p.isNew);
        }
    }

    function focusWindow(addr: string) {
        const w = "address:" + normalizeAddress(addr);
        if (root.lua) {
            const wLit = luaValue(w);
            Quickshell.execDetached([
                "hyprctl", "eval",
                "local w = " + wLit + "; "
                + "local ok = false; "
                + "if hl.dsp.window and hl.dsp.window.focus then "
                + "ok = pcall(function() hl.dispatch(hl.dsp.window.focus({ window = w })) end) "
                + "end; "
                + "if not ok and hl.dsp.focus then "
                + "pcall(function() hl.dispatch(hl.dsp.focus({ window = w })) end) "
                + "end"
            ]);
        } else {
            Hyprland.dispatch("focuswindow " + w);
        }
    }

    function activateWindow(t) {
        if (!t) return;
        const wsId = t.workspace?.id ?? 0;
        const addr = t.address || t.lastIpcObject?.address || "";
        const wl = t.wayland ?? null;
        const needsWsSwitch = wsId > 0 && (Hyprland.focusedWorkspace?.id ?? 0) !== wsId;
        root._pendingSwitch = null;
        root._pendingWindow = { wsId: wsId, addr: addr, wl: wl, switchWs: needsWsSwitch };
        root.closeOverview();
        if (needsWsSwitch) wsBeforeFocusTimer.restart();
        else winFocusTimer.restart();
    }

    Timer {
        id: wsBeforeFocusTimer
        interval: 30
        onTriggered: {
            const p = root._pendingWindow;
            if (!p) return;
            if (p.wsId > 0) root.focusWorkspace(p.wsId);
            winFocusTimer.restart();
        }
    }

    Timer {
        id: winFocusTimer
        interval: 35
        onTriggered: {
            const p = root._pendingWindow;
            root._pendingWindow = null;
            if (!p) return;
            if (p.wl) p.wl.activate();
            if (p.addr) root.focusWindow(p.addr);
        }
    }

    function closeWindow(addr: string) {
        const w = "address:" + normalizeAddress(addr);
        if (root.lua) Hyprland.dispatch("hl.dsp.window.close({ window = " + luaValue(w) + " })");
        else Hyprland.dispatch("closewindow " + w);
    }

    function moveWindowToWorkspace(addr: string, ws, follow: bool) {
        const w = "address:" + normalizeAddress(addr);
        if (root.lua) {
            Hyprland.dispatch("hl.dsp.window.move({ window = " + luaValue(w)
                + ", workspace = " + luaValue(ws)
                + ", follow = " + (follow ? "true" : "false") + " })");
        } else {
            Hyprland.dispatch((follow ? "movetoworkspace " : "movetoworkspacesilent ") + ws + "," + w);
        }
    }

    // Lua that focuses a window by "address:0x..." selector (hl.dsp.window.focus does not exist).
    function _luaFocus(selectorLit: string): string {
        return "hl.dispatch(hl.dsp.focus({ window = " + selectorLit + " }))";
    }

    // Runs Lua via hyprctl eval, then restores all monitors' active workspaces and the previously
    // focused window/workspace. When a window left the previous workspace, restore that workspace
    // instead of following it.
    function _runWithPreservedFocus(innerLua: string, movedAddr: string, onDone) {
        const restoreOtherMons =
            "for _, _m in ipairs(hl.get_monitors()) do "
            + "local _old = prev_mon_ws[_m.name]; "
            + "if _old and _m.active_workspace and _m.active_workspace.id ~= _old "
            + "and (not prev_ws or _old ~= prev_ws.id) then "
            + "hl.dispatch(hl.dsp.focus({ monitor = _m.name })); "
            + "hl.dispatch(hl.dsp.focus({ workspace = _old })) "
            + "end end; ";
        const restore =
            restoreOtherMons
            + "if prev and prev_ws and hl.get_window('address:' .. prev.address) "
            + (movedAddr ? ("and prev.address:lower() ~= " + luaValue(movedAddr) + " ") : "")
            + "then " + root._luaFocus("'address:' .. prev.address") + " "
            + "elseif prev_ws then hl.dispatch(hl.dsp.focus({ workspace = prev_ws.id })) end";
        const script =
            "local prev = hl.get_active_window(); "
            + "local prev_ws = hl.get_active_workspace(); "
            + "local prev_mon_ws = {}; "
            + "for _, _m in ipairs(hl.get_monitors()) do "
            + "if _m.active_workspace and _m.active_workspace.id and _m.active_workspace.id > 0 then "
            + "prev_mon_ws[_m.name] = _m.active_workspace.id end end; "
            + innerLua + "; "
            + restore;
        root._actionQueue.push({ script: script, onDone: onDone ?? null });
        root._pumpActions();
    }

    property var _actionQueue: []
    property var _currentAction: null
    // True while an Overview drag action runs. The Overview drops its exclusive keyboard grab
    // meanwhile, because Hyprland won't move window focus to another workspace under it and
    // layout messages (swapcol, consume_or_expel) only act on the focused window.
    property bool overviewActionBusy: false

    function _pumpActions() {
        if (overviewActionProc.running || actionStartTimer.running) return;
        if (root._actionQueue.length === 0) {
            root.overviewActionBusy = root._pendingPlacement !== null;
            return;
        }
        root.overviewActionBusy = true;
        actionStartTimer.restart();
    }

    Timer {
        id: actionStartTimer
        interval: 60 // let the layer surface commit keyboardFocus: None first
        onTriggered: {
            if (root._actionQueue.length === 0) { root.overviewActionBusy = false; return; }
            root._currentAction = root._actionQueue.shift();
            overviewActionProc.command = ["hyprctl", "eval", root._currentAction.script];
            overviewActionProc.running = true;
        }
    }

    // Column index of a window among tiled columns of a workspace, from `hyprctl clients -j`.
    function _columnIndexFromClients(clients, wsId: int, addr: string): int {
        const tiled = clients.filter(c => c.workspace?.id === wsId && !c.floating && c.mapped !== false);
        tiled.sort((a, b) => Math.abs(a.at[0] - b.at[0]) > 24 ? a.at[0] - b.at[0] : a.at[1] - b.at[1]);
        let colX = null;
        let col = -1;
        for (const c of tiled) {
            if (colX === null || Math.abs(c.at[0] - colX) > 24) { colX = c.at[0]; col++; }
            if (String(c.address).toLowerCase() === addr) return col;
        }
        return -1;
    }

    property var _pendingPlacement: null

    // Moves a window in Overview across monitors/workspaces and/or into a scrolling column index.
    // When moving to a newly created workspace on another monitor (dstIsNew + dstMonName), also
    // moves that workspace onto dstMonName. Phase 1 moves/expels; phase 2 re-reads real positions
    // and issues the exact number of swapcol steps.
    function placeWindowInOverview(addr: string, srcWsId: int, dstWsId: int, targetCol: int, expelDir: string, dstMonName, dstIsNew) {
        const normAddr = normalizeAddress(addr).toLowerCase();
        const monName = String(dstMonName ?? "");
        const needWsMove = Boolean(dstIsNew) && monName.length > 0;

        if (!root.lua) {
            if (srcWsId !== dstWsId) root.moveWindowToWorkspace(normAddr, dstWsId, false);
            if (needWsMove) Hyprland.dispatch("moveworkspacetomonitor " + dstWsId + " " + monName);
            overviewRefreshTimer.restart();
            return;
        }

        const wLit = luaValue("address:" + normAddr);
        const monLit = luaValue(monName);

        if (targetCol < 0 || root.layout !== "scrolling") {
            if (srcWsId === dstWsId && !needWsMove) {
                overviewRefreshTimer.restart();
                return;
            }
            if (needWsMove) {
                let inner = "";
                if (srcWsId !== dstWsId)
                    inner += "hl.dispatch(hl.dsp.window.move({ window = " + wLit + ", workspace = " + dstWsId + ", follow = false })); ";
                inner += "local _w = hl.get_window(" + wLit + "); "
                    + "if not _w or not _w.monitor or _w.monitor.name ~= " + monLit + " then "
                    + "hl.dispatch(hl.dsp.workspace.move({ workspace = " + dstWsId + ", monitor = " + monLit + " })) end";
                root._runWithPreservedFocus(inner, srcWsId !== dstWsId ? normAddr : "", null);
            } else {
                root.moveWindowToWorkspace(normAddr, dstWsId, false);
                overviewRefreshTimer.restart();
            }
            return;
        }

        let phase1 = "";
        if (srcWsId !== dstWsId)
            phase1 += "hl.dispatch(hl.dsp.window.move({ window = " + wLit + ", workspace = " + dstWsId + ", follow = false })); ";
        if (needWsMove)
            phase1 += "local _w = hl.get_window(" + wLit + "); "
                + "if not _w or not _w.monitor or _w.monitor.name ~= " + monLit + " then "
                + "hl.dispatch(hl.dsp.workspace.move({ workspace = " + dstWsId + ", monitor = " + monLit + " })) end; ";
        if (expelDir)
            phase1 += root._luaFocus(wLit) + "; hl.dispatch(hl.dsp.layout(" + luaValue("consume_or_expel " + expelDir) + ")); ";
        const placement = { addr: normAddr, wsId: dstWsId, want: targetCol, moved: srcWsId !== dstWsId };
        if (phase1) {
            root._runWithPreservedFocus(phase1 + "local _ = 0", placement.moved ? normAddr : "", () => root._queryPlacement(placement));
        } else {
            root._queryPlacement(placement);
        }
    }

    function _queryPlacement(placement) {
        root._pendingPlacement = placement;
        clientsProc.running = false;
        clientsProc.running = true;
    }

    function _finishPlacement(clients) {
        const p = root._pendingPlacement;
        root._pendingPlacement = null;
        if (!p) return;
        const cur = root._columnIndexFromClients(clients, p.wsId, p.addr);
        if (cur < 0 || cur === p.want) { overviewRefreshTimer.restart(); root._pumpActions(); return; }
        const steps = Math.abs(p.want - cur);
        const dir = p.want > cur ? "swapcol r" : "swapcol l";
        const inner =
            root._luaFocus(luaValue("address:" + p.addr)) + "; "
            + "for _ = 1, " + steps + " do hl.dispatch(hl.dsp.layout(" + luaValue(dir) + ")) end";
        root._runWithPreservedFocus(inner, p.moved ? p.addr : "", null);
    }

    // Reorders a window vertically within its stacked scrolling column.
    function moveWindowInStack(addr: string, delta: int) {
        if (delta === 0) return;
        const normAddr = normalizeAddress(addr).toLowerCase();
        const dir = delta < 0 ? "u" : "d";
        const steps = Math.abs(delta);
        if (!root.lua) {
            Hyprland.dispatch("focuswindow address:" + normAddr);
            for (let i = 0; i < steps; i++) Hyprland.dispatch("movewindow " + dir);
            overviewRefreshTimer.restart();
            return;
        }
        const inner =
            root._luaFocus(luaValue("address:" + normAddr)) + "; "
            + "for _ = 1, " + steps + " do "
            + "  hl.dispatch(hl.dsp.window.move({ direction = " + luaValue(dir) + " })) "
            + "end";
        root._runWithPreservedFocus(inner, "", null);
    }

    // Swaps two windows (used in dwindle/master layouts).
    function swapWindows(srcAddr: string, dstAddr: string) {
        const s = normalizeAddress(srcAddr).toLowerCase();
        const d = normalizeAddress(dstAddr).toLowerCase();
        if (s === d) return;
        if (!root.lua) {
            Hyprland.dispatch("focuswindow address:" + s);
            Hyprland.dispatch("swapwindow address:" + d);
            overviewRefreshTimer.restart();
            return;
        }
        const inner =
            root._luaFocus(luaValue("address:" + s)) + "; "
            + "hl.dispatch(hl.dsp.window.swap({ target = " + luaValue("address:" + d) + " }))";
        root._runWithPreservedFocus(inner, "", null);
    }

    Process {
        id: overviewActionProc
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("Hypr overview action:", text.trim())
        }
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() && text.trim() !== "ok") console.warn("Hypr overview action:", text.trim())
        }
        onExited: {
            const done = root._currentAction?.onDone ?? null;
            root._currentAction = null;
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
            overviewRefreshTimer.restart();
            if (done) done();
            root._pumpActions();
        }
    }

    Process {
        id: clientsProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let clients = [];
                try { clients = JSON.parse(text); } catch (e) {}
                root._finishPlacement(clients);
            }
        }
    }

    Timer {
        id: overviewRefreshTimer
        interval: 80
        onTriggered: {
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    function toggleSpecial(name: string) {
        if (root.lua) Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + luaValue(name) + ")");
        else Hyprland.dispatch("togglespecialworkspace " + name);
    }

    // Send a layout message, e.g. "togglesplit".
    function layoutMsg(msg: string) {
        if (root.lua) Hyprland.dispatch("hl.dsp.layout(" + luaValue(msg) + ")");
        else Hyprland.dispatch("layoutmsg " + msg);
    }

    // Send a key shortcut directly to the active (or targeted) window via Hyprland,
    // without spawning a virtual keyboard (works in Chromium/Electron, Wayland, and XWayland).
    function sendShortcut(mods: string, key: string, windowSelector) {
        const m = String(mods ?? "");
        const k = String(key ?? "");
        if (!k) return;
        const win = String(windowSelector ?? "");
        if (root.lua) {
            let args = "mods = " + luaValue(m) + ", key = " + luaValue(k);
            if (win) args += ", window = " + luaValue(win);
            Hyprland.dispatch("hl.dsp.send_shortcut({ " + args + " })");
        } else {
            Hyprland.dispatch("sendshortcut " + m + ", " + k + (win ? (", " + win) : ""));
        }
    }

    // Paste the clipboard into the currently focused window (Ctrl+Shift+V for terminals, Ctrl+V otherwise).
    function pasteIntoActiveWindow() {
        if (root.lua) {
            Quickshell.execDetached([
                "hyprctl", "eval",
                "local w = hl.get_active_window(); "
                + "local cls = tostring((w and (w.class or w.initial_class)) or \"\"):lower(); "
                + "local terms = { "
                +   "kitty=true, foot=true, footclient=true, alacritty=true, "
                +   "wezterm=true, [\"org.wezfurlong.wezterm\"]=true, "
                +   "ghostty=true, [\"com.mitchellh.ghostty\"]=true, "
                +   "konsole=true, [\"org.kde.konsole\"]=true, "
                +   "[\"gnome-terminal\"]=true, [\"org.gnome.terminal\"]=true, "
                +   "[\"org.gnome.console\"]=true, kgx=true, "
                +   "xterm=true, urxvt=true, st=true, [\"st-256color\"]=true, "
                +   "tilix=true, terminator=true, rio=true "
                + "}; "
                + "hl.dispatch(hl.dsp.send_shortcut({ mods = terms[cls] and \"CTRL SHIFT\" or \"CTRL\", key = \"v\" }))"
            ]);
        } else {
            sendShortcut("CTRL", "v");
        }
    }

    // Under UWSM (the NixOS "Hyprland (uwsm-managed)" session) stop it cleanly; otherwise exit directly.
    function exit() {
        const direct = root.lua ? "hyprctl dispatch 'hl.dsp.exit()'" : "hyprctl dispatch exit";
        Quickshell.execDetached(["sh", "-c", "uwsm check is-active && uwsm stop || " + direct]);
    }

    // general.layout is global. Changing it at runtime lasts until the config is reloaded.
    function setLayout(name: string) {
        if (root.lua) Quickshell.execDetached(["hyprctl", "eval", "hl.config({ general = { layout = " + luaValue(name) + " } })"]);
        else Quickshell.execDetached(["hyprctl", "keyword", "general:layout", name]);
        root.layout = name;
        refreshTimer.restart();
    }
    // Bar click: scrolling (niri style, the default) ↔ dwindle.
    function toggleLayout() {
        setLayout(root.layout === "scrolling" ? "dwindle" : "scrolling");
    }
    function refreshLayout() {
        getLayout.running = true;
        getBlur.running = true;
        refreshMonitors();
    }

    function refreshMonitors() {
        getMonitors.running = false;
        getMonitors.running = true;
    }

    function scheduleMonitorsRefresh() {
        monitorsRefreshTimer.restart();
    }

    // Session-only runtime blur toggle (does not write config/state, so logout/reboot resets it).
    function setBlur(on: bool) {
        const val = Boolean(on);
        if (root.lua) {
            Quickshell.execDetached([
                "hyprctl", "eval",
                "hl.config({ decoration = { blur = { enabled = " + (val ? "true" : "false") + " } } })"
            ]);
        } else {
            Quickshell.execDetached(["hyprctl", "keyword", "decoration:blur:enabled", val ? "true" : "false"]);
        }
        root.blurEnabled = val;
        refreshTimer.restart();
    }

    function toggleBlur() {
        setBlur(!root.blurEnabled);
    }

    Process {
        id: getLayout
        command: ["hyprctl", "getoption", "general:layout", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.layout = JSON.parse(text).str; } catch (e) {}
            }
        }
    }
    Process {
        id: getBlur
        command: ["hyprctl", "getoption", "decoration:blur:enabled", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text);
                    if (typeof j.bool === "boolean") root.blurEnabled = j.bool;
                    else if (typeof j.int === "number") root.blurEnabled = j.int !== 0;
                } catch (e) {}
            }
        }
    }
    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text);
                    if (!Array.isArray(arr) || arr.length === 0) return;
                    const map = {};
                    let maxRate = 0;
                    let focusedRate = 0;
                    for (const m of arr) {
                        if (!m || m.disabled) continue;
                        const r = Number(m.refreshRate);
                        if (!isFinite(r) || r <= 0) continue;
                        if (m.name) map[m.name] = r;
                        if (r > maxRate) maxRate = r;
                        if (m.focused) focusedRate = r;
                    }
                    root.monitorRefreshRates = map;
                    if (maxRate > 0) root.maxRefreshRate = maxRate;
                    if (focusedRate > 0) root.activeRefreshRate = focusedRate;
                    else if (maxRate > 0) root.activeRefreshRate = maxRate;
                } catch (e) {}
            }
        }
    }
    Timer { id: monitorsRefreshTimer; interval: 180; onTriggered: root.refreshMonitors() }
    Timer { id: refreshTimer; interval: 300; onTriggered: root.refreshLayout() }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.refreshLayout();
            else if (event.name === "monitoradded" || event.name === "monitoraddedv2"
                  || event.name === "monitorremoved" || event.name === "monitorremovedv2"
                  || event.name === "focusedmon" || event.name === "focusedmonv2") {
                root.scheduleMonitorsRefresh();
            }
            if (event.name === "custom" && event.data.startsWith("hcs_overview:")) {
                const parts = event.data.split(":");
                const phase = parts[1];
                const arg = parts[2] ?? "0";
                const swipeDist = 180.0;
                if (phase === "start") {
                    if (!root.overviewOpen) {
                        root._captureOverviewScreen();
                        WidgetHistory.clear();
                        Popups.closeModals("overview");
                    }
                    root._swipeStartProgress = root.overviewOpen ? 1.0 : 0.0;
                    root.overviewSwiping = true;
                    const dy = parseFloat(arg) || 0;
                    root.overviewProgress = Math.max(0.0, Math.min(1.0, root._swipeStartProgress + dy / swipeDist));
                } else if (phase === "update") {
                    const dy = parseFloat(arg) || 0;
                    root.overviewProgress = Math.max(0.0, Math.min(1.0, root._swipeStartProgress + dy / swipeDist));
                } else if (phase === "finish") {
                    if (arg === "cancel") {
                        root.overviewSwiping = false;
                        root.overviewProgress = root.overviewOpen ? 1.0 : 0.0;
                    } else {
                        const dy = parseFloat(arg) || 0;
                        if (dy > 35) root.openOverview();
                        else if (dy < -35) root.closeOverview();
                        else if (root.overviewProgress >= 0.5) root.openOverview();
                        else root.closeOverview();
                    }
                }
            }
        }
    }

    Component.onCompleted: refreshLayout()

    // qs ipc call workspaces focus 3
    IpcHandler {
        target: "workspaces"
        function focus(selector: string): void { root.focusWorkspace(/^\d+$/.test(selector) ? Number(selector) : selector); }
    }

    // qs ipc call overview toggle
    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggleOverview(); }
        function open(): void { root.openOverview(); }
        function close(): void { root.closeOverview(); }
    }
}
