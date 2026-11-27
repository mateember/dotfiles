import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services

// Themed popup for a bar module.
// - Implemented as a lightweight Scope that lazily instantiates either a layer-shell
//   PanelWindow (dropdown below the bar button with HyprlandFocusGrab) or a Wayland
//   FloatingWindow (launched from Launcher `!`), along with `contentComponent`, ONLY
//   while the popup is open or fading out — zero hidden windows or scene trees at idle.
Scope {
    id: root

    required property Item anchorItem
    required property string name
    property Component contentComponent: null
    property int padding: Theme.spaceS
    property int contentWidth: Theme.popupWidth - 2 * padding
    // Take keyboard focus as soon as the dropdown opens so Escape and keyboard navigation
    // work immediately without clicking inside first. Clicking outside still closes via the focus grab.
    property bool grabKeyboard: true
    // Optional key handler (event) => void, called before the built-in Escape handling.
    property var keyHandler: null
    // Optional () => bool handler for intra-widget subpages/prompts; return true to consume Escape/Back.
    property var backHandler: null

    // Latched presentation state so closing popups fade out in place instead of jumping
    // horizontally or flashing between window/dropdown modes while fading out.
    property bool latchedAsWindow: false
    property bool latchedFromQs: false
    property bool latchedCanGoBack: false
    property int latchedLeft: Theme.panelMargin
    property bool allowHeightAnim: false
    property bool closing: false
    property Item _activeBg: null
    property Item activeContent: null

    readonly property var barWindow: anchorItem.QsWindow.window
    readonly property var screen: barWindow?.screen ?? null
    readonly property string popupId: name + "@" + (screen?.name ?? "")
    readonly property bool open: Popups.current === popupId
    readonly property bool effectiveAsWindow: open ? Popups.asWindow : latchedAsWindow
    readonly property bool openDropdown: open && !Popups.asWindow
    readonly property bool openAsWindow: open && Popups.asWindow
    readonly property bool shown: open || closing
    readonly property bool canGoBack: open ? WidgetHistory.canGoBack : (closing && latchedCanGoBack)

    function toggle() { Popups.toggle(popupId); }
    function back() {
        if (root.backHandler && root.backHandler()) {
            Qt.callLater(() => root.ensureFocus());
            return;
        }
        if (root.open) WidgetHistory.backFromPopup();
    }
    function close() { if (root.open) Popups.close(); }

    function hasFocusedDescendant(item: Item): bool {
        if (!item) return false;
        const kids = item.children;
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i];
            if (c.activeFocus || hasFocusedDescendant(c)) return true;
        }
        return false;
    }

    function blurFocusedDescendant(item: Item): void {
        if (!item) return;
        if (item.activeFocus) item.focus = false;
        const kids = item.children;
        for (let i = 0; i < kids.length; i++)
            blurFocusedDescendant(kids[i]);
    }

    function ensureFocus() {
        if (root.open && root._activeBg && !root._activeBg.activeFocus && !hasFocusedDescendant(root._activeBg))
            root._activeBg.forceActiveFocus();
    }

    // Horizontal position: centered under the button (or screen-centered if hidden), kept on screen.
    // Computed reactively from the RowLayout + Loader + BarButton x/width in Bar.qml so it is
    // always up-to-date before the popup maps on Wayland.
    readonly property int popupWidth: contentWidth + 2 * padding
    readonly property int maxDropdownHeight: Math.max(120, (screen?.height ?? 1000) - (Theme.panelMargin + Theme.barHeight + Theme.popupGap) - Theme.spaceL)
    readonly property real anchorCenter: {
        const loader = anchorItem?.parent;
        const row = loader?.parent;
        if (!anchorItem || !loader || !loader.visible)
            return (screen?.width ?? 1000) / 2;
        return Theme.panelMargin
             + (row?.x ?? 0)
             + loader.x
             + anchorItem.x
             + anchorItem.width / 2;
    }
    readonly property int liveLeft: (open ? Popups.fromQuickSettings : latchedFromQs)
        ? Math.max(Theme.panelMargin, (screen?.width ?? 0) - popupWidth - Theme.panelMargin)
        : Math.max(Theme.panelMargin, Math.min((screen?.width ?? 0) - popupWidth - Theme.panelMargin, Math.round(anchorCenter - popupWidth / 2)))

    onLiveLeftChanged: if (open) latchedLeft = liveLeft

    function handleOpenState(isOpen: bool) {
        if (isOpen) {
            closeTimer.stop();
            closing = false;
            latchedAsWindow = Popups.asWindow;
            latchedFromQs = Popups.fromQuickSettings;
            latchedCanGoBack = WidgetHistory.canGoBack;
            latchedLeft = liveLeft;
            allowHeightAnim = false;
            Qt.callLater(() => {
                root.ensureFocus();
                if (root.openDropdown) root.allowHeightAnim = true;
            });
        } else {
            // Release any focused TextInput before dropping keyboardFocus or unmapping
            // so Qt Wayland does not warn on QWaylandTextInputv3::disableSurface.
            blurFocusedDescendant(root._activeBg);
            allowHeightAnim = false;
            if (!latchedAsWindow) {
                closing = true;
                closeTimer.restart();
            } else {
                closing = false;
            }
        }
    }

    onOpenChanged: handleOpenState(open)
    Component.onCompleted: if (open) handleOpenState(true)

    Timer {
        id: closeTimer
        interval: Math.max(Theme.animFast, Theme.animNormal) + 30
        repeat: false
        onTriggered: root.closing = false
    }

    Connections {
        target: Popups
        function onAsWindowChanged() { if (root.open) root.latchedAsWindow = Popups.asWindow; }
        function onFromQuickSettingsChanged() {
            if (root.open) {
                root.latchedFromQs = Popups.fromQuickSettings;
                root.latchedLeft = root.liveLeft;
            }
        }
    }

    Connections {
        target: WidgetHistory
        function onCanGoBackChanged() { if (root.open) root.latchedCanGoBack = WidgetHistory.canGoBack; }
    }

    // Shared popup surface card rendered inside whichever lazy window is active.
    component PopupSurface: Rectangle {
        id: bg
        property bool windowMode: false
        property bool entered: false
        readonly property int bodyImplicitHeight: Math.ceil(body.implicitHeight) + 2 * root.padding

        x: 0
        y: 0
        width: parent ? parent.width : root.popupWidth
        height: windowMode
            ? (parent ? parent.height : Math.max(120, Math.min(bodyImplicitHeight, 740)))
            : Math.min(bodyImplicitHeight, root.maxDropdownHeight)
        Behavior on height {
            enabled: !bg.windowMode && root.allowHeightAnim
            NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
        }
        radius: windowMode ? 0 : Theme.radiusM
        color: root.name === "notifications" ? Theme.notificationsBg : Theme.widgetsBg
        border.color: Theme.popupBorder
        border.width: windowMode ? 0 : Theme.popupBorderWidth
        clip: true
        focus: true
        Keys.onPressed: e => { if (root.keyHandler) root.keyHandler(e); }
        Keys.onEscapePressed: root.back()

        opacity: (windowMode || (root.open && entered)) ? 1 : 0
        scale: (windowMode || (root.open && entered)) ? 1.0 : 0.97
        transformOrigin: Item.Top
        transform: Translate {
            y: (bg.windowMode || (root.open && bg.entered)) ? 0 : -8
            Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
        }
        Behavior on opacity { enabled: !bg.windowMode; NumberAnimation { duration: Theme.animFast } }
        Behavior on scale { enabled: !bg.windowMode; NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

        Component.onCompleted: {
            root._activeBg = bg;
            Qt.callLater(() => {
                bg.entered = true;
                root.ensureFocus();
                if (root.openDropdown) root.allowHeightAnim = true;
            });
        }
        Component.onDestruction: {
            if (root._activeBg === bg) root._activeBg = null;
            if (root.activeContent === contentLoader.item) root.activeContent = null;
        }

        ColumnLayout {
            id: body
            readonly property var popupRoot: root
            x: root.padding
            y: root.padding
            width: root.contentWidth
            spacing: Theme.spaceXs

            Loader {
                id: contentLoader
                Layout.fillWidth: true
                sourceComponent: root.contentComponent
                onItemChanged: root.activeContent = item
            }
        }
    }

    // Layer-shell dropdown below the bar button (instantiated only while open or fading out).
    LazyLoader {
        id: dropdownLoader
        active: !root.effectiveAsWindow && root.shown

        PanelWindow {
            id: dropWin
            screen: root.screen
            visible: true
            color: "transparent"

            anchors.top: true
            anchors.left: true
            margins.top: Theme.panelMargin + Theme.barHeight + Theme.popupGap
            margins.left: root.open ? root.liveLeft : root.latchedLeft
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            implicitWidth: root.popupWidth
            // Keep the layer surface at fixed max height so shrinking popup content does not
            // resize zwlr_layer_surface_v1 (which triggers a compositor ghost/blur flash on Hyprland).
            implicitHeight: root.maxDropdownHeight

            WlrLayershell.namespace: "hcs-popup"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: !root.openDropdown ? WlrKeyboardFocus.None
                : root.grabKeyboard ? WlrKeyboardFocus.Exclusive
                : WlrKeyboardFocus.OnDemand

            mask: root.shown ? bgMask : emptyMask
            Region { id: emptyMask }
            Region { id: bgMask; item: dropSurface }

            HyprlandFocusGrab {
                active: root.openDropdown
                windows: root.barWindow ? [dropWin, root.barWindow] : [dropWin]
                onCleared: if (root.openDropdown) root.close()
            }

            PopupSurface {
                id: dropSurface
                windowMode: false
            }
        }
    }

    // Real Wayland XDG window when launched from the Launcher (`!`).
    LazyLoader {
        id: floatLoader
        active: root.effectiveAsWindow && root.openAsWindow

        FloatingWindow {
            id: floatWin
            title: "HCS — " + root.name.charAt(0).toUpperCase() + root.name.slice(1)
            visible: true
            readonly property int targetW: root.popupWidth
            readonly property int targetH: Math.max(120, Math.min(floatSurface.bodyImplicitHeight, 740))
            implicitWidth: targetW
            implicitHeight: targetH
            minimumSize: Qt.size(targetW, targetH)
            maximumSize: Qt.size(targetW, targetH)
            color: "transparent"
            onVisibleChanged: if (visible) Qt.callLater(() => root.ensureFocus())
            onClosed: root.close()

            PopupSurface {
                id: floatSurface
                windowMode: true
            }
        }
    }
}
