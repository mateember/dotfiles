import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// Workspace Overview (SUPER+Tab / SUPER+W / 4-finger swipe / `qs ipc call overview toggle`).
// Top: one row of workspace thumbnails per monitor (thumbnails follow the output's aspect ratio).
// Middle: the selected workspace's windows as live previews, in their column order.
// Bottom: a filter field. Drag a window onto a thumbnail to move it there, or within the stage
// to reorder columns, stack or swap windows. Click a thumbnail to show it, click it again to go there.
Scope {
    id: root

    property real animProgress: Hypr.overviewProgress
    Behavior on animProgress {
        enabled: !Hypr.overviewSwiping
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

    LazyLoader {
        active: Hypr.overviewOpen || Hypr.overviewSwiping || root.animProgress > 0.005

        PanelWindow {
            id: win

            screen: {
                if (Hypr.overviewScreen !== "") {
                    for (const s of Quickshell.screens)
                        if (s.name === Hypr.overviewScreen) return s;
                }
                return Quickshell.screens[0] ?? null;
            }

            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"

            WlrLayershell.namespace: "hcs-overview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (Hypr.overviewOpen || Hypr.overviewSwiping) && !Hypr.overviewActionBusy ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.exclusiveZone: -1
            mask: (Hypr.overviewOpen || Hypr.overviewSwiping) ? fullMask : emptyMask

            Region { id: emptyMask }
            Region { id: fullMask; item: slideContainer }

            readonly property HyprlandMonitor monitor: Hyprland.monitorFor(win.screen)

            property int selectedMonId: Hyprland.focusedMonitor?.id ?? monitor?.id ?? -1
            property int selectedWsId: Hyprland.focusedWorkspace?.id ?? monitor?.activeWorkspace?.id ?? 1
            property bool selectedIsNew: false
            property int selectedWinIdx: 0
            property string query: ""

            function logicalSizeFor(m): var {
                if (!m) return { w: 1440, h: 900 };
                const scale = (m.scale && m.scale > 0) ? m.scale : 1;
                const transform = Number(m.lastIpcObject?.transform ?? 0);
                const rotated = (transform % 2) === 1;
                const rawW = m.width > 0 ? m.width : 1440;
                const rawH = m.height > 0 ? m.height : 900;
                return {
                    w: (rotated ? rawH : rawW) / scale,
                    h: (rotated ? rawW : rawH) / scale
                };
            }

            function monitorIconFor(name: string): string {
                if (!name) return "monitor";
                if (name.startsWith("eDP")) return "laptop";
                if (name === "REMOTE" || name.startsWith("HEADLESS")) return "cast";
                return "monitor";
            }

            // All enabled monitors sorted spatially (left-to-right, or top-to-bottom if stacked vertically).
            readonly property var activeMonitors: {
                const list = [];
                for (const m of Hyprland.monitors.values) {
                    if (!m) continue;
                    if (m.lastIpcObject && m.lastIpcObject.disabled) continue;
                    list.push(m);
                }
                if (list.length === 0 && monitor) list.push(monitor);
                if (list.length > 1) {
                    let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
                    for (const m of list) {
                        const mx = Number(m.x ?? m.lastIpcObject?.x ?? 0);
                        const my = Number(m.y ?? m.lastIpcObject?.y ?? 0);
                        if (mx < minX) minX = mx;
                        if (mx > maxX) maxX = mx;
                        if (my < minY) minY = my;
                        if (my > maxY) maxY = my;
                    }
                    const verticalStack = (maxY - minY) > (maxX - minX);
                    list.sort((a, b) => {
                        const ax = Number(a.x ?? a.lastIpcObject?.x ?? 0);
                        const ay = Number(a.y ?? a.lastIpcObject?.y ?? 0);
                        const bx = Number(b.x ?? b.lastIpcObject?.x ?? 0);
                        const by = Number(b.y ?? b.lastIpcObject?.y ?? 0);
                        if (verticalStack) {
                            if (ay !== by) return ay - by;
                            if (ax !== bx) return ax - bx;
                        } else {
                            if (ax !== bx) return ax - bx;
                            if (ay !== by) return ay - by;
                        }
                        return a.id - b.id;
                    });
                }
                return list;
            }

            readonly property bool hasMultiMonitor: activeMonitors.length > 1

            readonly property int nextNewWsId: {
                let max = 0;
                for (const w of Hyprland.workspaces.values)
                    if (w.id > max) max = w.id;
                for (const m of activeMonitors) {
                    const aid = m?.activeWorkspace?.id ?? 0;
                    if (aid > max) max = aid;
                }
                return max + 1;
            }

            // All mapped non-special toplevels across all monitors.
            readonly property var allToplevels: {
                const out = [];
                for (const t of Hyprland.toplevels.values) {
                    const wsId = t.workspace?.id ?? 0;
                    if (wsId <= 0) continue;
                    out.push(t);
                }
                return out;
            }

            function appNameFor(t): string {
                return t?.wayland?.appId || t?.lastIpcObject?.class || t?.lastIpcObject?.initialClass || "Window";
            }

            function iconFor(t): string {
                const appId = t?.wayland?.appId || t?.lastIpcObject?.class || "";
                if (!appId) return "";
                const entry = DesktopEntries.byId(appId) ?? DesktopEntries.heuristicLookup(appId);
                const iconName = entry?.icon || appId;
                return Quickshell.iconPath(iconName, true) || Quickshell.iconPath(appId.toLowerCase(), true) || "";
            }

            function matchesQuery(t, q: string): bool {
                if (!q) return true;
                const title = (t?.title ?? "").toLowerCase();
                const app = appNameFor(t).toLowerCase();
                return title.includes(q) || app.includes(q);
            }

            // Group workspace toplevels into scrolling-strip columns (preserving column order & stacked windows).
            function buildWorkspaceColumns(wsId: int, q: string, monLogicalW: real): var {
                const refW = monLogicalW > 0 ? monLogicalW : 1440;
                const items = [];
                let fallbackIdx = 0;
                for (const t of allToplevels) {
                    if ((t.workspace?.id ?? 0) !== wsId) continue;
                    const ipc = t.lastIpcObject;
                    const x = (ipc && ipc.at && ipc.at.length >= 2) ? Number(ipc.at[0]) : (fallbackIdx * 1000);
                    const y = (ipc && ipc.at && ipc.at.length >= 2) ? Number(ipc.at[1]) : 0;
                    const w = (ipc && ipc.size && ipc.size.length >= 2) ? Number(ipc.size[0]) : refW * 0.5;
                    const floating = Boolean(ipc && ipc.floating);
                    items.push({ toplevel: t, x: x, y: y, w: w, floating: floating, seq: fallbackIdx++ });
                }

                items.sort((a, b) => {
                    if (a.floating !== b.floating) return a.floating ? 1 : -1;
                    if (Math.abs(a.x - b.x) > 24) return a.x - b.x;
                    if (a.y !== b.y) return a.y - b.y;
                    return a.seq - b.seq;
                });

                const allColumns = [];
                let tiledColIdx = 0;
                for (const item of items) {
                    const ratio = Math.max(0.32, Math.min(1.0, item.w / refW));
                    if (!item.floating && allColumns.length > 0 && !allColumns[allColumns.length - 1].floating && Math.abs(item.x - allColumns[allColumns.length - 1].x) <= 24) {
                        const col = allColumns[allColumns.length - 1];
                        col.windows.push({ toplevel: item.toplevel, flatIndex: 0, realStackIdx: col.windows.length, floating: false });
                        col.colWidthRatio = Math.max(col.colWidthRatio, ratio);
                    } else {
                        allColumns.push({
                            x: item.x,
                            floating: item.floating,
                            realColIdx: item.floating ? -1 : tiledColIdx++,
                            colWidthRatio: ratio,
                            totalWindows: 1,
                            windows: [{ toplevel: item.toplevel, flatIndex: 0, realStackIdx: 0, floating: item.floating }]
                        });
                    }
                }

                const columns = [];
                for (const col of allColumns) {
                    col.totalWindows = col.windows.length;
                    const filteredWins = col.windows.filter(wItem => matchesQuery(wItem.toplevel, q));
                    if (filteredWins.length === 0) continue;
                    columns.push({
                        x: col.x,
                        floating: col.floating,
                        realColIdx: col.realColIdx,
                        colWidthRatio: col.colWidthRatio,
                        totalWindows: col.totalWindows,
                        windows: filteredWins
                    });
                }

                const flatWindows = [];
                for (const col of columns) {
                    for (const wItem of col.windows) {
                        wItem.flatIndex = flatWindows.length;
                        flatWindows.push(wItem.toplevel);
                    }
                }
                return { columns: columns, flatWindows: flatWindows };
            }

            // Per-monitor column models; each holds its sorted workspaces (+ trailing "New workspace" when not searching).
            readonly property var monitorModels: {
                const q = query.trim().toLowerCase();
                const fallbackMonId = monitor ? monitor.id : (activeMonitors.length > 0 ? activeMonitors[0].id : -1);
                const out = [];

                for (const m of activeMonitors) {
                    const sz = logicalSizeFor(m);
                    const wsSet = {};
                    const activeId = m.activeWorkspace?.id ?? 0;
                    if (activeId > 0) wsSet[activeId] = true;
                    for (const w of Hyprland.workspaces.values) {
                        if (w.id <= 0) continue;
                        if (w.monitor) {
                            if (w.monitor.id === m.id) wsSet[w.id] = true;
                        } else if (m.id === fallbackMonId) {
                            wsSet[w.id] = true;
                        }
                    }
                    let wsIds = Object.keys(wsSet).map(k => Number(k)).sort((a, b) => a - b);
                    if (wsIds.length === 0 && activeMonitors.length <= 1) wsIds = [1];

                    const workspaces = [];
                    let totalWins = 0;
                    for (const id of wsIds) {
                        const built = buildWorkspaceColumns(id, q, sz.w);
                        if (q.length > 0 && built.flatWindows.length === 0) continue;
                        totalWins += built.flatWindows.length;
                        workspaces.push({
                            wsId: id,
                            isNew: false,
                            monId: m.id,
                            monName: m.name,
                            columns: built.columns,
                            flatWindows: built.flatWindows
                        });
                    }
                    if (q.length === 0) {
                        workspaces.push({
                            wsId: nextNewWsId,
                            isNew: true,
                            monId: m.id,
                            monName: m.name,
                            columns: [],
                            flatWindows: []
                        });
                    }

                    if (q.length > 0 && workspaces.length === 0) continue;

                    const ipcModel = (m.lastIpcObject && m.lastIpcObject.model) ? String(m.lastIpcObject.model).trim() : "";
                    const subtitle = ipcModel || (m.width > 0 && m.height > 0 ? (m.width + "×" + m.height) : "");

                    out.push({
                        monId: m.id,
                        name: m.name,
                        label: m.name.startsWith("eDP") ? "Built-in display" : (ipcModel || m.name),
                        mx: Number(m.x ?? m.lastIpcObject?.x ?? 0),
                        my: Number(m.y ?? m.lastIpcObject?.y ?? 0),
                        icon: monitorIconFor(m.name),
                        subtitle: subtitle,
                        focused: Boolean(m.focused) || (monitor !== null && m.id === monitor.id),
                        activeWsId: activeId,
                        logicalW: sz.w,
                        logicalH: sz.h,
                        wsCount: wsIds.length,
                        totalWins: totalWins,
                        workspaces: workspaces
                    });
                }
                return out;
            }

            readonly property int selectedMonIdx: {
                for (let i = 0; i < monitorModels.length; i++) {
                    if (monitorModels[i].monId === selectedMonId) return i;
                }
                return 0;
            }

            readonly property int selectedWsRowIdx: {
                const mon = monitorModels[selectedMonIdx];
                if (!mon) return 0;
                for (let i = 0; i < mon.workspaces.length; i++) {
                    const w = mon.workspaces[i];
                    if (w.wsId === selectedWsId && w.isNew === selectedIsNew) return i;
                }
                return 0;
            }

            onMonitorModelsChanged: {
                if (monitorModels.length === 0) {
                    selectedWinIdx = 0;
                    return;
                }
                let mon = null;
                for (const m of monitorModels) {
                    if (m.monId === selectedMonId) { mon = m; break; }
                }
                if (!mon) {
                    mon = monitorModels[0];
                    selectedMonId = mon.monId;
                }
                let found = null;
                for (const w of mon.workspaces) {
                    if (w.wsId === selectedWsId && w.isNew === selectedIsNew) { found = w; break; }
                }
                if (!found && mon.workspaces.length > 0) {
                    found = mon.workspaces[0];
                    selectedWsId = found.wsId;
                    selectedIsNew = found.isNew;
                    selectedWinIdx = 0;
                } else if (found && selectedWinIdx >= found.flatWindows.length) {
                    selectedWinIdx = Math.max(0, found.flatWindows.length - 1);
                }
            }

            function close() {
                Hypr.closeOverview();
            }

            function activateToplevel(t) {
                Hypr.activateWindow(t);
            }

            function switchToWorkspace(wsId: int, monName: string, isNew: bool) {
                Hypr.switchToWorkspace(wsId, monName, isNew);
            }

            function switchToMonitor(monName: string) {
                Hypr.switchToMonitor(monName);
            }

            // Keep the selected thumbnail scrolled into view in its monitor row.
            function ensureSelectedVisible() {
                const row = monRowRepeater.itemAt(win.selectedMonIdx);
                if (!row || !row.thumbFlick) return;
                const f = row.thumbFlick;
                const t = row.thumbRepeaterItem.itemAt(win.selectedWsRowIdx);
                if (!t || f.contentWidth <= f.width) return;
                if (t.x < f.contentX) f.contentX = Math.max(0, t.x);
                else if (t.x + t.width > f.contentX + f.width) f.contentX = Math.min(f.contentWidth - f.width, t.x + t.width - f.width);
            }

            // Click on a thumbnail: show it on the stage; click the shown one again to switch to it.
            function pickWorkspace(monModel, ws) {
                if (win.selectedMonId === monModel.monId && win.selectedWsId === ws.wsId && win.selectedIsNew === ws.isNew) {
                    win.switchToWorkspace(ws.wsId, monModel.name, ws.isNew);
                    return;
                }
                win.selectedMonId = monModel.monId;
                win.selectedWsId = ws.wsId;
                win.selectedIsNew = ws.isNew;
                win.selectedWinIdx = 0;
            }

            function moveMonitorSelection(delta: int) {
                const mons = win.monitorModels;
                if (mons.length <= 1) return;
                const nextMonIdx = (win.selectedMonIdx + delta + mons.length) % mons.length;
                const nextMon = mons[nextMonIdx];
                if (!nextMon || nextMon.workspaces.length === 0) return;
                win.selectedMonId = nextMon.monId;
                const targetRow = Math.min(win.selectedWsRowIdx, nextMon.workspaces.length - 1);
                win.selectedWsId = nextMon.workspaces[targetRow].wsId;
                win.selectedIsNew = nextMon.workspaces[targetRow].isNew;
                win.selectedWinIdx = 0;
                win.ensureSelectedVisible();
            }

            function moveWorkspaceSelection(delta: int) {
                const mon = win.monitorModels[win.selectedMonIdx];
                if (!mon || mon.workspaces.length === 0) return;
                const nextIdx = Math.max(0, Math.min(mon.workspaces.length - 1, win.selectedWsRowIdx + delta));
                win.selectedWsId = mon.workspaces[nextIdx].wsId;
                win.selectedIsNew = mon.workspaces[nextIdx].isNew;
                win.selectedWinIdx = 0;
                win.ensureSelectedVisible();
            }

            function moveWindowSelection(delta: int) {
                const mon = win.monitorModels[win.selectedMonIdx];
                if (!mon || mon.workspaces.length === 0) return;
                const ws = mon.workspaces[win.selectedWsRowIdx];
                if (!ws || ws.flatWindows.length === 0) {
                    if (win.monitorModels.length > 1) win.moveMonitorSelection(delta);
                    return;
                }
                const n = ws.flatWindows.length;
                win.selectedWinIdx = (win.selectedWinIdx + delta + n) % n;
            }

            function activateCurrentSelection() {
                const mon = win.monitorModels[win.selectedMonIdx];
                if (!mon || mon.workspaces.length === 0) return;
                const ws = mon.workspaces[win.selectedWsRowIdx];
                if (!ws) return;
                if (ws.flatWindows.length > 0) {
                    const idx = Math.max(0, Math.min(ws.flatWindows.length - 1, win.selectedWinIdx));
                    win.activateToplevel(ws.flatWindows[idx]);
                } else {
                    win.switchToWorkspace(ws.wsId, mon.name, ws.isNew);
                }
            }

            property bool isDragging: false
            property var dragToplevel: null
            property string dragSrcAddr: ""
            property int dragSrcMonId: -1
            property string dragSrcMonName: ""
            property int dragSrcWsId: -1
            property int dragSrcColIdx: -1
            property int dragSrcStackIdx: -1
            property int dragSrcColSize: 1
            property bool dragSrcFloating: false
            property string dragTitle: ""
            property string dragIconSource: ""
            property real dragStartX: 0
            property real dragStartY: 0
            property real dragX: 0
            property real dragY: 0
            property real dragGhostW: 220
            property real dragGhostH: 140
            property real dragHotspotX: 110
            property real dragHotspotY: 70

            // Drop mode: "" | "monitor" | "workspace" | "column" | "stack" | "swap"
            property string dropMode: ""
            property int dropMonId: -1
            property string dropMonName: ""
            property int dropWsId: -1
            property bool dropIsNew: false
            property int dropInsertCol: -1
            property int dropTargetCol: -1
            property int dropInsertStack: -1
            property real dropBarX: 0
            property real dropBarY: 0
            property string dropSwapAddr: ""
            property var hoveredWsList: null
            property var hoveredColStrip: null

            readonly property string dragTargetBadge: {
                if (!win.isDragging || !win.dropMode) return "";
                const crossMon = win.hasMultiMonitor && win.dropMonId !== win.dragSrcMonId && win.dropMonName !== "";
                if (win.dropMode === "monitor")
                    return "→ " + win.dropMonName + " · WS " + win.dropWsId;
                if (win.dropMode === "swap")
                    return crossMon ? ("⇄ " + win.dropMonName) : "⇄ Swap";
                if (win.dropMode === "workspace" || win.dropMode === "column") {
                    const wsLabel = win.dropIsNew ? ("+ WS " + win.dropWsId) : ("WS " + win.dropWsId);
                    if (crossMon) return "→ " + win.dropMonName + " · " + wsLabel;
                    if (win.dropWsId !== win.dragSrcWsId || win.dropIsNew) return "→ " + wsLabel;
                }
                return "";
            }

            function clearDropTarget() {
                win.dropMode = "";
                win.dropMonId = -1;
                win.dropMonName = "";
                win.dropWsId = -1;
                win.dropIsNew = false;
                win.dropInsertCol = -1;
                win.dropTargetCol = -1;
                win.dropInsertStack = -1;
                win.dropBarX = 0;
                win.dropBarY = 0;
                win.dropSwapAddr = "";
                win.hoveredWsList = null;
                win.hoveredColStrip = null;
            }

            function clearDragState() {
                win.isDragging = false;
                win.dragToplevel = null;
                win.dragSrcAddr = "";
                win.dragSrcMonId = -1;
                win.dragSrcMonName = "";
                win.dragSrcWsId = -1;
                win.dragSrcColIdx = -1;
                win.dragSrcStackIdx = -1;
                win.dragSrcColSize = 1;
                win.dragSrcFloating = false;
                win.dragTitle = "";
                win.dragIconSource = "";
                win.clearDropTarget();
            }

            function startPendingDrag(toplevel, addr: string, monId: int, monName: string, wsId: int, colIdx: int, stackIdx: int, colSize: int, floating: bool, title: string, iconSrc: string, sx: real, sy: real, cardW: real, cardH: real, localX: real, localY: real) {
                win.isDragging = false;
                win.dragToplevel = toplevel;
                win.dragSrcAddr = addr;
                win.dragSrcMonId = monId;
                win.dragSrcMonName = monName;
                win.dragSrcWsId = wsId;
                win.dragSrcColIdx = colIdx;
                win.dragSrcStackIdx = stackIdx;
                win.dragSrcColSize = colSize;
                win.dragSrcFloating = floating;
                win.dragTitle = title;
                win.dragIconSource = iconSrc;
                win.dragStartX = sx;
                win.dragStartY = sy;
                win.dragX = sx;
                win.dragY = sy;
                const gw = Math.max(180, Math.min(270, cardW));
                const gh = Math.max(115, Math.min(175, cardH));
                win.dragGhostW = gw;
                win.dragGhostH = gh;
                win.dragHotspotX = cardW > 0 ? Math.max(20, Math.min(gw - 20, localX * (gw / cardW))) : gw / 2;
                win.dragHotspotY = cardH > 0 ? Math.max(16, Math.min(gh - 16, localY * (gh / cardH))) : gh / 2;
                win.clearDropTarget();
            }

            function updateDragPosition(sx: real, sy: real) {
                win.dragX = sx;
                win.dragY = sy;
                if (!win.isDragging && Math.hypot(sx - win.dragStartX, sy - win.dragStartY) >= 8)
                    win.isDragging = true;
                if (win.isDragging) win.updateDropTarget();
            }

            function updateDropTarget() {
                if (!win.isDragging) { win.clearDropTarget(); return; }
                const wsList = null;

                // 1) Workspace thumbnails: move the window to that workspace (and monitor).
                for (let mi = 0; mi < monRowRepeater.count; mi++) {
                    const row = monRowRepeater.itemAt(mi);
                    if (!row || !row.thumbRepeaterItem) continue;
                    for (let ti = 0; ti < row.thumbRepeaterItem.count; ti++) {
                        const th = row.thumbRepeaterItem.itemAt(ti);
                        if (!th) continue;
                        const p = slideContainer.mapToItem(th, win.dragX, win.dragY);
                        if (p.x < 0 || p.x > th.width || p.y < 0 || p.y > th.height) continue;
                        win.clearDropTarget();
                        const ws = th.modelData;
                        if (ws.isNew || ws.wsId !== win.dragSrcWsId || row.modelData.monId !== win.dragSrcMonId) {
                            win.dropMode = "workspace";
                            win.dropMonId = row.modelData.monId;
                            win.dropMonName = row.modelData.name;
                            win.dropWsId = ws.wsId;
                            win.dropIsNew = ws.isNew;
                        }
                        return;
                    }
                }

                // 2) The stage (selected workspace): column insert, stack reorder or swap.
                const rowItem = wsRowItem;
                const targetMonCol = monColItem;
                const pStage = slideContainer.mapToItem(rowItem, win.dragX, win.dragY);
                if (!rowItem.monModel || pStage.x < 0 || pStage.x > rowItem.width || pStage.y < 0 || pStage.y > rowItem.height) {
                    win.clearDropTarget();
                    return;
                }

                const cols = rowItem.modelData.columns;
                const sameWs = !rowItem.isNew && rowItem.wsId === win.dragSrcWsId && targetMonCol.monId === win.dragSrcMonId;

                if (rowItem.isNew || cols.length === 0) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    if (!sameWs) {
                        win.dropMode = "workspace";
                        win.dropMonId = targetMonCol.monId;
                        win.dropMonName = targetMonCol.monName;
                        win.dropWsId = rowItem.wsId;
                        win.dropIsNew = rowItem.isNew;
                    }
                    return;
                }

                const strip = rowItem.colStripItem;
                const pStrip = slideContainer.mapToItem(strip, win.dragX, win.dragY);
                if (pStrip.x < 0 || pStrip.x > strip.width) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    if (!sameWs) {
                        win.dropMode = "workspace";
                        win.dropMonId = targetMonCol.monId;
                        win.dropMonName = targetMonCol.monName;
                        win.dropWsId = rowItem.wsId;
                        win.dropIsNew = rowItem.isNew;
                    }
                    return;
                }

                if (Hypr.layout !== "scrolling" || win.dragSrcFloating) {
                    if (!win.dragSrcFloating && rowItem.colRepeaterItem) {
                        for (let ci = 0; ci < rowItem.colRepeaterItem.count; ci++) {
                            const colItem = rowItem.colRepeaterItem.itemAt(ci);
                            if (!colItem || !colItem.winRepeaterItem) continue;
                            for (let wi = 0; wi < colItem.winRepeaterItem.count; wi++) {
                                const wCard = colItem.winRepeaterItem.itemAt(wi);
                                if (!wCard) continue;
                                const pWin = slideContainer.mapToItem(wCard, win.dragX, win.dragY);
                                if (pWin.x >= 0 && pWin.x <= wCard.width && pWin.y >= 0 && pWin.y <= wCard.height) {
                                    if (wCard.addr && wCard.addr !== win.dragSrcAddr && !colItem.modelData.floating) {
                                        win.clearDropTarget();
                                        win.hoveredWsList = wsList;
                                        win.hoveredColStrip = strip;
                                        win.dropMode = "swap";
                                        win.dropMonId = targetMonCol.monId;
                                        win.dropMonName = targetMonCol.monName;
                                        win.dropWsId = rowItem.wsId;
                                        win.dropIsNew = false;
                                        win.dropSwapAddr = wCard.addr;
                                        return;
                                    }
                                }
                            }
                        }
                    }
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    win.hoveredColStrip = strip;
                    if (!sameWs) {
                        win.dropMode = "workspace";
                        win.dropMonId = targetMonCol.monId;
                        win.dropMonName = targetMonCol.monName;
                        win.dropWsId = rowItem.wsId;
                        win.dropIsNew = rowItem.isNew;
                    }
                    return;
                }

                const pRow = slideContainer.mapToItem(rowItem.colRowItem, win.dragX, win.dragY);

                // Vertical reorder inside the dragged window's own stacked column.
                if (sameWs && win.dragSrcColSize > 1 && rowItem.colRepeaterItem) {
                    for (let ci = 0; ci < rowItem.colRepeaterItem.count; ci++) {
                        const colItem = rowItem.colRepeaterItem.itemAt(ci);
                        if (!colItem || colItem.modelData.realColIdx !== win.dragSrcColIdx || !colItem.winRepeaterItem) continue;
                        if (pRow.x >= colItem.x + 18 && pRow.x <= colItem.x + colItem.width - 18 && colItem.winRepeaterItem.count > 1) {
                            const pCol = slideContainer.mapToItem(colItem, win.dragX, win.dragY);
                            let insertStack = colItem.winRepeaterItem.count;
                            let barY = 0;
                            for (let wi = 0; wi < colItem.winRepeaterItem.count; wi++) {
                                const wCard = colItem.winRepeaterItem.itemAt(wi);
                                if (!wCard) continue;
                                if (pCol.y < wCard.y + wCard.height / 2) {
                                    insertStack = wi;
                                    if (wi === 0) barY = Math.max(2, wCard.y - 2);
                                    else {
                                        const prevW = colItem.winRepeaterItem.itemAt(wi - 1);
                                        barY = (prevW.y + prevW.height + wCard.y) / 2;
                                    }
                                    break;
                                }
                            }
                            if (insertStack === colItem.winRepeaterItem.count) {
                                const lastW = colItem.winRepeaterItem.itemAt(colItem.winRepeaterItem.count - 1);
                                barY = Math.min(colItem.height - 4, lastW.y + lastW.height - 2);
                            }
                            win.clearDropTarget();
                            win.hoveredWsList = wsList;
                            win.hoveredColStrip = strip;
                            const targetItem = insertStack < colItem.winRepeaterItem.count
                                ? colItem.winRepeaterItem.itemAt(insertStack).modelData.realStackIdx
                                : (colItem.winRepeaterItem.itemAt(colItem.winRepeaterItem.count - 1).modelData.realStackIdx + 1);
                            if (targetItem !== win.dragSrcStackIdx && targetItem !== win.dragSrcStackIdx + 1) {
                                win.dropMode = "stack";
                                win.dropMonId = targetMonCol.monId;
                                win.dropMonName = targetMonCol.monName;
                                win.dropWsId = rowItem.wsId;
                                win.dropIsNew = false;
                                win.dropTargetCol = win.dragSrcColIdx;
                                win.dropInsertStack = targetItem;
                                win.dropBarY = barY;
                            }
                            return;
                        }
                    }
                }

                // Horizontal column insertion slot on this workspace (same monitor or across monitors).
                const tiledCols = [];
                if (rowItem.colRepeaterItem) {
                    for (let ci = 0; ci < rowItem.colRepeaterItem.count; ci++) {
                        const colItem = rowItem.colRepeaterItem.itemAt(ci);
                        if (colItem && !colItem.modelData.floating) tiledCols.push(colItem);
                    }
                }
                if (tiledCols.length === 0) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    win.hoveredColStrip = strip;
                    if (!sameWs) {
                        win.dropMode = "workspace";
                        win.dropMonId = targetMonCol.monId;
                        win.dropMonName = targetMonCol.monName;
                        win.dropWsId = rowItem.wsId;
                        win.dropIsNew = rowItem.isNew;
                    }
                    return;
                }

                let k = tiledCols.length;
                for (let ti = 0; ti < tiledCols.length; ti++) {
                    if (pRow.x < tiledCols[ti].x + tiledCols[ti].width / 2) {
                        k = ti;
                        break;
                    }
                }

                let barX = 0;
                if (k === 0) {
                    barX = tiledCols[0].x - 3;
                } else if (k === tiledCols.length) {
                    const lastC = tiledCols[tiledCols.length - 1];
                    barX = lastC.x + lastC.width + 3;
                } else {
                    const prevC = tiledCols[k - 1];
                    const nextC = tiledCols[k];
                    barX = (prevC.x + prevC.width + nextC.x) / 2;
                }

                const realInsertCol = k < tiledCols.length
                    ? tiledCols[k].modelData.realColIdx
                    : (tiledCols[tiledCols.length - 1].modelData.realColIdx + 1);

                if (sameWs && win.dragSrcColSize === 1
                        && (realInsertCol === win.dragSrcColIdx || realInsertCol === win.dragSrcColIdx + 1)) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    win.hoveredColStrip = strip;
                    return;
                }

                const wantCol = (sameWs && win.dragSrcColSize === 1 && realInsertCol > win.dragSrcColIdx)
                    ? (realInsertCol - 1)
                    : realInsertCol;

                win.clearDropTarget();
                win.hoveredWsList = wsList;
                win.hoveredColStrip = strip;
                win.dropMode = "column";
                win.dropMonId = targetMonCol.monId;
                win.dropMonName = targetMonCol.monName;
                win.dropWsId = rowItem.wsId;
                win.dropIsNew = false;
                win.dropInsertCol = k;
                win.dropTargetCol = wantCol;
                win.dropBarX = barX;
            }

            function commitDragDrop() {
                const mode = win.dropMode;
                const addr = win.dragSrcAddr;
                const srcWs = win.dragSrcWsId;
                const srcCol = win.dragSrcColIdx;
                const srcColSize = win.dragSrcColSize;
                const srcStack = win.dragSrcStackIdx;
                const dstMonId = win.dropMonId;
                const dstMonName = win.dropMonName;
                const dstWs = win.dropWsId;
                const dstIsNew = win.dropIsNew;
                const dstCol = win.dropTargetCol;
                const dstStack = win.dropInsertStack;
                const swapAddr = win.dropSwapAddr;
                win.clearDragState();
                if (!addr || !mode) return;

                if (mode === "workspace" || mode === "monitor") {
                    Hypr.placeWindowInOverview(addr, srcWs, dstWs, -1, "", dstMonName, dstIsNew);
                    win.selectedMonId = dstMonId;
                    win.selectedWsId = dstWs;
                    win.selectedIsNew = false;
                } else if (mode === "column") {
                    const expelDir = (srcWs === dstWs && srcColSize > 1) ? (dstCol <= srcCol ? "prev" : "next") : "";
                    Hypr.placeWindowInOverview(addr, srcWs, dstWs, dstCol, expelDir, dstMonName, dstIsNew);
                    win.selectedMonId = dstMonId;
                    win.selectedWsId = dstWs;
                    win.selectedIsNew = false;
                } else if (mode === "stack") {
                    const finalStack = dstStack > srcStack ? (dstStack - 1) : dstStack;
                    const delta = finalStack - srcStack;
                    if (delta !== 0) Hypr.moveWindowInStack(addr, delta);
                } else if (mode === "swap" && swapAddr) {
                    Hypr.swapWindows(addr, swapAddr);
                }
            }

            Timer {
                id: autoScrollTimer
                interval: 16
                repeat: true
                running: win.isDragging
                onTriggered: {
                    const strip = win.hoveredColStrip;
                    if (!strip || strip.contentWidth <= strip.width) return;
                    const pStrip = slideContainer.mapToItem(strip, win.dragX, win.dragY);
                    const maxX = strip.contentWidth - strip.width;
                    let moved = false;
                    if (pStrip.x >= 0 && pStrip.x < 48 && strip.contentX > 0) {
                        strip.contentX = Math.max(0, strip.contentX - Math.max(3, Math.round((48 - pStrip.x) * 0.25)));
                        moved = true;
                    } else if (pStrip.x > strip.width - 48 && pStrip.x <= strip.width && strip.contentX < maxX) {
                        strip.contentX = Math.min(maxX, strip.contentX + Math.max(3, Math.round((pStrip.x - (strip.width - 48)) * 0.25)));
                        moved = true;
                    }
                    if (moved) win.updateDropTarget();
                }
            }

            function resetForOpen() {
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
                Hyprland.refreshToplevels();
                win.clearDragState();
                win.query = "";
                searchInput.text = "";
                win.selectedMonId = Hyprland.focusedMonitor?.id ?? win.monitor?.id ?? -1;
                win.selectedWsId = Hyprland.focusedWorkspace?.id ?? win.monitor?.activeWorkspace?.id ?? 1;
                win.selectedIsNew = false;
                win.selectedWinIdx = 0;
                focusTimer.restart();
            }

            Shortcut {
                sequences: ["Escape"]
                onActivated: {
                    if (win.isDragging) win.clearDragState();
                    else win.close();
                }
            }

            Connections {
                target: Hypr
                function onOverviewOpenChanged() {
                    if (Hypr.overviewOpen) win.resetForOpen();
                }
                function onOverviewActionBusyChanged() {
                    if (!Hypr.overviewActionBusy && Hypr.overviewOpen) focusTimer.restart();
                }
            }

            Timer {
                id: focusTimer
                interval: 30
                onTriggered: {
                    searchInput.forceActiveFocus();
                    win.ensureSelectedVisible();
                }
            }

            Component.onCompleted: {
                Popups.closeModals("overview");
                win.resetForOpen();
            }

            // Dimmed backdrop; clicking outside closes the Overview.
            Rectangle {
                anchors.fill: parent
                color: Theme.alpha(Theme.shade, 0.78 * root.animProgress)

                MouseArea {
                    anchors.fill: parent
                    onClicked: win.close()
                }
            }

            Item {
                id: slideContainer
                anchors.fill: parent
                opacity: root.animProgress
                transform: [
                    Scale {
                        origin.x: slideContainer.width / 2
                        origin.y: slideContainer.height / 2
                        xScale: 0.96 + 0.04 * root.animProgress
                        yScale: 0.96 + 0.04 * root.animProgress
                    },
                    Translate {
                        y: (1.0 - root.animProgress) * 120
                    }
                ]

                // ---- monitor rows: label column + workspace thumbnails ----
                ColumnLayout {
                    id: monRows
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 26
                    width: Math.min(implicitWidth, parent.width - 48)
                    spacing: 8
                    visible: win.monitorModels.length > 0

                    Repeater {
                        id: monRowRepeater
                        model: win.monitorModels

                        delegate: RowLayout {
                            id: monRow
                            required property var modelData
                            required property int index
                            readonly property real aspect: modelData.logicalW / Math.max(1, modelData.logicalH)
                            readonly property int miniH: 80
                            readonly property int miniW: Math.round(miniH * aspect)
                            readonly property string wallUrl: Wallpapers.urlForScreen(modelData.name)
                            readonly property alias thumbFlick: thumbFlick
                            readonly property alias thumbRepeaterItem: thumbRepeater
                            Layout.fillWidth: true
                            spacing: 16

                            // Label column
                            ColumnLayout {
                                Layout.preferredWidth: 140
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    text: monRow.modelData.label
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    color: monRow.modelData.focused ? Theme.accentInk : Theme.text
                                    elide: Text.ElideLeft
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    visible: monRow.modelData.label !== monRow.modelData.name
                                    text: monRow.modelData.name
                                    font.pixelSize: 12
                                    color: Theme.textFaint
                                }
                            }

                            Flickable {
                                id: thumbFlick
                                Layout.fillWidth: true
                                Layout.preferredWidth: thumbRow.implicitWidth
                                Layout.preferredHeight: thumbRow.implicitHeight
                                contentWidth: thumbRow.implicitWidth
                                contentHeight: height
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                flickableDirection: Flickable.HorizontalFlick

                                Row {
                                    id: thumbRow
                                    spacing: 10

                                    Repeater {
                                        id: thumbRepeater
                                        model: monRow.modelData.workspaces

                                        delegate: Rectangle {
                                            id: thumb
                                            required property var modelData
                                            required property int index
                                            readonly property bool isNew: modelData.isNew
                                            readonly property bool isShown: win.selectedMonId === monRow.modelData.monId
                                                && win.selectedWsId === modelData.wsId && win.selectedIsNew === modelData.isNew
                                            readonly property bool isMonActive: !isNew && monRow.modelData.activeWsId === modelData.wsId
                                            readonly property bool isDrop: win.isDragging && win.dropMode === "workspace"
                                                && win.dropMonId === monRow.modelData.monId
                                                && win.dropWsId === modelData.wsId && win.dropIsNew === modelData.isNew

                                            width: monRow.miniW + 8
                                            height: monRow.miniH + 8 + 20
                                            radius: 12
                                            color: isDrop ? Theme.accentSoftHover
                                                 : isShown ? Theme.accentSoft
                                                 : isMonActive ? Theme.component
                                                 : thumbMouse.containsMouse ? Theme.alpha(Theme.text, 0.05)
                                                 : "transparent"
                                            border.width: isShown || isDrop ? 2 : 1
                                            border.color: isShown || isDrop ? Theme.accent
                                                        : isMonActive ? Theme.alpha(Theme.text, 0.10)
                                                        : "transparent"
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                            ClippingRectangle {
                                                id: mini
                                                x: 4
                                                y: 4
                                                width: monRow.miniW
                                                height: monRow.miniH
                                                radius: 8
                                                color: thumb.isNew ? Theme.alpha(Theme.text, 0.03) : Theme.bg

                                                Image {
                                                    anchors.fill: parent
                                                    visible: !thumb.isNew && monRow.wallUrl !== ""
                                                    source: visible ? monRow.wallUrl : ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    sourceSize.width: 320
                                                    sourceSize.height: 200
                                                    opacity: 0.85
                                                }

                                                // Window outlines at their real positions.
                                                Repeater {
                                                    model: thumb.isNew ? [] : thumb.modelData.flatWindows
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        readonly property var ipc: modelData?.lastIpcObject ?? null
                                                        readonly property real k: monRow.miniH / Math.max(1, monRow.modelData.logicalH)
                                                        readonly property real wx: ipc?.at ? (Number(ipc.at[0]) - monRow.modelData.mx) : 0
                                                        readonly property real wy: ipc?.at ? (Number(ipc.at[1]) - monRow.modelData.my) : 0
                                                        x: Math.round(wx * k)
                                                        y: Math.round(wy * k)
                                                        width: Math.max(6, Math.round((ipc?.size ? Number(ipc.size[0]) : monRow.modelData.logicalW / 2) * k))
                                                        height: Math.max(6, Math.round((ipc?.size ? Number(ipc.size[1]) : monRow.modelData.logicalH) * k))
                                                        radius: 3
                                                        color: Theme.alpha(Theme.mix(Theme.bg, Theme.primary, 0.5), 0.92)
                                                        border.width: 1
                                                        border.color: Theme.alpha(Theme.text, 0.12)
                                                        readonly property string iconSrc: win.iconFor(modelData)
                                                        Image {
                                                            anchors.centerIn: parent
                                                            visible: parent.iconSrc !== "" && parent.width > 22 && parent.height > 22
                                                            source: visible ? parent.iconSrc : ""
                                                            width: 16
                                                            height: 16
                                                            sourceSize.width: 32
                                                            sourceSize.height: 32
                                                            asynchronous: true
                                                        }
                                                    }
                                                }

                                                // Dashed outline + plus for the "New" tile.
                                                Canvas {
                                                    anchors.fill: parent
                                                    visible: thumb.isNew
                                                    onPaint: {
                                                        const ctx = getContext("2d");
                                                        ctx.reset();
                                                        ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.22);
                                                        ctx.lineWidth = 1;
                                                        ctx.setLineDash([4, 3]);
                                                        const r = 8, w = width - 1, h = height - 1;
                                                        ctx.beginPath();
                                                        ctx.roundedRect(0.5, 0.5, w, h, r, r);
                                                        ctx.stroke();
                                                    }
                                                }
                                                Icon {
                                                    anchors.centerIn: parent
                                                    visible: thumb.isNew
                                                    icon: "add"
                                                    size: 22
                                                    color: thumb.isDrop ? Theme.accentInk : Theme.textFaint
                                                }
                                            }

                                            RowLayout {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                anchors.leftMargin: 7
                                                anchors.rightMargin: 7
                                                anchors.bottomMargin: 2
                                                height: 18
                                                StyledText {
                                                    text: thumb.isNew ? "New" : String(thumb.modelData.wsId)
                                                    font.pixelSize: 12
                                                    font.weight: thumb.isShown ? Font.Medium : Font.Normal
                                                    font.features: { "tnum": 1 }
                                                    color: thumb.isShown ? Theme.text : thumb.isNew ? Theme.textFaint : Theme.textDim
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            MouseArea {
                                                id: thumbMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: if (!win.isDragging) win.pickWorkspace(monRow.modelData, thumb.modelData)
                                                onDoubleClicked: if (!win.isDragging) win.switchToWorkspace(thumb.modelData.wsId, monRow.modelData.name, thumb.modelData.isNew)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Empty search state
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: win.monitorModels.length === 0
                    spacing: Theme.spaceS
                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        icon: "search_off"
                        size: 40
                        color: Theme.textFaint
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No windows matching \"" + win.query + "\""
                        font.pixelSize: 15
                        color: Theme.textDim
                    }
                }

                // ---- stage: the selected workspace's windows ----
                Item {
                    id: wsRowItem
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: monRows.bottom
                    anchors.bottom: searchPill.top
                    anchors.leftMargin: 80
                    anchors.rightMargin: 80
                    anchors.topMargin: 36
                    anchors.bottomMargin: 40
                    visible: win.monitorModels.length > 0

                    readonly property var emptyWs: ({ wsId: -1, isNew: true, columns: [], flatWindows: [] })
                    readonly property var monModel: win.monitorModels[win.selectedMonIdx] ?? null
                    readonly property var modelData: monModel ? (monModel.workspaces[win.selectedWsRowIdx] ?? emptyWs) : emptyWs
                    readonly property int index: win.selectedWsRowIdx
                    readonly property int wsId: modelData.wsId
                    readonly property bool isNew: modelData.isNew
                    readonly property bool isSelected: true
                    readonly property bool isDropTargetRow: win.isDragging && win.dropMode !== ""
                        && win.dropMonId === monColItem.monId && win.dropWsId === wsId && win.dropIsNew === isNew
                    readonly property alias colStripItem: colStrip
                    readonly property alias colRowItem: colRow
                    readonly property alias colRepeaterItem: colRepeater

                    // Same shape as a monitor entry, for the column/stack/swap drop logic.
                    QtObject {
                        id: monColItem
                        readonly property var modelData: wsRowItem.monModel ?? ({ workspaces: [] })
                        readonly property int monId: wsRowItem.monModel?.monId ?? -1
                        readonly property string monName: wsRowItem.monModel?.name ?? ""
                        readonly property real logicalW: wsRowItem.monModel?.logicalW ?? 1440
                        readonly property real logicalH: wsRowItem.monModel?.logicalH ?? 900
                    }

                    // Empty or new workspace
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: wsRowItem.modelData.columns.length === 0
                        spacing: 8
                        Icon {
                            Layout.alignment: Qt.AlignHCenter
                            icon: wsRowItem.isNew ? "add_circle" : "desktop_windows"
                            size: 32
                            color: wsRowItem.isDropTargetRow ? Theme.accentInk : Theme.textFaint
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: wsRowItem.isNew ? "New workspace " + wsRowItem.wsId : "Workspace " + wsRowItem.wsId + " is empty"
                            font.pixelSize: 15
                            color: Theme.textDim
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Press Enter or click its thumbnail again to go there"
                            font.pixelSize: 13
                            color: Theme.textFaint
                        }
                    }

                    // Horizontal strip of window columns
                    Flickable {
                        id: colStrip
                        anchors.fill: parent
                        clip: false
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: Math.max(width, colRow.implicitWidth)
                        contentHeight: height
                        interactive: contentWidth > width

                        readonly property int footerH: 40
                        readonly property int cardH: height - footerH
                        readonly property int basePreviewW: Math.max(240, Math.round(cardH * (monColItem.logicalW / Math.max(1, monColItem.logicalH))))

                        Row {
                            id: colRow
                            x: implicitWidth < colStrip.width ? Math.round((colStrip.width - implicitWidth) / 2) : 0
                            height: colStrip.height
                            spacing: 32
                            visible: wsRowItem.modelData.columns.length > 0

                            Repeater {
                                id: colRepeater
                                model: wsRowItem.modelData.columns

                                delegate: Item {
                                    id: colItem
                                    required property var modelData
                                    readonly property int minColW: 200
                                    readonly property int maxColW: Math.max(260, Math.floor(colStrip.width * 0.72))
                                    width: Math.max(minColW, Math.min(maxColW, Math.round(colStrip.basePreviewW * modelData.colWidthRatio)))
                                    height: colStrip.height

                                    readonly property alias winRepeaterItem: winRepeater

                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: 12

                                        Repeater {
                                            id: winRepeater
                                            model: colItem.modelData.windows

                                            delegate: Item {
                                                id: winCard
                                                required property var modelData
                                                readonly property var toplevel: modelData.toplevel
                                                readonly property int flatIndex: modelData.flatIndex
                                                readonly property bool isWinSelected: !win.isDragging && wsRowItem.isSelected && flatIndex === win.selectedWinIdx
                                                readonly property string iconSource: win.iconFor(toplevel)
                                                readonly property string addr: toplevel?.address || toplevel?.lastIpcObject?.address || ""
                                                readonly property bool isDraggedCard: win.isDragging && win.dragSrcAddr === addr
                                                readonly property bool isSwapTarget: win.isDragging && win.dropMode === "swap" && win.dropSwapAddr === addr
                                                readonly property bool controlsVisible: !win.isDragging && (isWinSelected || winHover.containsMouse)

                                                readonly property var monWsList: monColItem.modelData.workspaces
                                                readonly property var prevWsEntry: wsRowItem.index > 0 ? monWsList[wsRowItem.index - 1] : null
                                                readonly property var nextWsEntry: (wsRowItem.index + 1 < monWsList.length) ? monWsList[wsRowItem.index + 1] : null

                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                opacity: isDraggedCard ? 0.32 : 1.0
                                                Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

                                                onIsWinSelectedChanged: {
                                                    if (isWinSelected && colStrip.contentWidth > colStrip.width) {
                                                        const p = winCard.mapToItem(colStrip.contentItem, 0, 0);
                                                        if (p.x < colStrip.contentX)
                                                            colStrip.contentX = Math.max(0, p.x);
                                                        else if (p.x + winCard.width > colStrip.contentX + colStrip.width)
                                                            colStrip.contentX = Math.min(colStrip.contentWidth - colStrip.width, p.x + winCard.width - colStrip.width);
                                                    }
                                                }

                                                // Selection / swap outline, 4px outside the preview.
                                                Rectangle {
                                                    anchors.fill: frame
                                                    anchors.margins: -6
                                                    radius: 20
                                                    color: winCard.isSwapTarget ? Theme.accentSoft : "transparent"
                                                    border.width: 2
                                                    border.color: Theme.accent
                                                    visible: winCard.isWinSelected || winCard.isSwapTarget
                                                }

                                                ClippingRectangle {
                                                    id: frame
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.bottom: footer.top
                                                    anchors.bottomMargin: 10
                                                    radius: 14
                                                    color: Theme.alpha(Theme.bg, 0.92)
                                                    border.width: 1
                                                    border.color: winHover.containsMouse && !win.isDragging ? Theme.alpha(Theme.text, 0.24) : Theme.alpha(Theme.text, 0.12)

                                                    ScreencopyView {
                                                        id: preview
                                                        anchors.fill: parent
                                                        captureSource: winCard.toplevel?.wayland ?? null
                                                        live: true
                                                        paintCursor: false
                                                    }

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        visible: !preview.hasContent
                                                        icon: "web_asset"
                                                        size: 36
                                                        color: Theme.textFaint
                                                    }
                                                }

                                                MouseArea {
                                                    id: winHover
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    preventStealing: true
                                                    cursorShape: win.isDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                                    onEntered: {
                                                        if (!win.isDragging) win.selectedWinIdx = winCard.flatIndex;
                                                    }
                                                    onPressed: mouse => {
                                                        const p = winHover.mapToItem(slideContainer, mouse.x, mouse.y);
                                                        win.startPendingDrag(
                                                            winCard.toplevel,
                                                            winCard.addr,
                                                            monColItem.monId,
                                                            monColItem.monName,
                                                            wsRowItem.wsId,
                                                            colItem.modelData.realColIdx,
                                                            winCard.modelData.realStackIdx,
                                                            colItem.modelData.totalWindows,
                                                            colItem.modelData.floating,
                                                            winCard.toplevel?.title || win.appNameFor(winCard.toplevel),
                                                            winCard.iconSource,
                                                            p.x, p.y,
                                                            frame.width, frame.height,
                                                            mouse.x, mouse.y
                                                        );
                                                    }
                                                    onPositionChanged: mouse => {
                                                        if (pressed) {
                                                            const p = winHover.mapToItem(slideContainer, mouse.x, mouse.y);
                                                            win.updateDragPosition(p.x, p.y);
                                                        }
                                                    }
                                                    onReleased: mouse => {
                                                        if (win.isDragging) {
                                                            win.commitDragDrop();
                                                        } else {
                                                            win.clearDragState();
                                                            win.activateToplevel(winCard.toplevel);
                                                        }
                                                    }
                                                    onCanceled: win.clearDragState()
                                                }

                                                // Hover controls: move to previous / next workspace, close.
                                                Row {
                                                    anchors.top: frame.top
                                                    anchors.right: frame.right
                                                    anchors.margins: 10
                                                    spacing: 6
                                                    visible: winCard.controlsVisible

                                                    Repeater {
                                                        model: [
                                                            { icon: "keyboard_arrow_left", tip: "Move to previous workspace", act: "prev" },
                                                            { icon: "keyboard_arrow_right", tip: "Move to next workspace", act: "next" },
                                                            { icon: "close", tip: "Close window", act: "close" }
                                                        ]
                                                        delegate: Rectangle {
                                                            required property var modelData
                                                            readonly property bool usable: modelData.act === "prev" ? (winCard.prevWsEntry !== null && !winCard.prevWsEntry.isNew) : true
                                                            width: 30
                                                            height: 30
                                                            radius: 15
                                                            opacity: usable ? 1 : 0.4
                                                            color: ctlMouse.containsMouse && usable ? Qt.rgba(0, 0, 0, 0.75) : Qt.rgba(0, 0, 0, 0.55)
                                                            Icon {
                                                                anchors.centerIn: parent
                                                                icon: parent.modelData.icon
                                                                size: 17
                                                                color: "#FFFFFF"
                                                            }
                                                            MouseArea {
                                                                id: ctlMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                enabled: parent.usable
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    const a = parent.modelData.act;
                                                                    if (!winCard.addr && a !== "close") return;
                                                                    if (a === "prev") {
                                                                        Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, winCard.prevWsEntry.wsId, -1, "", monColItem.monName, false);
                                                                    } else if (a === "next") {
                                                                        if (winCard.nextWsEntry)
                                                                            Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, winCard.nextWsEntry.wsId, -1, "", monColItem.monName, winCard.nextWsEntry.isNew);
                                                                        else
                                                                            Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, win.nextNewWsId, -1, "", monColItem.monName, true);
                                                                    } else {
                                                                        if (winCard.toplevel?.wayland) winCard.toplevel.wayland.close();
                                                                        else if (winCard.addr) Hypr.closeWindow(winCard.addr);
                                                                    }
                                                                    searchInput.forceActiveFocus();
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                // Title below the preview
                                                RowLayout {
                                                    id: footer
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    anchors.bottom: parent.bottom
                                                    width: Math.min(implicitWidth, parent.width)
                                                    height: 26
                                                    spacing: 8

                                                    Image {
                                                        visible: winCard.iconSource !== ""
                                                        source: winCard.iconSource
                                                        Layout.preferredWidth: 22
                                                        Layout.preferredHeight: 22
                                                        sourceSize.width: 44
                                                        sourceSize.height: 44
                                                        asynchronous: true
                                                    }
                                                    Icon {
                                                        visible: winCard.iconSource === ""
                                                        icon: "web_asset"
                                                        size: 20
                                                        color: Theme.textDim
                                                    }
                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        Layout.maximumWidth: winCard.width - 40
                                                        text: winCard.toplevel?.title || win.appNameFor(winCard.toplevel)
                                                        font.pixelSize: 14
                                                        font.weight: winCard.isWinSelected ? Font.Medium : Font.Normal
                                                        color: winCard.isWinSelected ? Theme.text : Theme.textDim
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Horizontal insertion bar when dragging inside a stacked column.
                                    Rectangle {
                                        visible: win.isDragging
                                                 && win.dropMode === "stack"
                                                 && win.dropMonId === monColItem.monId
                                                 && win.dropWsId === wsRowItem.wsId
                                                 && win.dropTargetCol === colItem.modelData.realColIdx
                                        z: 10
                                        x: 4
                                        y: Math.max(0, Math.min(colItem.height - height, win.dropBarY - height / 2))
                                        width: colItem.width - 8
                                        height: 4
                                        radius: 2
                                        color: Theme.accent
                                    }
                                }
                            }
                        }

                        // Vertical insertion bar between columns.
                        Rectangle {
                            visible: win.isDragging
                                     && win.dropMode === "column"
                                     && win.dropMonId === monColItem.monId
                                     && win.dropWsId === wsRowItem.wsId
                            z: 10
                            x: Math.max(0, Math.min(colStrip.contentWidth - width, colRow.x + win.dropBarX - width / 2))
                            y: 0
                            width: 4
                            height: colStrip.cardH
                            radius: 2
                            color: Theme.accent
                        }
                    }
                }

                // ---- filter field ----
                Rectangle {
                    id: searchPill
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 64
                    width: Math.min(440, parent.width - 48)
                    height: 44
                    radius: 22
                    color: Theme.overviewBg
                    border.width: 1
                    border.color: searchInput.activeFocus && searchInput.text !== "" ? Theme.accentLine : Theme.alpha(Theme.text, 0.10)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 8
                        spacing: 10

                        Icon { icon: "search"; size: 20; color: Theme.textFaint }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgOnAccent
                            clip: true
                            onTextChanged: {
                                win.query = text;
                                win.selectedWinIdx = 0;
                            }

                            // ←/→ (Tab) windows, ↑/↓ workspaces, Alt+↑/↓ monitors, Enter go.
                            Keys.onPressed: event => {
                                const alt = (event.modifiers & (Qt.AltModifier | Qt.ControlModifier)) !== 0;
                                if (event.key === Qt.Key_Escape) {
                                    if (win.isDragging) win.clearDragState();
                                    else win.close();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    win.activateCurrentSelection();
                                    event.accepted = true;
                                } else if (alt && (event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                                    win.moveMonitorSelection(event.key === Qt.Key_Down ? 1 : -1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) {
                                    win.moveWorkspaceSelection(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) {
                                    win.moveWorkspaceSelection(-1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                                    win.moveWindowSelection(1);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                                    win.moveWindowSelection(-1);
                                    event.accepted = true;
                                }
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                visible: !searchInput.text
                                text: "Type to filter windows"
                                font.pixelSize: 14
                                color: Theme.textFaint
                                elide: Text.ElideRight
                            }
                        }

                        IconButton {
                            visible: searchInput.text !== ""
                            icon: "close"
                            implicitWidth: 28
                            implicitHeight: 28
                            iconSize: 16
                            onClicked: searchInput.text = ""
                        }
                    }
                }

                // Floating drag preview following the cursor.
                Rectangle {
                    id: dragGhost
                    visible: win.isDragging
                    z: 100
                    width: win.dragGhostW
                    height: win.dragGhostH
                    x: Math.max(0, Math.min(slideContainer.width - width, win.dragX - win.dragHotspotX))
                    y: Math.max(0, Math.min(slideContainer.height - height, win.dragY - win.dragHotspotY))
                    radius: 14
                    color: Theme.alpha(Theme.bg, 0.96)
                    border.width: 2
                    border.color: Theme.accent
                    opacity: 0.95

                    ClippingRectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: 11
                        color: Theme.bg

                        ScreencopyView {
                            id: ghostPreview
                            anchors.fill: parent
                            captureSource: win.dragToplevel?.wayland ?? null
                            live: true
                            paintCursor: false
                        }

                        Icon {
                            anchors.centerIn: parent
                            visible: !ghostPreview.hasContent
                            icon: "web_asset"
                            size: 30
                            color: Theme.textDim
                        }
                    }

                    Rectangle {
                        visible: win.dragTargetBadge !== ""
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 8
                        implicitWidth: ghostBadgeLbl.implicitWidth + 16
                        implicitHeight: 24
                        radius: 12
                        color: Theme.accent

                        StyledText {
                            id: ghostBadgeLbl
                            anchors.centerIn: parent
                            text: win.dragTargetBadge
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.fgOnAccent
                        }
                    }
                }
            }
        }
    }
}
