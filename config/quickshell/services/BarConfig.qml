pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Persistent configuration for bar modules: which ones are enabled, their section
// ("left", "center", "right"), and their order within each section.
// Stored in Quickshell's state dir (bar-config.json) so changes survive restarts.
Singleton {
    id: root

    readonly property string stateFile: Quickshell.statePath("bar-config.json")

    readonly property var defaultItems: [
        // Left
        { id: "workspaces",    name: "Workspaces",           subtitle: "Workspace indicators on this monitor",     icon: "workspaces",          section: "left",   enabled: true },
        { id: "clipboard",     name: "Clipboard",            subtitle: "Clipboard history (cliphist)",             icon: "content_paste",       section: "left",   enabled: true },
        { id: "nightlight",    name: "Night Light",          subtitle: "Screen warmth control (hyprsunset)",       icon: "nightlight",          section: "left",   enabled: true },
        { id: "caffeine",      name: "Caffeine",             subtitle: "Keep screen awake",                        icon: "coffee",              section: "left",   enabled: true },
        { id: "stats",         name: "System Stats",         subtitle: "CPU load, temperature and RAM usage",      icon: "memory",              section: "left",   enabled: true },
        // Center
        { id: "weather",       name: "Weather",              subtitle: "Modular weather display, forecast and settings", icon: "partly_cloudy_day", section: "center", enabled: true },
        { id: "clock",         name: "Clock & Calendar",     subtitle: "Date, time and calendar events",           icon: "calendar_month",      section: "center", enabled: true },
        // Right
        { id: "recorder",      name: "Screen Recorder",      subtitle: "Active recording timer & stop pill",       icon: "videocam",            section: "right",  enabled: true },
        { id: "privacy",       name: "Privacy Indicator",    subtitle: "Active mic, camera & screen share alert",  icon: "shield",              section: "right",  enabled: true },
        { id: "storage",       name: "Removable Drives",     subtitle: "USB / SD automounter and safe eject",      icon: "usb",                 section: "right",  enabled: true },
        { id: "background",    name: "Background",           subtitle: "Folder slideshows, images, and live scenes", icon: "photo_library",     section: "right",  enabled: true },
        { id: "tray",          name: "System Tray",          subtitle: "Background app tray icons",                icon: "dock_to_bottom",      section: "right",  enabled: true },
        { id: "display",       name: "Display & Brightness", subtitle: "Brightness, keyboard light, screenshots",  icon: "desktop_windows",     section: "right",  enabled: true },
        { id: "layout",        name: "Tiling Layout",        subtitle: "Scrolling / dwindle layout switch",        icon: "view_column",         section: "right",  enabled: true },
        { id: "media",         name: "Media Player",         subtitle: "Now playing and MPRIS controls",           icon: "play_arrow",          section: "right",  enabled: true },
        { id: "volume",        name: "Volume",               subtitle: "Output, input and app volume mixer",       icon: "volume_up",           section: "right",  enabled: true },
        { id: "pods",          name: "AirPods",              subtitle: "AirPods battery, noise control and ear detection", icon: "earbuds",     section: "right",  enabled: true },
        { id: "bluetooth",     name: "Bluetooth",            subtitle: "Bluetooth toggle and device list",         icon: "bluetooth",           section: "right",  enabled: true },
        { id: "network",       name: "Network",              subtitle: "Wi-Fi, Ethernet and VPN connections",      icon: "wifi",                section: "right",  enabled: true },
        { id: "battery",       name: "Battery",              subtitle: "Battery status and TLP power mode",        icon: "battery_full",        section: "right",  enabled: true },
        { id: "notifications", name: "Notifications",        subtitle: "Notification center and Do Not Disturb",   icon: "notifications",       section: "right",  enabled: true },
        { id: "quicksettings", name: "Quick Settings",       subtitle: "Quick settings panel button",              icon: "tune",                section: "right",  enabled: true },
        { id: "power",         name: "Power Menu",           subtitle: "Lock, suspend, log out, reboot, poweroff", icon: "power_settings_new",  section: "right",  enabled: true }
    ]

    property var items: defaultItems.map(i => Object.assign({}, i))

    function isHardwareAvailable(id: string): bool {
        if (id === "battery") return Battery.available;
        if (id === "bluetooth" || id === "pods") return Bt.available;
        return true;
    }

    readonly property var visibleItems: {
        const hasBrightness = Brightness.available || Brightness.kbdAvailable || Brightness.externals.length > 0;
        const hasWifi = Net.wifiAvailable;
        return items.filter(i => isHardwareAvailable(i.id)).map(i => {
            if (i.id === "display" && !hasBrightness) {
                return Object.assign({}, i, {
                    name: "Display & Capture",
                    subtitle: "Connected monitors, screenshots and recording"
                });
            }
            if (i.id === "network" && !hasWifi) {
                return Object.assign({}, i, {
                    icon: "lan",
                    subtitle: "Ethernet and VPN connections"
                });
            }
            return i;
        });
    }

    readonly property var leftIds: items.filter(i => i.section === "left").map(i => i.id)
    readonly property var centerIds: items.filter(i => i.section === "center").map(i => i.id)
    readonly property var rightIds: items.filter(i => i.section === "right").map(i => i.id)

    readonly property var visibleLeftIds: visibleItems.filter(i => i.section === "left").map(i => i.id)
    readonly property var visibleCenterIds: visibleItems.filter(i => i.section === "center").map(i => i.id)
    readonly property var visibleRightIds: visibleItems.filter(i => i.section === "right").map(i => i.id)

    readonly property var enabledMap: {
        const m = {};
        for (const i of root.items) m[i.id] = i.enabled;
        return m;
    }

    function isEnabled(id: string): bool {
        return root.enabledMap[id] ?? true;
    }

    function save() {
        const data = root.items.map(i => ({ id: i.id, section: i.section, enabled: i.enabled }));
        store.saveNow(data);
    }

    function toggle(id: string) {
        root.items = root.items.map(i => i.id === id ? Object.assign({}, i, { enabled: !i.enabled }) : i);
        save();
    }

    function setEnabled(id: string, val: bool) {
        root.items = root.items.map(i => i.id === id ? Object.assign({}, i, { enabled: val }) : i);
        save();
    }

    // Move item `id` up (-1) or down (+1) within its current section.
    function move(id: string, delta: int) {
        const list = root.items.slice();
        const idx = list.findIndex(i => i.id === id);
        if (idx < 0) return;
        const sec = list[idx].section;
        const secIndices = [];
        for (let k = 0; k < list.length; k++)
            if (list[k].section === sec && isHardwareAvailable(list[k].id)) secIndices.push(k);
        const posInSec = secIndices.indexOf(idx);
        const targetPos = posInSec + delta;
        if (targetPos < 0 || targetPos >= secIndices.length) return;
        const swapIdx = secIndices[targetPos];
        const tmp = list[idx];
        list[idx] = list[swapIdx];
        list[swapIdx] = tmp;
        root.items = list;
        save();
    }

    // Cycle or set an item's section ("left" -> "center" -> "right" -> "left").
    function setSection(id: string, sec: string) {
        if (sec !== "left" && sec !== "center" && sec !== "right") return;
        root.items = root.items.map(i => i.id === id ? Object.assign({}, i, { section: sec }) : i);
        save();
    }

    function cycleSection(id: string) {
        const item = root.items.find(i => i.id === id);
        if (!item) return;
        const next = item.section === "left" ? "center" : item.section === "center" ? "right" : "left";
        setSection(id, next);
    }

    function reset() {
        root.items = root.defaultItems.map(i => Object.assign({}, i));
        save();
    }

    JsonStore {
        id: store
        path: root.stateFile
        pretty: false
        onLoaded: {
            const saved = store.json();
            if (!Array.isArray(saved)) return;
            const byId = {};
            for (const d of root.defaultItems) byId[d.id] = d;
            const seen = {};
            const merged = [];
            for (const s of saved) {
                if (!s || !byId[s.id] || seen[s.id]) continue;
                seen[s.id] = true;
                const sec = (s.section === "left" || s.section === "center" || s.section === "right")
                            ? s.section : byId[s.id].section;
                merged.push(Object.assign({}, byId[s.id], {
                    section: sec,
                    enabled: s.enabled !== undefined ? Boolean(s.enabled) : true
                }));
            }
            for (const d of root.defaultItems) {
                if (!seen[d.id]) {
                    const trayIdx = merged.findIndex(m => m.id === "tray");
                    if (d.section === "right" && trayIdx >= 0)
                        merged.splice(trayIdx, 0, Object.assign({}, d));
                    else
                        merged.push(Object.assign({}, d));
                }
            }
            root.items = merged;
        }
    }

    IpcHandler {
        target: "barsettings"
        function toggle(): void {
            if (SettingsState.open && SettingsState.activePage === "panel") SettingsState.close();
            else SettingsState.openPage("panel", "");
        }
        function open(): void { SettingsState.openPage("panel", ""); }
        function close(): void { SettingsState.close(); }
        function reset(): void { root.reset(); }
    }
}
