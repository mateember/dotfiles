pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland

// Open state of the full-screen power menu (bar/PowerOverlay.qml), shared by the bar
// button, Quick Settings and IPC (`qs ipc call power toggle`).
Singleton {
    id: root

    property bool open: false
    property string targetScreen: ""

    function toggle() {
        if (root.open) root.close();
        else root.show();
    }

    function show() {
        WidgetHistory.clear();
        Popups.closeModals("");
        root.targetScreen = Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        root.open = true;
    }

    function close() { root.open = false; }
}
