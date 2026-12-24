import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Interactive fullscreen screenshot overlay.
// Freezes all monitors at native DPI, supports Rectangle / Window / Screen selection
// with 8 resize handles and drag-to-move so any selection can be post-adjusted freely.
Scope {
    id: root

    Variants {
        model: Snip.active ? Quickshell.screens : []

        PanelWindow {
            id: win

            required property ShellScreen modelData
            screen: win.modelData

            readonly property string screenName: win.modelData?.name ?? ""
            readonly property bool isActiveScreen: Snip.activeScreen === win.screenName
            readonly property var monInfo: Snip.monitors[win.screenName] ?? null
            readonly property real dpr: (monInfo && monInfo.scale > 0) ? monInfo.scale : (win.modelData?.devicePixelRatio ?? 1)

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: -1
            color: "#000000"

            WlrLayershell.namespace: "hcs-screenshot"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: win.isActiveScreen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

            property var hoveredWindow: null

            Component.onCompleted: {
                if (win.isActiveScreen && Snip.mode === "window" && Snip.initialHoveredWindow)
                    win.hoveredWindow = Snip.initialHoveredWindow;
            }

            Connections {
                target: Snip
                function onModeChanged() {
                    if (Snip.mode !== "window") win.hoveredWindow = null;
                }
                function onActiveScreenChanged() {
                    if (!win.isActiveScreen) win.hoveredWindow = null;
                }
            }

            FocusScope {
                id: keyScope
                anchors.fill: parent
                focus: win.isActiveScreen

                Keys.onPressed: event => {
                    if (!Snip.active) return;
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    const commitWithHover = action => {
                        if (!Snip.hasSelection && Snip.mode === "window" && win.hoveredWindow) {
                            const hw = win.hoveredWindow;
                            Snip.setSelection(win.screenName, hw.x, hw.y, hw.w, hw.h, hw.title || hw.className);
                        }
                        if (Snip.hasSelection || Snip.mode === "output")
                            Snip.commit(action);
                    };
                    if (event.key === Qt.Key_Escape) {
                        Snip.cancel();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        commitWithHover(Snip.defaultAction);
                        event.accepted = true;
                    } else if (ctrl && event.key === Qt.Key_C) {
                        commitWithHover("copy");
                        event.accepted = true;
                    } else if (ctrl && event.key === Qt.Key_S) {
                        commitWithHover("save");
                        event.accepted = true;
                    } else if (ctrl && event.key === Qt.Key_E) {
                        commitWithHover("annotate");
                        event.accepted = true;
                    } else if (!ctrl && (event.key === Qt.Key_1 || event.key === Qt.Key_R)) {
                        Snip.setMode("region");
                        event.accepted = true;
                    } else if (!ctrl && (event.key === Qt.Key_2 || event.key === Qt.Key_W)) {
                        Snip.setMode("window");
                        event.accepted = true;
                    } else if (!ctrl && (event.key === Qt.Key_3 || event.key === Qt.Key_S)) {
                        Snip.setMode("output");
                        event.accepted = true;
                    }
                }

                // Frozen monitor frame rendered 1:1 at native DPI.
                Image {
                    anchors.fill: parent
                    source: Snip.sessionDir ? ("file://" + Snip.sessionDir + "/" + win.screenName + ".png") : ""
                    fillMode: Image.Stretch
                    cache: false
                    asynchronous: false
                    smooth: true
                }

                readonly property bool showSelection: win.isActiveScreen && Snip.hasSelection
                readonly property bool showHoverWin: !Snip.hasSelection && Snip.mode === "window" && win.hoveredWindow !== null
                readonly property bool hasCutout: showSelection || showHoverWin
                readonly property real cutX: showSelection ? Snip.selX : (showHoverWin ? win.hoveredWindow.x : 0)
                readonly property real cutY: showSelection ? Snip.selY : (showHoverWin ? win.hoveredWindow.y : 0)
                readonly property real cutW: showSelection ? Snip.selW : (showHoverWin ? win.hoveredWindow.w : 0)
                readonly property real cutH: showSelection ? Snip.selH : (showHoverWin ? win.hoveredWindow.h : 0)

                // Uniform dim when no selection/hover cutout is active.
                Rectangle {
                    anchors.fill: parent
                    visible: !keyScope.hasCutout
                    color: Qt.rgba(0, 0, 0, 0.5)
                }

                // 4-rectangle dim mask surrounding the active cutout.
                Item {
                    anchors.fill: parent
                    visible: keyScope.hasCutout

                    Rectangle {
                        x: 0; y: 0
                        width: parent.width
                        height: Math.max(0, keyScope.cutY)
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }
                    Rectangle {
                        x: 0; y: keyScope.cutY + keyScope.cutH
                        width: parent.width
                        height: Math.max(0, parent.height - (keyScope.cutY + keyScope.cutH))
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }
                    Rectangle {
                        x: 0; y: keyScope.cutY
                        width: Math.max(0, keyScope.cutX)
                        height: Math.max(0, keyScope.cutH)
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }
                    Rectangle {
                        x: keyScope.cutX + keyScope.cutW; y: keyScope.cutY
                        width: Math.max(0, parent.width - (keyScope.cutX + keyScope.cutW))
                        height: Math.max(0, keyScope.cutH)
                        color: Qt.rgba(0, 0, 0, 0.5)
                    }
                }

                // Crisp selection / hover outline.
                Rectangle {
                    visible: keyScope.hasCutout
                    x: keyScope.cutX
                    y: keyScope.cutY
                    width: keyScope.cutW
                    height: keyScope.cutH
                    color: "transparent"
                    border.color: keyScope.showSelection ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.7)
                    border.width: 1.5
                }

                // 8 resize handles when a selection is active on this monitor.
                Item {
                    visible: keyScope.showSelection
                    x: keyScope.cutX
                    y: keyScope.cutY
                    width: keyScope.cutW
                    height: keyScope.cutH

                    // Corner handles (4).
                    Repeater {
                        model: [
                            { hx: 0, hy: 0 },
                            { hx: 1, hy: 0 },
                            { hx: 0, hy: 1 },
                            { hx: 1, hy: 1 }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 10
                            height: 10
                            radius: 5
                            color: "#FFFFFF"
                            x: Math.round(modelData.hx * parent.width - width / 2)
                            y: Math.round(modelData.hy * parent.height - height / 2)
                        }
                    }

                    // Horizontal edge midpoint pills (top / bottom).
                    Repeater {
                        model: keyScope.cutW >= 44 ? [0, 1] : []
                        delegate: Rectangle {
                            required property int modelData
                            width: 24
                            height: 6
                            radius: 3
                            color: "#FFFFFF"
                            x: Math.round(parent.width / 2 - width / 2)
                            y: Math.round(modelData * parent.height - height / 2)
                        }
                    }

                    // Vertical edge midpoint pills (left / right).
                    Repeater {
                        model: keyScope.cutH >= 44 ? [0, 1] : []
                        delegate: Rectangle {
                            required property int modelData
                            width: 6
                            height: 24
                            radius: 3
                            color: "#FFFFFF"
                            x: Math.round(modelData * parent.width - width / 2)
                            y: Math.round(parent.height / 2 - height / 2)
                        }
                    }
                }

                // Dimension & label badge on active cutout.
                Rectangle {
                    id: dimBadge
                    visible: keyScope.hasCutout && keyScope.cutW >= 20 && keyScope.cutH >= 20
                    radius: 8
                    color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.85)
                    implicitWidth: dimText.implicitWidth + 16
                    implicitHeight: 24
                    x: Math.max(8, Math.min(parent.width - width - 8, keyScope.cutX))
                    y: keyScope.cutY >= height + 10
                        ? keyScope.cutY - height - 8
                        : Math.min(parent.height - height - 8, keyScope.cutY + 8)

                    readonly property string labelText: {
                        const dims = Math.round(keyScope.cutW * win.dpr) + " × " + Math.round(keyScope.cutH * win.dpr);
                        if (keyScope.showHoverWin && win.hoveredWindow) {
                            const t = win.hoveredWindow.title || win.hoveredWindow.className || "";
                            return t ? (t.length > 36 ? t.slice(0, 35) + "… · " : t + " · ") + dims : dims;
                        }
                        return dims;
                    }

                    StyledText {
                        id: dimText
                        anchors.centerIn: parent
                        text: dimBadge.labelText
                        font.pixelSize: 12
                        color: Theme.textDim
                        font.features: { "tnum": 1 }
                    }
                }

                // Fullscreen pointer canvas for hover, draw, move, and 8-handle resize.
                MouseArea {
                    id: canvasMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    property string dragKind: "none"   // "none" | "new" | "move" | "resize" | "win"
                    property string dragHandle: ""
                    property bool dragging: false
                    property real startX: 0
                    property real startY: 0
                    property real startW: 0
                    property real startH: 0
                    property real pressMouseX: 0
                    property real pressMouseY: 0
                    property var candidateWin: null

                    function hitTest(mx: real, my: real): string {
                        if (!win.isActiveScreen || !Snip.hasSelection) return "none";
                        const sx = Snip.selX, sy = Snip.selY, sw = Snip.selW, sh = Snip.selH;
                        const pad = 12;
                        const nearL = Math.abs(mx - sx) <= pad;
                        const nearR = Math.abs(mx - (sx + sw)) <= pad;
                        const nearT = Math.abs(my - sy) <= pad;
                        const nearB = Math.abs(my - (sy + sh)) <= pad;
                        const inX = mx >= sx - pad && mx <= sx + sw + pad;
                        const inY = my >= sy - pad && my <= sy + sh + pad;

                        if (nearL && nearT) return "tl";
                        if (nearR && nearT) return "tr";
                        if (nearL && nearB) return "bl";
                        if (nearR && nearB) return "br";
                        if (nearT && inX) return "t";
                        if (nearB && inX) return "b";
                        if (nearL && inY) return "l";
                        if (nearR && inY) return "r";
                        if (mx >= sx && mx <= sx + sw && my >= sy && my <= sy + sh) return "move";
                        return "none";
                    }

                    function cursorForHit(hit: string): int {
                        if (hit === "tl" || hit === "br") return Qt.SizeFDiagCursor;
                        if (hit === "tr" || hit === "bl") return Qt.SizeBDiagCursor;
                        if (hit === "t" || hit === "b") return Qt.SizeVerCursor;
                        if (hit === "l" || hit === "r") return Qt.SizeHorCursor;
                        if (hit === "move") {
                            const full = Snip.selW >= canvasMouse.width - 2 && Snip.selH >= canvasMouse.height - 2;
                            return full ? Qt.CrossCursor : Qt.SizeAllCursor;
                        }
                        if (Snip.mode === "window" && !Snip.hasSelection) return Qt.PointingHandCursor;
                        return Qt.CrossCursor;
                    }

                    cursorShape: {
                        if (dragKind === "resize") return cursorForHit(dragHandle);
                        if (dragKind === "move") return Qt.SizeAllCursor;
                        if (dragKind === "new") return Qt.CrossCursor;
                        return cursorForHit(hitTest(mouseX, mouseY));
                    }

                    onPressed: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            dragKind = "none";
                            dragHandle = "none";
                            dragging = false;
                            if (Snip.hasSelection) Snip.clearSelection();
                            else Snip.cancel();
                            return;
                        }

                        Snip.activeScreen = win.screenName;
                        pressMouseX = mouse.x;
                        pressMouseY = mouse.y;
                        dragging = false;

                        const hit = hitTest(mouse.x, mouse.y);
                        const isFull = Snip.hasSelection
                            && Snip.selW >= width - 2
                            && Snip.selH >= height - 2;

                        if (hit !== "none" && hit !== "move") {
                            dragKind = "resize";
                            dragHandle = hit;
                            startX = Snip.selX;
                            startY = Snip.selY;
                            startW = Snip.selW;
                            startH = Snip.selH;
                            dragging = true;
                            return;
                        }

                        if (hit === "move" && !isFull) {
                            dragKind = "move";
                            startX = Snip.selX;
                            startY = Snip.selY;
                            startW = Snip.selW;
                            startH = Snip.selH;
                            dragging = true;
                            return;
                        }

                        if (Snip.mode === "window") {
                            dragKind = "win";
                            candidateWin = Snip.windowAt(win.screenName, mouse.x, mouse.y);
                            return;
                        }

                        if (Snip.mode === "output") {
                            dragKind = "out";
                            return;
                        }

                        dragKind = "new";
                        Snip.clearSelection();
                    }

                    onPositionChanged: mouse => {
                        const mx = Math.max(0, Math.min(width, mouse.x));
                        const my = Math.max(0, Math.min(height, mouse.y));

                        if (!pressed) {
                            if (Snip.mode === "window" && !Snip.hasSelection) {
                                if (Snip.activeScreen !== win.screenName)
                                    Snip.activeScreen = win.screenName;
                                win.hoveredWindow = Snip.windowAt(win.screenName, mx, my);
                            }
                            return;
                        }

                        if (dragKind === "win" || dragKind === "out") {
                            if (Math.hypot(mx - pressMouseX, my - pressMouseY) >= 6) {
                                dragKind = "new";
                                Snip.mode = "region";
                                Snip.clearSelection();
                            } else {
                                return;
                            }
                        }

                        if (dragKind === "new") {
                            dragging = true;
                            const x0 = Math.min(pressMouseX, mx);
                            const y0 = Math.min(pressMouseY, my);
                            const w = Math.abs(mx - pressMouseX);
                            const h = Math.abs(my - pressMouseY);
                            Snip.setSelection(win.screenName, x0, y0, w, h, "");
                        } else if (dragKind === "move") {
                            const nx = Math.max(0, Math.min(width - startW, startX + (mx - pressMouseX)));
                            const ny = Math.max(0, Math.min(height - startH, startY + (my - pressMouseY)));
                            Snip.setSelection(win.screenName, nx, ny, startW, startH, Snip.selectedTitle);
                        } else if (dragKind === "resize") {
                            let l = startX;
                            let t = startY;
                            let r = startX + startW;
                            let b = startY + startH;
                            const minSz = 8;

                            if (dragHandle.indexOf("l") !== -1) l = Math.max(0, Math.min(r - minSz, mx));
                            if (dragHandle.indexOf("r") !== -1) r = Math.min(width, Math.max(l + minSz, mx));
                            if (dragHandle.indexOf("t") !== -1) t = Math.max(0, Math.min(b - minSz, my));
                            if (dragHandle.indexOf("b") !== -1) b = Math.min(height, Math.max(t + minSz, my));

                            if (Snip.mode === "output") Snip.mode = "region";
                            Snip.setSelection(win.screenName, l, t, r - l, b - t, "");
                        }
                    }

                    onReleased: mouse => {
                        if (mouse.button === Qt.RightButton) return;
                        if (dragKind === "win") {
                            const w = candidateWin || Snip.windowAt(win.screenName, mouse.x, mouse.y);
                            if (w) {
                                win.hoveredWindow = null;
                                Snip.setSelection(win.screenName, w.x, w.y, w.w, w.h, w.title || w.className);
                            } else if (Snip.hasSelection) {
                                Snip.clearSelection();
                            }
                        } else if (dragKind === "out") {
                            Snip.selectScreenFull(win.screenName);
                        }
                        dragKind = "none";
                        dragHandle = "";
                        dragging = false;
                        candidateWin = null;
                    }

                    onDoubleClicked: mouse => {
                        if (mouse.button !== Qt.LeftButton) return;
                        if (win.isActiveScreen && Snip.hasSelection) {
                            const sx = Snip.selX, sy = Snip.selY, sw = Snip.selW, sh = Snip.selH;
                            if (mouse.x >= sx && mouse.x <= sx + sw && mouse.y >= sy && mouse.y <= sy + sh)
                                Snip.commit(Snip.defaultAction);
                        }
                    }
                }

                // Floating 48px toolbar on the active monitor (moves to the top when the
                // selection covers the bottom edge).
                Rectangle {
                    id: toolbar
                    visible: win.isActiveScreen
                    radius: height / 2
                    // This layer is not blurred (it shows a frozen frame), so stay nearly opaque.
                    color: Theme.alpha(Theme.bg, Math.max(0.97, Theme.popupBg.a))
                    border.color: Theme.popupBorder
                    border.width: Theme.popupBorderWidth
                    implicitWidth: barRow.implicitWidth + 10
                    implicitHeight: 48

                    readonly property bool canCommit: Snip.hasSelection || Snip.mode === "output"
                    readonly property bool bottomBlocked: Snip.hasSelection
                        && !canvasMouse.dragging
                        && (Snip.selY + Snip.selH > parent.height - height - 32 - 12)
                        && (Snip.selY > height + 32 + 12)

                    x: Math.round((parent.width - width) / 2)
                    y: bottomBlocked ? 32 : (parent.height - height - 32)
                    Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    // Swallow clicks/hovers over the toolbar so the canvas behind doesn't react.
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                    }

                    RowLayout {
                        id: barRow
                        anchors.centerIn: parent
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "region", icon: "screenshot_region", label: "Region" },
                                { id: "window", icon: "select_window", label: "Window" },
                                { id: "output", icon: "fullscreen", label: "Screen" }
                            ]
                            delegate: ToolbarButton {
                                required property var modelData
                                icon: modelData.icon
                                label: modelData.label
                                selected: Snip.mode === modelData.id
                                onClicked: Snip.setMode(modelData.id)
                            }
                        }

                        Rectangle { implicitWidth: 1; implicitHeight: 22; Layout.leftMargin: 5; Layout.rightMargin: 5; color: Theme.popupBorder }

                        ToolbarButton {
                            icon: "save"
                            enabled: toolbar.canCommit
                            tooltip: "Save & copy (Ctrl+S)"
                            onClicked: Snip.commit("save")
                        }
                        ToolbarButton {
                            icon: "edit"
                            enabled: toolbar.canCommit
                            tooltip: "Annotate"
                            onClicked: Snip.commit("annotate")
                        }
                        ToolbarButton {
                            primary: true
                            icon: "content_copy"
                            label: "Copy"
                            enabled: toolbar.canCommit
                            tooltip: "Copy (Enter / Ctrl+C)"
                            onClicked: Snip.commit("copy")
                        }
                        ToolbarButton {
                            Layout.leftMargin: 2
                            icon: "close"
                            tooltip: "Cancel (Esc)"
                            onClicked: Snip.cancel()
                        }
                    }
                }
            }
        }
    }
}
