pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Open state of the quick settings panel, shared by the panel, the bar button and IPC.
// `asWindow = true` opens Quick Settings as a real Wayland FloatingWindow (from the Launcher).
Singleton {
    id: root

    property bool open: false
    property bool asWindow: false
    property string targetScreen: ""
    property double closedAt: 0

    onOpenChanged: if (!open) closedAt = Date.now()

    function _focusedScreen(): string {
        return Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
    }

    // A click on the bar button first closes the panel (click outside), then toggles:
    // ignore that toggle so the button closes the panel instead of reopening it.
    function toggle() {
        if (root.open) {
            root.close();
            return;
        }
        if (Date.now() - root.closedAt < 300) return;
        WidgetHistory.clear();
        Popups.closeModals("quicksettings");
        root.targetScreen = root._focusedScreen();
        root.asWindow = false;
        root.open = true;
    }

    function openFresh() {
        WidgetHistory.clear();
        Popups.closeModals("quicksettings");
        root.targetScreen = root._focusedScreen();
        root.asWindow = false;
        root.open = true;
    }

    function openWindow() {
        WidgetHistory.clear();
        Popups.closeModals("quicksettings");
        root.targetScreen = root._focusedScreen();
        root.asWindow = true;
        root.open = true;
    }

    function restore(screen: string, winMode: bool) {
        Popups.closeModals("quicksettings");
        root.targetScreen = screen || root._focusedScreen();
        root.asWindow = winMode;
        root.open = true;
    }

    function hide() {
        root.open = false;
    }

    function close() {
        WidgetHistory.clear();
        root.hide();
    }
}
