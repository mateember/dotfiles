//@ pragma UseQApplication

// Desktop shell entry point (COSMIC-themed). Started by ~/.config/hypr/conf/autostart.lua (`qs`).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.bar
import qs.components
import qs.launcher
import qs.wallpaper
import qs.notifications
import qs.osd
import qs.polkit
import qs.quicksettings
import qs.services
import qs.settings

ShellRoot {
    // Singletons are created lazily; touch the ones that own IPC targets or system hooks
    // so they exist from startup (picker, wallpaper, notifications server, weather, nightlight, settings).
    readonly property var _eager: [ColorPicker, Wallpapers, Notifs, Clipboard, PowerProfile, BarConfig, ThemeConfig, ThemeSync, NightLight, WeatherConfig, Weather, Hypr, HyprSettings, Recorder, Privacy, Storage, Pods, SettingsState]

    // Ensure shared XDG state/cache directories exist once at boot.
    Process {
        running: !Config.passiveMode
        command: ["mkdir", "-p", Config.sharedStateDir, Config.sharedCacheDir]
    }

    // Wallpaper slideshow, one surface per screen (background layer).
    Variants {
        model: Quickshell.screens

        Wallpaper {}
    }

    // One bar per screen; follows monitors being plugged/unplugged.
    Variants {
        model: Quickshell.screens

        Bar {}
    }

    Launcher {}
    Overview {}
    CaptureOverlay {}
    SnipOverlay {}
    SettingsWindow {}
    Toasts {}
    OsdWindow {}
    OsdTriggers {}
    PolkitPrompt {}
    // The lock screen is a separate Quickshell instance: lock.qml, started by hypr/scripts/lock.sh.
    QuickSettings {}
    HoverTooltip {}

    function focusedScreenName(): string {
        return Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
    }

    // Open bar popups from keybinds/scripts, on the focused monitor:
    //   qs ipc call bar toggle volume
    // Popup names: clipboard weather calendar display layout media volume
    //              pods bluetooth network battery notifications power
    IpcHandler {
        target: "bar"
        function toggle(name: string): void { Popups.toggle(name + "@" + focusedScreenName()); }
        function openWindow(name: string): void { Popups.openWindow(name + "@" + focusedScreenName()); }
        function back(): void { WidgetHistory.backFromPopup(); }
        function close(): void { Popups.close(); }
    }

    // Keybind IPC targets (hypr/conf/keybinds.lua)
    IpcHandler {
        target: "clipboard"
        function toggle(): void { Popups.toggle("clipboard@" + focusedScreenName()); }
    }
    IpcHandler {
        target: "notifications"
        function toggle(): void { Popups.toggle("notifications@" + focusedScreenName()); }
        function count(): int { return Notifs.history.length; }
    }
    // qs ipc call kbd cycle|toggle|set <level>
    IpcHandler {
        target: "kbd"
        function cycle(): void { Brightness.cycleKbd(); }
        function toggle(): void { Brightness.toggleKbd(); }
        function set(level: int): void { Brightness.setKbd(level); }
    }
    IpcHandler {
        target: "power"
        function toggle(): void { Popups.toggle("power@" + focusedScreenName()); }
    }
}
