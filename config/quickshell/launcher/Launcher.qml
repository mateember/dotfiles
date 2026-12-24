import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// App launcher (qs ipc call launcher toggle, SUPER Space).
// Typing searches apps (fuzzy, most-used first). Prefixes:
//   =expr    calculator (qalc); plain math like "2*21" works too. Enter copies.
//   >cmd     shell command. Shift+Enter runs in kitty.
//   :name    emoji picker (Enter types + copies; Shift+Enter copies). Also: ipc call launcher emoji.
//   !name    built-in panels (also /name or @name). Also: ipc call launcher shell.
Scope {
    id: root

    property bool open: false
    property string initialQuery: ""
    property string openScreenName: ""
    property var usage: ({})     // desktop entry id → launch count
    property string pendingShellId: ""
    property string pendingScreen: ""

    readonly property string usageFile: Quickshell.statePath("launcher-usage.json")

    function openLauncher(initialQ: string) {
        root.openScreenName = Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        root.initialQuery = initialQ || "";
        WidgetHistory.clear();
        Popups.closeModals("launcher");
        root.open = true;
    }

    function toggle() {
        if (root.open) root.open = false;
        else root.openLauncher("");
    }

    function bump(id: string) {
        const u = Object.assign({}, root.usage);
        u[id] = (u[id] || 0) + 1;
        root.usage = u;
        usageStore.setText(JSON.stringify(u));
    }

    // Run a Quickshell app after the launcher window has closed and released keyboard focus.
    function triggerShellApp(id: string, screenName: string) {
        root.pendingShellId = id;
        root.pendingScreen = screenName || (Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "");
        root.open = false;
        shellLaunchTimer.restart();
    }

    Timer {
        id: shellLaunchTimer
        interval: 120
        onTriggered: {
            const id = root.pendingShellId;
            const scr = root.pendingScreen;
            root.pendingShellId = "";
            if (id === "qs:settings") SettingsState.open = true;
            else if (id.startsWith("qs:settings:")) {
                const rest = id.slice(12);
                const colon = rest.indexOf(":");
                if (colon >= 0) SettingsState.openPage(rest.slice(0, colon), rest.slice(colon + 1));
                else SettingsState.openPage(rest, "");
            }
            else if (id === "qs:bar-settings") SettingsState.openPage("panel", "");
            else if (id === "qs:opacity-settings") SettingsState.openPage("appearance", "surfaces");
            else if (id === "qs:theme-settings") SettingsState.openPage("appearance", "profiles");
            else if (id === "qs:overview") Hypr.openOverview();
            else if (id === "qs:capture") Recorder.openOverlay("shot");
            else if (id === "qs:record") Recorder.openOverlay("record");
            else if (id === "qs:quicksettings") QuickSettingsState.openWindow();
            else if (id === "qs:colorpicker") ColorPicker.pick();
            else if (id === "qs:wallpaper") Wallpapers.next();
            else if (id === "qs:lock") Quickshell.execDetached(["loginctl", "lock-session"]);
            else if (id.startsWith("qs:popup:")) Popups.openWindow(id.slice(9) + "@" + scr);
        }
    }

    onOpenChanged: {
        Popups.launcherOpen = open;
        if (!open) root.initialQuery = "";
    }

    Connections {
        target: Popups
        function onCloseLauncherRequested() {
            if (root.open) root.open = false;
        }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle(); }
        function emoji(): void {
            if (root.open) root.open = false;
            else root.openLauncher(":");
        }
        function shell(): void {
            if (root.open) root.open = false;
            else root.openLauncher("!");
        }
        function open(): void { root.openLauncher(""); }
        function close(): void { root.initialQuery = ""; root.open = false; }
    }

    FileView {
        id: usageStore
        path: root.usageFile
        printErrors: false
        onLoaded: {
            try { root.usage = JSON.parse(text()); } catch (e) { root.usage = {}; }
        }
    }
    Process {
        running: true
        command: ["mkdir", "-p", Quickshell.stateDir]
    }

    // Fresh window (and empty search) every time it opens, on the focused monitor.
    LazyLoader {
        active: root.open

        PanelWindow {
            id: win

            screen: Quickshell.screens.find(s => s.name === root.openScreenName) ?? Quickshell.screens[0] ?? null
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            WlrLayershell.namespace: "hcs-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            property string query: search.text

            function looksLikeCalc(q: string): bool {
                const s = (q || "").trim();
                if (s === "") return false;
                if (s.startsWith("=")) return true;
                // Pure arithmetic: "2*21", "(10 + 5) / 3", "2^10"
                if (/^[\d\s.,()+\-*/^%]+$/.test(s) && /\d\s*[+\-*/^%]\s*[\d(]/.test(s)) return true;
                // Math functions: "sqrt(2)", "sin(45 deg)", "log(100)"
                if (/^(?:sqrt|cbrt|sin|cos|tan|asin|acos|atan|log|log10|ln|abs|ceil|floor|round|exp)\s*\(.+\)$/i.test(s)) return true;
                // Percentage of number: "15% of 240"
                if (/^[\d.,]+\s*%\s+of\s+[\d.,]+$/i.test(s)) return true;
                // Unit & currency conversions: "100 eur to huf", "50 km to mi", "32 f in c", "6 ft to cm", "2 gb in mb"
                if (/^[\d.,+\-*/()^\s]+\s*[a-zA-Z°%$€£¥/²³]+\s+(?:to|in|as)\s+[a-zA-Z°%$€£¥/²³]+$/i.test(s) && /\d/.test(s)) return true;
                return false;
            }

            function normalizeCalcExpr(q: string): string {
                let s = (q || "").replace(/^=/, "").trim();
                // "15% of 240" -> "15% * 240"
                s = s.replace(/^([\d.,]+\s*%)\s+of\s+([\d.,]+)$/i, "$1 * $2");
                // Temperature shorthand ("32 f to c" -> "32 °F to °C") so F isn't parsed as Farad
                s = s.replace(/^([\d.,+\-*/()\s]+?)\s*°?\s*([cfCF])\s+(to|in|as)\s+°?\s*([cfCF])$/i,
                    (_, num, u1, prep, u2) => `${num.trim()} °${u1.toUpperCase()} ${prep} °${u2.toUpperCase()}`);
                return s;
            }

            readonly property string mode: query.startsWith(":") ? "emoji"
                                         : (query.startsWith("!") || query.startsWith("/") || query.startsWith("@")) ? "shell"
                                         : query.startsWith("?") ? "web"
                                         : query.startsWith(">") ? "run"
                                         : looksLikeCalc(query) ? "calc"
                                         : "apps"
            property string calcResult: ""
            property string previousQuery: ""

            readonly property var shellApps: [
                { id: "qs:settings",            name: "Settings",              comment: "Unified HCS Settings (" + (Net.wifiAvailable ? "Wi-Fi, " : "Network, ") + "Bluetooth, Displays, Sound, Theme, Power, Input & About)", icon: "settings", keywords: ["settings", "control center", "preferences", "system", "config", "bluetooth", "displays", "sound", "theme", "power", "keybinds"].concat(Net.wifiAvailable ? ["wifi"] : []) },
                { id: "qs:settings:input",      name: "Keybindings & Input",   comment: HyprSettings.hasTouchpad ? "Searchable shortcut cheat sheet, touchpad, mouse & keyboard layouts" : "Searchable shortcut cheat sheet, mouse & keyboard layouts", icon: "keyboard", keywords: ["keybinds", "shortcuts", "cheatsheet", "keyboard", "mouse"].concat(HyprSettings.hasTouchpad ? ["touchpad"] : []) },
                { id: "qs:settings:phone",      name: "Phone & Continuity",    comment: "KDE Connect phone battery, ring, clipboard & file sharing", icon: "smartphone", keywords: ["phone", "kdeconnect", "android", "ring", "continuity"] },
                { id: "qs:settings:apps",       name: "Apps & Services",       comment: "Default apps (xdg-mime), autostart entries & systemd user services", icon: "apps", keywords: ["default apps", "autostart", "systemd", "services"] },
                { id: "qs:settings:lock",       name: "Lock Screen & Security", comment: LockConfig.howdyInstalled ? "Howdy IR face unlock, lock widgets, avatar & idle timers" : "Lock widgets, avatar & idle timers", icon: "lock", keywords: ["lock", "security", "idle", "hypridle"].concat(LockConfig.howdyInstalled ? ["howdy"] : []) },
                { id: "qs:settings:about",      name: "About This Computer",   comment: "NixOS, hardware specs, removable drives & shell maintenance", icon: "info", keywords: ["about", "specs", "hardware", "nixos", "version"] },
                { id: "qs:overview",            name: "Overview",              comment: "KDE Plasma-style workspaces & live window previews (SUPER+Tab)", icon: "grid_view",        keywords: ["workspaces", "desktops", "expose", "windows", "plasma"] },
                { id: "qs:capture",             name: "Screenshot & Capture",  comment: "Interactive region/window/screen capture, timer & annotation (SUPER+Print)", icon: "photo_camera", keywords: ["screenshot", "snip", "satty", "swappy", "annotate", "capture"] },
                { id: "qs:record",              name: "Screen Recorder",       comment: "Record screen, region or window with system/mic audio",       icon: "videocam",            keywords: ["record", "video", "screenrec", "wf-recorder", "capture"] },
                { id: "qs:popup:storage",       name: "Removable Drives",      comment: "Mount, open and safely eject USB & SD drives",               icon: "usb",                 keywords: ["usb", "drives", "storage", "eject", "mount", "sd"] },
                { id: "qs:popup:privacy",       name: "Privacy Status",        comment: "Apps currently using your microphone, camera or screen",      icon: "shield",              keywords: ["privacy", "microphone", "camera", "webcam", "screenshare"] },
                { id: "qs:bar-settings",        name: "Bar Settings",          comment: "Toggle bar items on/off, reorder and move between sections", icon: "view_agenda",         keywords: ["bar", "panel", "customize", "modules", "order", "toggle"] },
                { id: "qs:opacity-settings",    name: "Opacity & Transparency", comment: "Separate opacity sliders for widgets, bar, notifications & OSD toast", icon: "opacity",      keywords: ["opacity", "transparency", "alpha", "appearance", "glass", "bar", "widgets", "notifications", "toast", "osd"] },
                { id: "qs:theme-settings",      name: "Theme & Profiles",      comment: "Customize colors, opacity, radii, bar sizing, fonts & saved profiles", icon: "palette",      keywords: ["theme", "profile", "profiles", "colors", "accent", "font", "dark", "light", "appearance", "style"] },
                { id: "qs:popup:stats",         name: "System Monitor (Minimon)", comment: "CPU, temperature, memory, network, disk & GPU graphs and settings", icon: "monitoring",   keywords: ["minimon", "cpu", "ram", "memory", "gpu", "network", "disk", "stats"] },
                { id: "qs:quicksettings",       name: "Quick Settings",        comment: (Brightness.available || PowerProfile.available) ? "Toggles, volume/brightness sliders, media and power mode" : "Toggles, volume sliders and media", icon: "tune", keywords: ["control", "toggles", "sliders"].concat(PowerProfile.available ? ["tlp"] : []) },
                { id: "qs:popup:calendar",      name: "Calendar & Events",     comment: "Month calendar, agenda and Nextcloud / Google / Neptun",     icon: "calendar_month",      keywords: ["date", "time", "clock", "agenda", "nextcloud", "events"] },
                { id: "qs:popup:weather",       name: "Weather",               comment: "Forecast, hourly timeline, location & modular weather settings", icon: "partly_cloudy_day", keywords: ["forecast", "temperature", "rain", "wind", "location", "weather settings", "units"] },
                { id: "qs:popup:clipboard",     name: "Clipboard History",     comment: "Search, copy and delete recent clipboard entries",           icon: "content_paste",       keywords: ["paste", "copy", "cliphist"] },
                { id: "qs:popup:notifications", name: "Notifications",         comment: "Notification center, history and Do Not Disturb",            icon: "notifications",       keywords: ["dnd", "do not disturb", "alerts", "bell"] },
                { id: "qs:popup:volume",        name: "Audio & Volume",        comment: "Output, input devices and per-application volume mixer",     icon: "volume_up",           keywords: ["sound", "speaker", "microphone", "mute", "pipewire"] },
                { id: "qs:popup:network",       name: Net.wifiAvailable ? "Network, Wi-Fi & VPN" : "Network & VPN", comment: Net.wifiAvailable ? "Wi-Fi networks, VPN profiles and Ethernet status" : "Ethernet status and VPN profiles", icon: Net.wifiAvailable ? "wifi" : "lan", keywords: ["internet", "ethernet", "nm", "vpn", "wireguard"].concat(Net.wifiAvailable ? ["wlan", "wifi"] : []) },
                { id: "qs:popup:bluetooth",     name: "Bluetooth",             comment: "Bluetooth toggle, paired and nearby devices",                icon: "bluetooth",           keywords: ["pair", "connect", "headphones"], available: Bt.available },
                { id: "qs:popup:pods",          name: "AirPods",               comment: "AirPods battery, listening mode, adaptive noise & ear detection", icon: "earbuds",       keywords: ["airpods", "pods", "anc", "transparency", "adaptive", "earbuds", "headphones"], available: Bt.available },
                { id: "qs:popup:display",       name: (Brightness.available || Brightness.externals.length > 0 || Brightness.kbdAvailable) ? "Display & Brightness" : "Display & Capture", comment: (Brightness.available || Brightness.kbdAvailable) ? "Screen brightness, keyboard light, monitors, screenshots" : "Connected monitors, screenshots and screen recording", icon: "desktop_windows", keywords: ["monitor", "screenshot"].concat(Brightness.available || Brightness.externals.length > 0 ? ["backlight", "brightness"] : []).concat(Brightness.kbdAvailable ? ["keyboard"] : []) },
                { id: "qs:popup:media",         name: "Media Player",          comment: "Now playing cover, seek bar, controls and player switcher",  icon: "play_arrow",          keywords: ["music", "mpris", "player", "spotify"] },
                { id: "qs:popup:nightlight",    name: "Night Light",           comment: "Screen warmth temperature and schedule (hyprsunset)",        icon: "nightlight",          keywords: ["warm", "blue light", "hyprsunset", "temperature"], available: NightLight.available },
                { id: "qs:popup:caffeine",      name: "Caffeine",              comment: "Keep screen awake indefinitely or for a fixed timer",        icon: "coffee",              keywords: ["awake", "idle", "sleep", "inhibit", "timer"] },
                { id: "qs:popup:battery",       name: "Battery & Power Mode",  comment: "Battery charge, health and TLP power profile selector",      icon: "battery_full",        keywords: ["tlp", "power saver", "balanced", "performance", "charge"], available: Battery.available || PowerProfile.available },
                { id: "qs:popup:layout",        name: "Tiling Layout",         comment: "Switch between scrolling (niri) and dwindle layouts",        icon: "view_column",         keywords: ["niri", "scrolling", "dwindle", "columns"] },
                { id: "qs:colorpicker",         name: "Color Picker",          comment: "Pick a pixel color on screen (#RRGGBB to clipboard)",        icon: "colorize",            keywords: ["hyprpicker", "hex", "eyedropper"] },
                { id: "qs:emoji",               name: "Emoji Picker",          comment: "Search and insert emojis",                                   icon: "sentiment_satisfied", keywords: ["emoticon", "unicode"], keepOpen: true },
                { id: "qs:popup:background",    name: "Background Settings",   comment: "Toggle slideshows, single images, live scenes & effects",    icon: "photo_library",       keywords: ["wallpaper", "background", "slideshow", "animated"] },
                { id: "qs:wallpaper",           name: "Next Wallpaper",        comment: "Switch to a new random wallpaper now",                       icon: "wallpaper",           keywords: ["background", "bing"] },
                { id: "qs:lock",                name: "Lock Screen",           comment: "Lock the session immediately (SUPER+CTRL+L)",                icon: "lock",                keywords: ["lock", "screen", "security"].concat(LockConfig.howdyInstalled ? ["howdy"] : []) },
                { id: "qs:popup:power",         name: "Power Menu",            comment: "Lock, suspend, log out, restart or shut down",               icon: "power_settings_new",  keywords: ["lock", "suspend", "logout", "reboot", "shutdown"] }
            ].filter(e => e.available !== false)

            function score(q: string, e): real {
                const name = (e.name || "").toLowerCase();
                if (name === q) return 1000;
                if (name.startsWith(q)) return 900 - name.length;
                if (name.split(/[\s\-_.]+/).some(w => w.startsWith(q))) return 700 - name.length;
                if (name.includes(q)) return 600 - name.length;
                const other = [e.genericName, e.comment, e.id].concat(e.keywords || []).join(" ").toLowerCase();
                if (other.includes(q)) return 400;
                // fuzzy: all query chars appear in order in the name; fewer gaps = better
                let pos = -1, gaps = 0;
                for (const c of q) {
                    const next = name.indexOf(c, pos + 1);
                    if (next < 0) return -1;
                    if (pos >= 0) gaps += next - pos - 1;
                    pos = next;
                }
                return 200 - gaps;
            }

            readonly property var apps: {
                if (mode !== "apps") return [];
                const all = DesktopEntries.applications.values.filter(e => !e.noDisplay);
                const q = query.trim().toLowerCase();
                const used = e => root.usage[e.id] || 0;
                if (q === "")
                    return all.slice().sort((a, b) => used(b) - used(a) || a.name.localeCompare(b.name));
                return all.map(e => ({ e, s: score(q, e) }))
                          .filter(x => x.s >= 0)
                          .sort((a, b) => (b.s + Math.min(used(b.e), 50)) - (a.s + Math.min(used(a.e), 50)) || a.e.name.localeCompare(b.e.name))
                          .map(x => x.e);
            }

            readonly property var results: {
                if (mode === "shell") {
                    const q = query.slice(1).trim().toLowerCase();
                    const list = q === ""
                        ? shellApps
                        : shellApps.map(e => ({ e, s: score(q, e) }))
                                   .filter(x => x.s >= 0)
                                   .sort((a, b) => b.s - a.s)
                                   .map(x => x.e);
                    return list.map(e => ({ kind: "shell", id: e.id, title: e.name, subtitle: e.comment, icon: e.icon, keepOpen: Boolean(e.keepOpen) }));
                }
                if (mode === "calc") {
                    const expr = query.replace(/^=/, "").trim();
                    if (expr === "") return [];
                    const out = [{ kind: "calc", title: calcResult !== "" ? calcResult : "…", subtitle: expr + " · Enter to copy", icon: "calculate" }];
                    out.push({ kind: "web", queryText: expr, title: `Search web for "${expr}"`, subtitle: "Open in default web browser", icon: "public" });
                    return out;
                }
                if (mode === "web") {
                    const wq = query.slice(1).trim();
                    return wq === "" ? [] : [{ kind: "web", queryText: wq, title: `Search web for "${wq}"`, subtitle: "Open in default web browser", icon: "public" }];
                }
                if (mode === "emoji")
                    return Emoji.search(query.slice(1), 80).map(e => ({ kind: "emoji", char: e.char, title: e.name, subtitle: e.group }));
                if (mode === "run") {
                    const cmd = query.slice(1).trim();
                    return cmd === "" ? [] : [{ kind: "run", title: cmd, subtitle: "Run command · Shift+Enter runs in a terminal", icon: "terminal" }];
                }
                const appItems = apps.map(e => ({ kind: "app", entry: e, title: e.name, subtitle: e.comment || e.genericName || "" }));
                const q = query.trim().toLowerCase();
                if (q !== "") {
                    const settingsEntry = shellApps[0];
                    const s = score(q, settingsEntry);
                    if (s >= 400) {
                        appItems.unshift({ kind: "shell", id: settingsEntry.id, title: "HCS Settings", subtitle: settingsEntry.comment, icon: settingsEntry.icon, keepOpen: false });
                    }
                    if (appItems.length === 0) {
                        const rawQ = query.trim();
                        appItems.push({ kind: "web", queryText: rawQ, title: `Search web for "${rawQ}"`, subtitle: "No matching apps · Enter to search in browser", icon: "public" });
                    }
                }
                return appItems;
            }

            function activate(i: int, inTerminal: bool) {
                const r = results[i];
                if (!r) return;
                if (r.kind === "app") {
                    root.bump(r.entry.id);
                    if (r.entry.runInTerminal && r.entry.command && r.entry.command.length > 0) {
                        const termArgs = ["kitty"];
                        if (r.entry.workingDirectory) termArgs.push("--directory", r.entry.workingDirectory);
                        termArgs.push("-e");
                        Quickshell.execDetached(termArgs.concat(r.entry.command));
                    } else {
                        r.entry.execute();
                    }
                } else if (r.kind === "shell") {
                    root.bump(r.id);
                    if (r.keepOpen) {
                        win.previousQuery = search.text;
                        search.text = ":";
                        search.focusInput();
                        return;
                    }
                    root.triggerShellApp(r.id, win.screen?.name ?? "");
                    return;
                } else if (r.kind === "run") {
                    const cmd = query.slice(1).trim();
                    Quickshell.execDetached(inTerminal
                        ? ["kitty", "-e", "sh", "-c", 'sh -c "$1"; exec "${SHELL:-sh}"', "sh", cmd]
                        : ["sh", "-c", cmd]);
                } else if (r.kind === "emoji") {
                    Emoji.insert(r.char, !inTerminal);
                } else if (r.kind === "calc") {
                    if (calcResult === "") return;
                    Quickshell.execDetached(["wl-copy", "--", calcResult]);
                } else if (r.kind === "web") {
                    const wq = (r.queryText || "").trim();
                    if (wq === "") return;
                    const url = /^https?:\/\//i.test(wq) ? wq : ("https://duckduckgo.com/?q=" + encodeURIComponent(wq));
                    Quickshell.execDetached(["xdg-open", url]);
                }
                root.open = false;
            }

            function move(d: int) {
                if (list.count === 0) return;
                list.currentIndex = (list.currentIndex + d + list.count) % list.count;
            }

            onQueryChanged: {
                list.currentIndex = 0;
                if (query === "") win.previousQuery = "";
                if (mode === "calc") {
                    win.calcResult = "";
                    calcTimer.restart();
                } else {
                    calcTimer.stop();
                    calc.running = false;
                    win.calcResult = "";
                }
            }

            Timer {
                id: calcTimer
                interval: 120
                onTriggered: {
                    calc.running = false;
                    calc.command = ["qalc", "-t", "--", win.normalizeCalcExpr(win.query)];
                    calc.running = true;
                }
            }
            Process {
                id: calc
                stdout: StdioCollector { onStreamFinished: if (win.mode === "calc") win.calcResult = text.trim() }
            }

            // Click outside the box closes.
            MouseArea {
                anchors.fill: parent
                onClicked: root.open = false
            }

            // ---- scope chips and frequent apps ----
            readonly property var scopes: [
                { id: "apps", prefix: "", icon: "apps", label: "All" },
                { id: "calc", prefix: "=", label: "= Calc" },
                { id: "run", prefix: ">", label: "> Run" },
                { id: "emoji", prefix: ":", label: ": Emoji" },
                { id: "shell", prefix: "!", label: "! Shell" },
                { id: "web", prefix: "?", label: "? Web" }
            ]
            function setScope(prefix: string) {
                const body = search.text.replace(/^[=>:!/@?]\s*/, "");
                search.text = prefix + body;
                search.focusInput();
            }
            // Up to four most-launched desktop apps, shown while the query is empty.
            readonly property var frequent: {
                if (mode !== "apps" || query.trim() !== "") return [];
                return apps.filter(e => (root.usage[e.id] || 0) > 0).slice(0, 4);
            }
            function launchEntry(e) {
                root.bump(e.id);
                if (e.runInTerminal && e.command && e.command.length > 0) {
                    const termArgs = ["kitty"];
                    if (e.workingDirectory) termArgs.push("--directory", e.workingDirectory);
                    termArgs.push("-e");
                    Quickshell.execDetached(termArgs.concat(e.command));
                } else {
                    e.execute();
                }
                root.open = false;
            }
            // Muted tile colors for shell entries, picked by a stable hash of the id.
            readonly property var tileColors: ["#4F6E9F", "#5B7F6A", "#8A6F4E", "#7A5E86", "#4E7D86", "#86605E"]
            function tileColor(id: string): color {
                let h = 0;
                for (let i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) | 0;
                return tileColors[Math.abs(h) % tileColors.length];
            }
            function kindTag(kind: string): string {
                return kind === "app" ? "App" : kind === "shell" ? "Shell" : kind === "run" ? "Command"
                     : kind === "calc" ? "Calc" : kind === "web" ? "Web" : "";
            }

            Rectangle {
                id: box
                width: Math.min(660, win.width - 2 * Theme.spaceL)
                height: column.implicitHeight
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.min(120, Math.round(win.height * 0.13))
                radius: 26
                color: Theme.popupBg
                border.color: Theme.popupBorder
                border.width: Theme.popupBorderWidth
                clip: true

                property bool entered: false
                opacity: entered ? 1.0 : 0.0
                scale: entered ? 1.0 : 0.97
                transformOrigin: Item.Top
                transform: Translate {
                    y: box.entered ? 0 : -10
                    Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                }
                Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                Component.onCompleted: Qt.callLater(() => { box.entered = true; })

                // Swallow clicks so they don't reach the close-area behind.
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: column
                    width: parent.width
                    spacing: 0

                    // Frameless search field
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 60

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 22
                            anchors.rightMargin: 16
                            spacing: 13

                            Icon { icon: "search"; size: 22; color: Theme.textDim }

                            TextField {
                                id: search
                                Layout.fillWidth: true
                                implicitHeight: 40
                                color: "transparent"
                                border.width: 0
                                input.anchors.leftMargin: 0
                                input.font.pixelSize: 17
                                placeholder: "Search apps, settings, commands…"
                                Component.onCompleted: { text = root.initialQuery; focusInput(); }

                                input.Keys.onPressed: e => {
                                    const ctrl = e.modifiers & Qt.ControlModifier;
                                    if (e.key === Qt.Key_Escape) {
                                        if (win.previousQuery !== "") {
                                            const prev = win.previousQuery;
                                            win.previousQuery = "";
                                            search.text = prev;
                                        } else {
                                            root.open = false;
                                        }
                                        e.accepted = true;
                                    }
                                    else if (e.key === Qt.Key_Down || (e.key === Qt.Key_Tab && !(e.modifiers & Qt.ShiftModifier)) || (ctrl && e.key === Qt.Key_J)) { win.move(1); e.accepted = true; }
                                    else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab || (ctrl && e.key === Qt.Key_K)) { win.move(-1); e.accepted = true; }
                                    else if (e.key === Qt.Key_PageDown) { win.move(5); e.accepted = true; }
                                    else if (e.key === Qt.Key_PageUp) { win.move(-5); e.accepted = true; }
                                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                        win.activate(list.currentIndex, e.modifiers & Qt.ShiftModifier);
                                        e.accepted = true;
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 1
                            color: Theme.alpha(Theme.text, 0.07)
                        }
                    }

                    // Scope chips
                    Flow {
                        Layout.fillWidth: true
                        Layout.leftMargin: 20
                        Layout.rightMargin: 20
                        Layout.topMargin: 12
                        Layout.bottomMargin: 6
                        spacing: 6

                        Repeater {
                            model: win.scopes
                            delegate: Rectangle {
                                id: chip
                                required property var modelData
                                readonly property bool active: win.mode === modelData.id
                                implicitWidth: chipRow.implicitWidth + 24
                                implicitHeight: 32
                                radius: 16
                                color: active ? Theme.accent
                                     : chipMouse.containsMouse ? Theme.componentHover : Theme.component
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                RowLayout {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Icon {
                                        visible: chip.modelData.icon !== undefined
                                        icon: chip.modelData.icon ?? ""
                                        size: 16
                                        color: chip.active ? Theme.fgOnAccent : Theme.textDim
                                    }
                                    StyledText {
                                        text: chip.modelData.label
                                        font.pixelSize: 12
                                        font.weight: chip.active ? Font.DemiBold : Font.Medium
                                        color: chip.active ? Theme.fgOnAccent : Theme.textDim
                                    }
                                }
                                MouseArea {
                                    id: chipMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.setScope(chip.modelData.prefix)
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 18
                        Layout.rightMargin: 18
                        Layout.topMargin: 10
                        Layout.bottomMargin: 18
                        spacing: 10

                        // ---- Frequent ----
                        StyledText {
                            visible: win.frequent.length > 0
                            Layout.leftMargin: 4
                            text: "FREQUENT"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.6
                            color: Theme.textFaint
                        }
                        GridLayout {
                            visible: win.frequent.length > 0
                            Layout.fillWidth: true
                            Layout.bottomMargin: 4
                            columns: 4
                            columnSpacing: 10
                            Repeater {
                                model: win.frequent
                                delegate: Rectangle {
                                    id: freq
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 82
                                    radius: Theme.radiusM
                                    color: freqMouse.containsMouse ? Theme.componentHover : Theme.component
                                    border.width: 1
                                    border.color: freqMouse.containsMouse ? Theme.accentLine : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        width: parent.width - 16
                                        spacing: 7
                                        IconImage {
                                            Layout.alignment: Qt.AlignHCenter
                                            implicitSize: 34
                                            asynchronous: true
                                            source: {
                                                const i = freq.modelData.icon ?? "";
                                                return i.startsWith("/") ? "file://" + i : Quickshell.iconPath(i, "application-x-executable");
                                            }
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: freq.modelData.name
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: freqMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.launchEntry(freq.modelData)
                                    }
                                }
                            }
                        }

                        StyledText {
                            visible: list.count > 0
                            Layout.leftMargin: 4
                            text: win.mode === "apps" ? (win.query.trim() === "" ? "APPLICATIONS" : "RESULTS")
                                : win.mode === "shell" ? "SHELL" : win.mode === "emoji" ? "EMOJI"
                                : win.mode === "calc" ? "CALCULATOR" : win.mode === "run" ? "COMMAND" : "WEB"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.6
                            color: Theme.textFaint
                        }

                        ListView {
                            id: list
                            visible: count > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(count, win.frequent.length > 0 ? 5 : 7) * 50 + Math.max(0, Math.min(count, win.frequent.length > 0 ? 5 : 7) - 1) * spacing
                            clip: true
                            spacing: 3
                            model: win.results
                            boundsBehavior: Flickable.StopAtBounds
                            highlightMoveDuration: 0
                            keyNavigationEnabled: false

                            delegate: Rectangle {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool selected: ListView.isCurrentItem
                                width: ListView.view.width
                                height: 50
                                radius: Theme.radiusS
                                color: selected ? Theme.alpha(Theme.text, 0.12) : mouse.containsMouse ? Theme.alpha(Theme.text, 0.06) : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 13

                                    Item {
                                        implicitWidth: 36
                                        implicitHeight: 36

                                        IconImage {
                                            id: appIcon
                                            anchors.centerIn: parent
                                            visible: row.modelData.kind === "app"
                                            implicitSize: 34
                                            asynchronous: true
                                            // Some .desktop files point at icon files that don't exist; fall back once.
                                            property bool failed: false
                                            property string entryIcon: row.modelData.kind === "app" ? (row.modelData.entry?.icon ?? "") : ""
                                            onEntryIconChanged: failed = false
                                            onStatusChanged: if (status === Image.Error) failed = true
                                            source: {
                                                if (row.modelData.kind !== "app") return "";
                                                if (failed) return Quickshell.iconPath("application-x-executable");
                                                const i = entryIcon;
                                                return i.startsWith("/") ? "file://" + i : Quickshell.iconPath(i, "application-x-executable");
                                            }
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: row.modelData.kind === "emoji"
                                            text: row.modelData.char ?? ""
                                            font.family: "Noto Color Emoji"
                                            font.pixelSize: 26
                                        }
                                        // Colored square with a glyph for shell entries, commands, calc and web.
                                        Rectangle {
                                            anchors.fill: parent
                                            visible: row.modelData.kind !== "app" && row.modelData.kind !== "emoji"
                                            radius: 10
                                            color: row.modelData.kind === "shell" ? win.tileColor(row.modelData.id ?? "")
                                                 : row.modelData.kind === "calc" ? "#5B7F6A"
                                                 : row.modelData.kind === "web" ? "#4E7D86"
                                                 : "#2E323C"
                                            Icon {
                                                anchors.centerIn: parent
                                                icon: row.modelData.icon ?? ""
                                                size: 20
                                                color: "#F4F6FA"
                                            }
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: row.modelData.title
                                            elide: Text.ElideRight
                                            font.pixelSize: row.modelData.kind === "calc" ? 18 : 14
                                            font.weight: row.modelData.kind === "calc" ? Font.DemiBold : Font.Medium
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            visible: text !== ""
                                            text: row.modelData.subtitle
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                            color: Theme.textDim
                                        }
                                    }
                                    StyledText {
                                        visible: text !== ""
                                        text: win.kindTag(row.modelData.kind)
                                        font.pixelSize: 12
                                        color: Theme.textFaint
                                    }
                                }

                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: list.currentIndex = row.index
                                    onClicked: win.activate(row.index, false)
                                }
                            }
                        }

                        StyledText {
                            visible: list.count === 0 && win.query !== ""
                            Layout.fillWidth: true
                            Layout.margins: Theme.spaceXs
                            horizontalAlignment: Text.AlignHCenter
                            text: "No results"
                            font.pixelSize: 13
                            color: Theme.textDim
                        }
                    }
                }
            }
        }
    }
}
