import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// Niri-style vertical workspace Overview (SUPER+Tab / SUPER+W / 4-finger swipe / `qs ipc call overview toggle`).
// Workspaces are stacked vertically with live window columns arranged horizontally inside each strip.
// On multi-monitor setups, all active monitors are shown side-by-side so windows can be dragged and
// dropped freely between workspaces and across monitors.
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

            function ensureSelectedVisible() {
                const mi = win.selectedMonIdx;
                if (mi < 0 || mi >= monitorRepeater.count) return;
                const monCol = monitorRepeater.itemAt(mi);
                if (!monCol) return;
                if (monitorFlickable.contentWidth > monitorFlickable.width) {
                    const leftX = monCol.x;
                    const rightX = monCol.x + monCol.width;
                    if (leftX < monitorFlickable.contentX)
                        monitorFlickable.contentX = Math.max(0, leftX);
                    else if (rightX > monitorFlickable.contentX + monitorFlickable.width)
                        monitorFlickable.contentX = Math.min(monitorFlickable.contentWidth - monitorFlickable.width, rightX - monitorFlickable.width);
                }
                if (monCol.wsListItem)
                    monCol.wsListItem.positionViewAtIndex(win.selectedWsRowIdx, ListView.Contain);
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

                const pFlick = slideContainer.mapToItem(monitorFlickable, win.dragX, win.dragY);
                if (pFlick.x < 0 || pFlick.x > monitorFlickable.width || pFlick.y < 0 || pFlick.y > monitorFlickable.height) {
                    win.clearDropTarget();
                    return;
                }

                let targetMonCol = null;
                for (let mi = 0; mi < monitorRepeater.count; mi++) {
                    const col = monitorRepeater.itemAt(mi);
                    if (!col) continue;
                    const pMon = slideContainer.mapToItem(col, win.dragX, win.dragY);
                    if (pMon.x >= 0 && pMon.x <= col.width && pMon.y >= 0 && pMon.y <= col.height) {
                        targetMonCol = col;
                        break;
                    }
                }
                if (!targetMonCol) {
                    win.clearDropTarget();
                    return;
                }

                // Dropping on a monitor's header targets that monitor's active workspace.
                if (win.hasMultiMonitor && targetMonCol.headerItem && targetMonCol.headerItem.visible) {
                    const pHdr = slideContainer.mapToItem(targetMonCol.headerItem, win.dragX, win.dragY);
                    if (pHdr.x >= 0 && pHdr.x <= targetMonCol.headerItem.width && pHdr.y >= 0 && pHdr.y <= targetMonCol.headerItem.height) {
                        win.clearDropTarget();
                        if (targetMonCol.activeWsId > 0 && (targetMonCol.monId !== win.dragSrcMonId || targetMonCol.activeWsId !== win.dragSrcWsId)) {
                            win.dropMode = "monitor";
                            win.dropMonId = targetMonCol.monId;
                            win.dropMonName = targetMonCol.monName;
                            win.dropWsId = targetMonCol.activeWsId;
                            win.dropIsNew = false;
                        }
                        return;
                    }
                }

                const wsList = targetMonCol.wsListItem;
                if (!wsList) {
                    win.clearDropTarget();
                    return;
                }

                const pWs = slideContainer.mapToItem(wsList, win.dragX, win.dragY);
                if (pWs.x < 0 || pWs.x > wsList.width || pWs.y < 0 || pWs.y > wsList.height) {
                    win.clearDropTarget();
                    return;
                }

                const pWsContent = slideContainer.mapToItem(wsList.contentItem, win.dragX, win.dragY);
                const rowItem = wsList.itemAt(pWsContent.x, pWsContent.y);
                if (!rowItem || !rowItem.wsCardItem) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
                    return;
                }
                const pCard = slideContainer.mapToItem(rowItem.wsCardItem, win.dragX, win.dragY);
                if (pCard.x < 0 || pCard.x > rowItem.wsCardItem.width || pCard.y < 0 || pCard.y > rowItem.wsCardItem.height) {
                    win.clearDropTarget();
                    win.hoveredWsList = wsList;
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
                    let moved = false;
                    if (monitorFlickable.contentWidth > monitorFlickable.width) {
                        const pFlick = slideContainer.mapToItem(monitorFlickable, win.dragX, win.dragY);
                        const maxMonX = monitorFlickable.contentWidth - monitorFlickable.width;
                        if (pFlick.y >= 0 && pFlick.y <= monitorFlickable.height) {
                            if (pFlick.x >= 0 && pFlick.x < 48 && monitorFlickable.contentX > 0) {
                                monitorFlickable.contentX = Math.max(0, monitorFlickable.contentX - Math.max(4, Math.round((48 - pFlick.x) * 0.28)));
                                moved = true;
                            } else if (pFlick.x > monitorFlickable.width - 48 && pFlick.x <= monitorFlickable.width && monitorFlickable.contentX < maxMonX) {
                                monitorFlickable.contentX = Math.min(maxMonX, monitorFlickable.contentX + Math.max(4, Math.round((pFlick.x - (monitorFlickable.width - 48)) * 0.28)));
                                moved = true;
                            }
                        }
                    }
                    const wsList = win.hoveredWsList;
                    if (wsList && wsList.contentHeight > wsList.height) {
                        const pWs = slideContainer.mapToItem(wsList, win.dragX, win.dragY);
                        if (pWs.x >= 0 && pWs.x <= wsList.width) {
                            const maxY = wsList.contentHeight - wsList.height;
                            if (pWs.y >= 0 && pWs.y < 54 && wsList.contentY > 0) {
                                wsList.contentY = Math.max(0, wsList.contentY - Math.max(3, Math.round((54 - pWs.y) * 0.25)));
                                moved = true;
                            } else if (pWs.y > wsList.height - 54 && pWs.y <= wsList.height && wsList.contentY < maxY) {
                                wsList.contentY = Math.min(maxY, wsList.contentY + Math.max(3, Math.round((pWs.y - (wsList.height - 54)) * 0.25)));
                                moved = true;
                            }
                        }
                    }
                    const strip = win.hoveredColStrip;
                    if (strip && strip.contentWidth > strip.width) {
                        const pStrip = slideContainer.mapToItem(strip, win.dragX, win.dragY);
                        const maxX = strip.contentWidth - strip.width;
                        if (pStrip.x >= 0 && pStrip.x < 48 && strip.contentX > 0) {
                            strip.contentX = Math.max(0, strip.contentX - Math.max(3, Math.round((48 - pStrip.x) * 0.25)));
                            moved = true;
                        } else if (pStrip.x > strip.width - 48 && pStrip.x <= strip.width && strip.contentX < maxX) {
                            strip.contentX = Math.min(maxX, strip.contentX + Math.max(3, Math.round((pStrip.x - (strip.width - 48)) * 0.25)));
                            moved = true;
                        }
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
                        xScale: 0.94 + 0.06 * root.animProgress
                        yScale: 0.94 + 0.06 * root.animProgress
                    },
                    Translate {
                        y: (1.0 - root.animProgress) * 160
                    }
                ]

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: Theme.barHeight + Theme.spaceM
                    anchors.bottomMargin: Theme.spaceL
                    anchors.leftMargin: win.hasMultiMonitor ? Theme.spaceM : Theme.spaceXl
                    anchors.rightMargin: win.hasMultiMonitor ? Theme.spaceM : Theme.spaceXl
                    spacing: win.hasMultiMonitor ? Theme.spaceS : Theme.spaceM

                    // Search pill
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: Math.min(540, parent.width)
                        implicitHeight: 42
                        radius: 21
                        color: Theme.overviewBg
                        border.width: searchInput.activeFocus ? 2 : 1
                        border.color: searchInput.activeFocus ? Theme.accent : Theme.panelBorder

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.spaceS
                            anchors.rightMargin: Theme.spaceS
                            spacing: Theme.spaceXs

                            Icon { icon: "search"; size: 20; color: Theme.textDim }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                color: Theme.text
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.accentText
                                clip: true
                                onTextChanged: {
                                    win.query = text;
                                    win.selectedWinIdx = 0;
                                }

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        if (win.isDragging) win.clearDragState();
                                        else win.close();
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        win.activateCurrentSelection();
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) {
                                        win.moveWorkspaceSelection(1);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) {
                                        win.moveWorkspaceSelection(-1);
                                        event.accepted = true;
                                    } else if ((event.modifiers & (Qt.AltModifier | Qt.ControlModifier)) && event.key === Qt.Key_Right) {
                                        win.moveMonitorSelection(1);
                                        event.accepted = true;
                                    } else if ((event.modifiers & (Qt.AltModifier | Qt.ControlModifier)) && event.key === Qt.Key_Left) {
                                        win.moveMonitorSelection(-1);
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
                                    text: win.hasMultiMonitor
                                        ? "Search across monitors (Drag across monitors/ws, ↑/↓ ws, Alt+←/→ mon)..."
                                        : "Search windows (Drag to move/reorder, Enter switch, ↑/↓ ws, ←/→ win)..."
                                    color: Theme.textDim
                                    elide: Text.ElideRight
                                }
                            }

                            IconButton {
                                visible: searchInput.text !== ""
                                icon: "close"
                                implicitWidth: 26
                                implicitHeight: 26
                                iconSize: 16
                                onClicked: searchInput.text = ""
                            }
                        }
                    }

                    // Empty search state
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: win.monitorModels.length === 0

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: Theme.spaceS

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                icon: "search_off"
                                size: 48
                                color: Theme.textDim
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No windows matching \"" + win.query + "\""
                                font.pixelSize: Theme.fontSizeLarge
                                color: Theme.textDim
                            }
                        }
                    }

                    // Monitor columns (single centered column on 1 monitor; side-by-side columns on 2+ monitors)
                    Flickable {
                        id: monitorFlickable
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: win.monitorModels.length > 0
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: Math.max(width, monitorRow.implicitWidth)
                        contentHeight: height

                        readonly property int monCount: Math.max(1, win.monitorModels.length)
                        readonly property int colGap: monCount > 1 ? (width < 1500 ? Theme.spaceS : Theme.spaceM) : 0
                        readonly property real minColW: 480
                        readonly property real colWidth: monCount === 1
                            ? width
                            : Math.max(minColW, Math.floor((width - (monCount - 1) * colGap) / monCount))

                        Row {
                            id: monitorRow
                            height: monitorFlickable.height
                            spacing: monitorFlickable.colGap

                            Repeater {
                                id: monitorRepeater
                                model: win.monitorModels

                                delegate: Item {
                                    id: monColItem
                                    required property var modelData
                                    required property int index

                                    width: monitorFlickable.colWidth
                                    height: monitorRow.height

                                    readonly property int monId: modelData.monId
                                    readonly property string monName: modelData.name
                                    readonly property int activeWsId: modelData.activeWsId
                                    readonly property real logicalW: modelData.logicalW
                                    readonly property real logicalH: modelData.logicalH
                                    readonly property bool isSelectedMonitor: win.selectedMonId === monId
                                    readonly property bool isDropTargetHeader: win.isDragging && win.dropMode === "monitor" && win.dropMonId === monId

                                    readonly property alias headerItem: monHeader
                                    readonly property alias wsListItem: wsList

                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: Theme.spaceS

                                        // Monitor header pill (shown when 2+ monitors are active; doubles as a drop target)
                                        Rectangle {
                                            id: monHeader
                                            visible: win.hasMultiMonitor
                                            Layout.fillWidth: true
                                            implicitHeight: 42
                                            radius: Theme.radiusM
                                            color: monColItem.isDropTargetHeader ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.22))
                                                 : (monHeaderHover.containsMouse && !win.isDragging ? Qt.tint(Theme.overviewBg, Theme.componentHover)
                                                 : (monColItem.isSelectedMonitor ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.08)) : Theme.overviewBg))
                                            border.width: monColItem.isDropTargetHeader ? 2 : 1
                                            border.color: monColItem.isDropTargetHeader ? Theme.accent
                                                        : (monColItem.isSelectedMonitor ? Theme.alpha(Theme.accent, 0.55)
                                                        : (monColItem.modelData.focused ? Theme.alpha(Theme.accent, 0.35) : Theme.panelBorder))

                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                            MouseArea {
                                                id: monHeaderHover
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onEntered: {
                                                    if (!win.isDragging && win.selectedMonId !== monColItem.monId) {
                                                        win.selectedMonId = monColItem.monId;
                                                        if (monColItem.modelData.workspaces.length > 0) {
                                                            win.selectedWsId = monColItem.modelData.workspaces[0].wsId;
                                                            win.selectedIsNew = monColItem.modelData.workspaces[0].isNew;
                                                            win.selectedWinIdx = 0;
                                                        }
                                                    }
                                                }
                                                onClicked: if (!win.isDragging) win.switchToMonitor(monColItem.monName)
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: Theme.spaceS
                                                anchors.rightMargin: Theme.spaceS
                                                spacing: Theme.spaceXs

                                                Icon {
                                                    icon: monColItem.modelData.icon
                                                    size: 18
                                                    color: (monColItem.isDropTargetHeader || monColItem.modelData.focused) ? Theme.accent : Theme.textDim
                                                }

                                                StyledText {
                                                    visible: !monColItem.isDropTargetHeader
                                                    text: monColItem.monName
                                                    font.pixelSize: Theme.fontSize
                                                    font.weight: Font.DemiBold
                                                    color: Theme.textStrong
                                                }

                                                StyledText {
                                                    visible: !monColItem.isDropTargetHeader && monColItem.modelData.subtitle !== ""
                                                    Layout.fillWidth: true
                                                    text: monColItem.modelData.subtitle
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    color: Theme.textDim
                                                    elide: Text.ElideRight
                                                }

                                                Item {
                                                    visible: !monColItem.isDropTargetHeader && monColItem.modelData.subtitle === ""
                                                    Layout.fillWidth: true
                                                }

                                                StyledText {
                                                    visible: monColItem.isDropTargetHeader
                                                    Layout.fillWidth: true
                                                    text: "Drop to move to " + monColItem.monName + " (WS " + monColItem.activeWsId + ")"
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    font.weight: Font.DemiBold
                                                    color: Theme.accent
                                                    elide: Text.ElideRight
                                                }

                                                Rectangle {
                                                    visible: monColItem.modelData.focused && !monColItem.isDropTargetHeader
                                                    implicitWidth: focusedLbl.implicitWidth + 14
                                                    implicitHeight: 20
                                                    radius: 10
                                                    color: Theme.alpha(Theme.accent, 0.18)
                                                    border.width: 1
                                                    border.color: Theme.alpha(Theme.accent, 0.5)

                                                    StyledText {
                                                        id: focusedLbl
                                                        anchors.centerIn: parent
                                                        text: "Focused"
                                                        font.pixelSize: Theme.fontSizeSmall - 2
                                                        font.weight: Font.DemiBold
                                                        color: Theme.accent
                                                    }
                                                }

                                                StyledText {
                                                    visible: !monColItem.isDropTargetHeader
                                                    text: monColItem.modelData.wsCount + " ws · " + monColItem.modelData.totalWins + (monColItem.modelData.totalWins === 1 ? " win" : " wins")
                                                    font.pixelSize: Theme.fontSizeSmall - 1
                                                    color: Theme.textDim
                                                }
                                            }
                                        }

                                        // Vertical stack of workspace strips for this monitor
                                        ListView {
                                            id: wsList
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            orientation: ListView.Vertical
                                            spacing: win.hasMultiMonitor ? Theme.spaceS : Theme.spaceM
                                            clip: true
                                            cacheBuffer: 6000
                                            boundsBehavior: Flickable.StopAtBounds
                                            model: monColItem.modelData.workspaces

                                            readonly property int rowHeight: win.hasMultiMonitor
                                                ? Math.max(176, Math.min(256, Math.floor((height - 2 * Theme.spaceS) / 2.65)))
                                                : Math.max(196, Math.min(280, Math.floor((height - 2 * Theme.spaceM) / 2.55)))

                                            delegate: Item {
                                                id: wsRowItem
                                                required property var modelData
                                                required property int index

                                                width: wsList.width
                                                height: wsRowItem.modelData.isNew && win.query.trim() === ""
                                                    ? Math.min(win.hasMultiMonitor ? 92 : 116, wsList.rowHeight)
                                                    : wsList.rowHeight
                                                ListView.delayRemove: win.isDragging && win.dragSrcMonId === monColItem.monId && win.dragSrcWsId === wsRowItem.wsId

                                                readonly property int wsId: modelData.wsId
                                                readonly property bool isNew: modelData.isNew
                                                readonly property bool isFocusedHypr: !isNew && (Hyprland.focusedWorkspace?.id ?? 0) === wsId
                                                readonly property bool isMonActive: !isNew && monColItem.activeWsId === wsId
                                                readonly property bool isSelected: win.selectedMonId === monColItem.monId && win.selectedWsId === wsId && win.selectedIsNew === isNew
                                                readonly property bool isDropTargetRow: win.isDragging
                                                    && win.dropMode !== "monitor"
                                                    && win.dropMonId === monColItem.monId
                                                    && win.dropWsId === wsId
                                                    && win.dropIsNew === isNew

                                                readonly property alias wsCardItem: wsCard
                                                readonly property alias colStripItem: colStrip
                                                readonly property alias colRowItem: colRow
                                                readonly property alias colRepeaterItem: colRepeater

                                                Rectangle {
                                                    id: wsCard
                                                    width: win.hasMultiMonitor ? parent.width : Math.min(parent.width, 1360)
                                                    height: parent.height
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    radius: win.hasMultiMonitor ? Theme.radiusM + 4 : Theme.radiusL
                                                    color: (wsRowItem.isDropTargetRow && win.dropMode === "workspace") ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.18))
                                                         : (wsRowItem.isDropTargetRow ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.14))
                                                         : (wsRowItem.isSelected ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.12))
                                                         : (wsRowItem.isFocusedHypr ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.06))
                                                         : (wsRowItem.isMonActive ? Qt.tint(Theme.overviewBg, Theme.alpha(Theme.accent, 0.04))
                                                         : (wsBgHover.containsMouse ? Qt.tint(Theme.overviewBg, Theme.componentHover) : Theme.overviewBg)))))
                                                    border.width: (wsRowItem.isDropTargetRow || wsRowItem.isSelected) ? 2 : 1
                                                    border.color: (wsRowItem.isDropTargetRow || wsRowItem.isSelected) ? Theme.accent
                                                                : (wsRowItem.isFocusedHypr ? Theme.alpha(Theme.accent, 0.48)
                                                                : (wsRowItem.isMonActive ? Theme.alpha(Theme.accent, 0.30) : Theme.panelBorder))

                                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                                    MouseArea {
                                                        id: wsBgHover
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onEntered: {
                                                            if (!win.isDragging) {
                                                                win.selectedMonId = monColItem.monId;
                                                                win.selectedWsId = wsRowItem.wsId;
                                                                win.selectedIsNew = wsRowItem.isNew;
                                                            }
                                                        }
                                                        onClicked: if (!win.isDragging) win.switchToWorkspace(wsRowItem.wsId, monColItem.monName, wsRowItem.isNew)
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: win.hasMultiMonitor ? Theme.spaceXs : Theme.spaceS
                                                        spacing: win.hasMultiMonitor ? Theme.spaceXs : Theme.spaceS

                                                        // Left workspace badge rail
                                                        ColumnLayout {
                                                            Layout.preferredWidth: win.hasMultiMonitor ? 44 : 52
                                                            Layout.alignment: Qt.AlignVCenter
                                                            spacing: 6

                                                            Rectangle {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                width: 30
                                                                height: 30
                                                                radius: 15
                                                                color: wsRowItem.isFocusedHypr ? Theme.accent
                                                                     : (wsRowItem.isMonActive ? Theme.alpha(Theme.accent, 0.22)
                                                                     : (wsRowItem.isSelected ? Theme.primaryComponent : Theme.component))
                                                                border.width: (wsRowItem.isSelected || wsRowItem.isMonActive) && !wsRowItem.isFocusedHypr ? 1 : 0
                                                                border.color: Theme.accent

                                                                Icon {
                                                                    anchors.centerIn: parent
                                                                    visible: wsRowItem.isNew
                                                                    icon: "add"
                                                                    size: 18
                                                                    color: Theme.accent
                                                                }
                                                                StyledText {
                                                                    anchors.centerIn: parent
                                                                    visible: !wsRowItem.isNew
                                                                    text: String(wsRowItem.wsId)
                                                                    font.pixelSize: Theme.fontSizeSmall
                                                                    font.weight: Font.Bold
                                                                    color: wsRowItem.isFocusedHypr ? Theme.accentText
                                                                         : (wsRowItem.isMonActive ? Theme.accent : Theme.text)
                                                                }
                                                            }

                                                            StyledText {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                text: wsRowItem.isNew ? "New" : (wsRowItem.modelData.flatWindows.length + (wsRowItem.modelData.flatWindows.length === 1 ? " win" : " wins"))
                                                                font.pixelSize: Theme.fontSizeSmall - 1
                                                                color: Theme.textDim
                                                            }
                                                        }

                                                        // Vertical separator
                                                        Rectangle {
                                                            Layout.fillHeight: true
                                                            Layout.topMargin: 4
                                                            Layout.bottomMargin: 4
                                                            width: 1
                                                            color: Theme.panelBorder
                                                        }

                                                        // Horizontal scrolling strip of window columns
                                                        Flickable {
                                                            id: colStrip
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            clip: true
                                                            boundsBehavior: Flickable.StopAtBounds
                                                            contentWidth: Math.max(width, colRow.implicitWidth)
                                                            contentHeight: height

                                                            readonly property int basePreviewW: Math.max(
                                                                win.hasMultiMonitor ? 170 : 200,
                                                                Math.round(height * (monColItem.logicalW / Math.max(1, monColItem.logicalH)))
                                                            )

                                                            // Empty workspace / New workspace state
                                                            RowLayout {
                                                                anchors.centerIn: parent
                                                                width: Math.min(implicitWidth, colStrip.width - 16)
                                                                visible: wsRowItem.modelData.columns.length === 0
                                                                spacing: Theme.spaceXs

                                                                Icon {
                                                                    icon: wsRowItem.isNew ? "add_circle" : "desktop_windows"
                                                                    size: 22
                                                                    color: (wsRowItem.isNew || (wsRowItem.isDropTargetRow && win.dropMode === "workspace")) ? Theme.accent : Theme.textDim
                                                                }
                                                                StyledText {
                                                                    Layout.fillWidth: true
                                                                    elide: Text.ElideRight
                                                                    text: (wsRowItem.isDropTargetRow && win.dropMode === "workspace")
                                                                        ? ((win.hasMultiMonitor && win.dragSrcMonId !== monColItem.monId)
                                                                            ? ("Drop to move to " + monColItem.monName + " · WS " + wsRowItem.wsId)
                                                                            : ("Drop to move to workspace " + wsRowItem.wsId))
                                                                        : (wsRowItem.isNew
                                                                            ? (win.hasMultiMonitor
                                                                                ? ("New workspace " + wsRowItem.wsId + " on " + monColItem.monName)
                                                                                : ("New workspace " + wsRowItem.wsId + " — click, drop, or press Enter"))
                                                                            : (win.hasMultiMonitor
                                                                                ? "Empty workspace — click or drop"
                                                                                : "Empty workspace — click, drop, or press Enter"))
                                                                    color: (wsRowItem.isDropTargetRow && win.dropMode === "workspace") ? Theme.accent : Theme.textDim
                                                                }
                                                            }

                                                            Row {
                                                                id: colRow
                                                                x: implicitWidth < colStrip.width ? Math.round((colStrip.width - implicitWidth) / 2) : 0
                                                                height: colStrip.height
                                                                spacing: win.hasMultiMonitor ? Theme.spaceXs : Theme.spaceS
                                                                visible: wsRowItem.modelData.columns.length > 0

                                                                Repeater {
                                                                    id: colRepeater
                                                                    model: wsRowItem.modelData.columns

                                                                    delegate: Item {
                                                                        id: colItem
                                                                        required property var modelData
                                                                        readonly property int minColW: win.hasMultiMonitor ? 150 : 180
                                                                        readonly property int maxColW: win.hasMultiMonitor
                                                                            ? Math.max(180, Math.min(440, Math.floor(colStrip.width - 12)))
                                                                            : 480
                                                                        width: Math.max(minColW, Math.min(maxColW, Math.round(colStrip.basePreviewW * modelData.colWidthRatio)))
                                                                        height: colStrip.height

                                                                        readonly property alias winRepeaterItem: winRepeater

                                                                        ColumnLayout {
                                                                            anchors.fill: parent
                                                                            spacing: Theme.spaceXxs

                                                                            Repeater {
                                                                                id: winRepeater
                                                                                model: colItem.modelData.windows

                                                                                delegate: Rectangle {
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
                                                                                    radius: Theme.radiusM
                                                                                    opacity: isDraggedCard ? 0.32 : 1.0
                                                                                    color: isSwapTarget ? Theme.alpha(Theme.accent, 0.18)
                                                                                         : (isWinSelected ? Theme.alpha(Theme.secondary, 0.94) : Theme.alpha(Theme.bg, 0.92))
                                                                                    border.width: (isSwapTarget || isWinSelected) ? 2 : 1
                                                                                    border.color: (isSwapTarget || isWinSelected) ? Theme.accent
                                                                                                : (winHover.containsMouse && !win.isDragging ? Theme.alpha(Theme.text, 0.42) : Theme.panelBorder)

                                                                                    Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
                                                                                    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                                                                                    onIsWinSelectedChanged: {
                                                                                        if (isWinSelected && colStrip.contentWidth > colStrip.width) {
                                                                                            const p = winCard.mapToItem(colStrip.contentItem, 0, 0);
                                                                                            if (p.x < colStrip.contentX)
                                                                                                colStrip.contentX = Math.max(0, p.x);
                                                                                            else if (p.x + winCard.width > colStrip.contentX + colStrip.width)
                                                                                                colStrip.contentX = Math.min(colStrip.contentWidth - colStrip.width, p.x + winCard.width - colStrip.width);
                                                                                        }
                                                                                    }

                                                                                    MouseArea {
                                                                                        id: winHover
                                                                                        anchors.fill: parent
                                                                                        hoverEnabled: true
                                                                                        preventStealing: true
                                                                                        cursorShape: win.isDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                                                                        onEntered: {
                                                                                            if (!win.isDragging) {
                                                                                                win.selectedMonId = monColItem.monId;
                                                                                                win.selectedWsId = wsRowItem.wsId;
                                                                                                win.selectedIsNew = wsRowItem.isNew;
                                                                                                win.selectedWinIdx = winCard.flatIndex;
                                                                                            }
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
                                                                                                winCard.width, winCard.height,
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

                                                                                    ColumnLayout {
                                                                                        anchors.fill: parent
                                                                                        anchors.margins: 6
                                                                                        spacing: 4

                                                                                        ClippingRectangle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.fillHeight: true
                                                                                            radius: Theme.radiusS
                                                                                            color: Theme.bg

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
                                                                                                color: Theme.textDim
                                                                                            }
                                                                                        }

                                                                                        // Compact window footer
                                                                                        RowLayout {
                                                                                            Layout.fillWidth: true
                                                                                            implicitHeight: 24
                                                                                            spacing: 6

                                                                                            Image {
                                                                                                visible: winCard.iconSource !== ""
                                                                                                source: winCard.iconSource
                                                                                                Layout.preferredWidth: 16
                                                                                                Layout.preferredHeight: 16
                                                                                                sourceSize.width: 32
                                                                                                sourceSize.height: 32
                                                                                                asynchronous: true
                                                                                            }

                                                                                            Icon {
                                                                                                visible: winCard.iconSource === ""
                                                                                                icon: "web_asset"
                                                                                                size: 16
                                                                                                color: Theme.accent
                                                                                            }

                                                                                            StyledText {
                                                                                                Layout.fillWidth: true
                                                                                                text: winCard.toplevel?.title || win.appNameFor(winCard.toplevel)
                                                                                                font.pixelSize: Theme.fontSizeSmall
                                                                                                font.weight: winCard.isWinSelected ? Font.DemiBold : Font.Normal
                                                                                                elide: Text.ElideRight
                                                                                            }

                                                                                            IconButton {
                                                                                                visible: winCard.controlsVisible
                                                                                                icon: "keyboard_arrow_up"
                                                                                                implicitWidth: 22
                                                                                                implicitHeight: 22
                                                                                                iconSize: 15
                                                                                                enabled: winCard.prevWsEntry !== null && !winCard.prevWsEntry.isNew
                                                                                                onClicked: {
                                                                                                    if (winCard.addr && winCard.prevWsEntry && !winCard.prevWsEntry.isNew) {
                                                                                                        Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, winCard.prevWsEntry.wsId, -1, "", monColItem.monName, false);
                                                                                                    }
                                                                                                }
                                                                                            }

                                                                                            IconButton {
                                                                                                visible: winCard.controlsVisible
                                                                                                icon: "keyboard_arrow_down"
                                                                                                implicitWidth: 22
                                                                                                implicitHeight: 22
                                                                                                iconSize: 15
                                                                                                enabled: winCard.nextWsEntry !== null || win.query.trim() !== ""
                                                                                                onClicked: {
                                                                                                    if (!winCard.addr) return;
                                                                                                    if (winCard.nextWsEntry) {
                                                                                                        Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, winCard.nextWsEntry.wsId, -1, "", monColItem.monName, winCard.nextWsEntry.isNew);
                                                                                                    } else {
                                                                                                        Hypr.placeWindowInOverview(winCard.addr, wsRowItem.wsId, win.nextNewWsId, -1, "", monColItem.monName, true);
                                                                                                    }
                                                                                                }
                                                                                            }

                                                                                            IconButton {
                                                                                                visible: winCard.controlsVisible
                                                                                                icon: "close"
                                                                                                implicitWidth: 22
                                                                                                implicitHeight: 22
                                                                                                iconSize: 15
                                                                                                onClicked: {
                                                                                                    if (winCard.toplevel?.wayland) winCard.toplevel.wayland.close();
                                                                                                    else if (winCard.addr) Hypr.closeWindow(winCard.addr);
                                                                                                    searchInput.forceActiveFocus();
                                                                                                }
                                                                                            }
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

                                                            // Vertical insertion bar between columns (visible across workspaces & monitors too).
                                                            Rectangle {
                                                                visible: win.isDragging
                                                                         && win.dropMode === "column"
                                                                         && win.dropMonId === monColItem.monId
                                                                         && win.dropWsId === wsRowItem.wsId
                                                                z: 10
                                                                x: Math.max(0, Math.min(colStrip.contentWidth - width, colRow.x + win.dropBarX - width / 2))
                                                                y: 6
                                                                width: 4
                                                                height: colStrip.height - 12
                                                                radius: 2
                                                                color: Theme.accent
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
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
                    radius: Theme.radiusM
                    color: Theme.alpha(Theme.primary, 0.96)
                    border.width: 2
                    border.color: Theme.accent
                    opacity: 0.95
                    scale: 1.03

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 4

                        ClippingRectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusS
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

                            Rectangle {
                                visible: win.dragTargetBadge !== ""
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 6
                                implicitWidth: ghostBadgeLbl.implicitWidth + 14
                                implicitHeight: 22
                                radius: 11
                                color: Theme.accent

                                StyledText {
                                    id: ghostBadgeLbl
                                    anchors.centerIn: parent
                                    text: win.dragTargetBadge
                                    font.pixelSize: Theme.fontSizeSmall - 1
                                    font.weight: Font.Bold
                                    color: Theme.accentText
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            implicitHeight: 20
                            spacing: 6

                            Image {
                                visible: win.dragIconSource !== ""
                                source: win.dragIconSource
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                sourceSize.width: 28
                                sourceSize.height: 28
                                asynchronous: true
                            }

                            Icon {
                                visible: win.dragIconSource === ""
                                icon: "web_asset"
                                size: 14
                                color: Theme.accent
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: win.dragTitle
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
