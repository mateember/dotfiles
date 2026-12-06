import QtQuick
import Quickshell
import qs
import qs.services

// Watches system state and shows an OSD (or a notification) when something changes,
// the way a desktop environment does. Changes made from an open popup don't trigger the
// OSD for that popup's own value (you already see it there).
Scope {
    id: root

    function popupOpen(name: string): bool { return Popups.current.startsWith(name + "@"); }

    // ---- volume / mute ----
    Connections {
        target: Audio
        function onVolumeChanged() {
            if (!root.popupOpen("volume") && !QuickSettingsState.open) Osd.show(Audio.icon, "Volume", Audio.muted ? 0 : Audio.volume, 1);
            if (Osd.ready) SoundCues.playVolumeTick();
        }
        function onMutedChanged() {
            Osd.show(Audio.icon, Audio.muted ? "Muted" : "Volume", Audio.muted ? 0 : Audio.volume, 1);
        }
        function onMicMutedChanged() {
            Osd.show(Audio.micMuted ? "mic_off" : "mic", Audio.micMuted ? "Microphone muted" : "Microphone on", -1, 1);
        }
        function onSinkChanged() {
            if (Audio.sink) Osd.show("speaker", Audio.nodeName(Audio.sink), -1, 1);
        }
    }

    // ---- brightness ----
    Connections {
        target: Brightness
        function onChanged() {
            if (Brightness.available && !root.popupOpen("display") && !QuickSettingsState.open) Osd.show("brightness_6", "Brightness", Brightness.value, 1);
        }
        function onKbdChanged() {
            if (Brightness.kbdAvailable && !root.popupOpen("display") && !QuickSettingsState.open)
                Osd.show("keyboard", Brightness.kbdLevel > 0 ? "Keyboard backlight" : "Keyboard backlight off",
                         (Brightness.kbdLevel > 0 && Brightness.kbdMax > 0) ? Brightness.kbdLevel / Brightness.kbdMax : -1, 1);
        }
    }

    // ---- toggles ----
    Connections {
        target: Idle
        function onCaffeineChanged() {
            const msg = Idle.caffeine
                ? (Idle.durationMinutes > 0 ? ("Caffeine on (" + Idle.durationMinutes + " min)") : "Caffeine on: screen stays awake")
                : "Caffeine off";
            Osd.show("coffee", msg, -1, 1);
        }
    }
    Connections {
        target: Notifs
        function onDndChanged() { Osd.show(Notifs.dnd ? "notifications_off" : "notifications", Notifs.dnd ? "Do not disturb on" : "Do not disturb off", -1, 1); }
    }
    Connections {
        target: Net
        function onWifiEnabledChanged() {
            if (Net.wifiAvailable) Osd.show(Net.wifiEnabled ? "wifi" : "wifi_off", Net.wifiEnabled ? "Wi-Fi on" : "Wi-Fi off", -1, 1);
        }
        function onVpnConnectedChanged() {
            if (!root.popupOpen("network"))
                Osd.show(Net.vpnConnected ? "vpn_lock" : "vpn_key_off",
                         Net.vpnConnected ? ("VPN connected: " + (Net.activeVpn?.name ?? "")) : "VPN disconnected",
                         -1, 1);
        }
    }
    Connections {
        target: Bt
        function onEnabledChanged() { Osd.show(Bt.enabled ? "bluetooth" : "bluetooth_disabled", Bt.enabled ? "Bluetooth on" : "Bluetooth off", -1, 1); }
    }
    Connections {
        target: Hypr
        function onLayoutChanged() { Osd.show("view_quilt", "Layout: " + Hypr.layout, -1, 1); }
    }
    Connections {
        target: HyprSettings
        function onLayoutSwitched(layoutName) {
            if (HyprSettings.capsOsdEnabled)
                Osd.show("language", "Keyboard: " + layoutName, -1, 1);
        }
        function onLockKeyChanged(keyName, active) {
            if (HyprSettings.capsOsdEnabled)
                Osd.show(active ? "keyboard_capslock" : "keyboard", keyName + (active ? " on" : " off"), -1, 1);
        }
    }

    // ---- power ----
    property bool warnedLow: false
    property bool warnedCritical: false

    function checkBattery() {
        if (!Battery.available) return;
        const p = Math.round(Battery.percent * 100);
        if (!Battery.onBattery || Battery.charging) {
            if (p >= 20) root.warnedLow = false;
            if (p >= 10) root.warnedCritical = false;
            return;
        }
        if (p >= 20) root.warnedLow = false;
        if (p >= 10) root.warnedCritical = false;
        if (!Osd.ready) return;

        if (p < 10 && !root.warnedCritical) {
            root.warnedCritical = true;
            root.warnedLow = true;
            SoundCues.playFile("dialog-warning.oga", false);
            Quickshell.execDetached(["notify-send", "-u", "critical", "-i", "battery-empty",
                                     "-a", "Battery", "Battery critical", p + "% remaining. Plug in the charger immediately."]);
        } else if (p < 20 && !root.warnedLow) {
            root.warnedLow = true;
            SoundCues.playFile("dialog-warning.oga", false);
            Quickshell.execDetached(["notify-send", "-u", "normal", "-i", "battery-caution",
                                     "-a", "Battery", "Battery low", p + "% remaining. Plug in the charger."]);
        }
    }

    Connections {
        target: Battery
        function onOnBatteryChanged() {
            if (!Battery.available) return;
            Osd.show(Battery.onBattery ? Battery.icon : "power", Battery.onBattery ? "On battery" : "Plugged in", Battery.percent, 1);
            if (Osd.ready) SoundCues.playPower(!Battery.onBattery);
            root.checkBattery();
        }
        function onChargingChanged() { root.checkBattery(); }
        function onPercentChanged() { root.checkBattery(); }
    }
}
