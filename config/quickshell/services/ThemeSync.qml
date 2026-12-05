pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Synchronizes active ThemeConfig profile across the whole desktop:
// - Hyprland active/inactive borders & window rounding (via HyprSettings)
// - GTK3 & GTK4 / libadwaita CSS palette, settings.ini, and gsettings
// - Qt6, Qt5, KDE & Kvantum palette/fonts/icons (via make-cosmic-shell-theme.py)
// - Match Wallpaper Accent (dominant color sampled via offscreen QML Canvas in Wallpaper.qml)
Singleton {
    id: root

    readonly property string stateFile: Quickshell.statePath("theme-sync.json")
    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string iconTheme: Quickshell.env("QS_ICON_THEME") || "Pop"

    property bool syncHyprland: false
    property bool syncGtk: true
    property bool syncQt: true
    property bool autoWallpaperAccent: false
    property bool syncing: false
    property string lastSyncStatus: ""

    // Wallpaper accent extraction coordination (consumed by primary Wallpaper.qml Canvas)
    property bool extractingAccent: false
    property string extractImageUrl: ""
    property string lastExtractedHex: ""

    function isLightColor(hex: string): bool {
        const c = Qt.color(hex || "#1B1B1B");
        const luma = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
        return luma > 0.55;
    }

    function _hex6(hex: string, fallback: string): string {
        if (typeof hex !== "string") return fallback;
        const s = hex.trim();
        if (/^#[0-9a-fA-F]{6}$/.test(s)) return s.toLowerCase();
        if (/^#[0-9a-fA-F]{8}$/.test(s)) return "#" + s.slice(3).toLowerCase();
        return fallback;
    }

    function _mixHex(a: string, b: string, t: real): string {
        const ca = Qt.color(a);
        const cb = Qt.color(b);
        const byte = v => Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).padStart(2, "0");
        return "#" + byte(ca.r + (cb.r - ca.r) * t)
                   + byte(ca.g + (cb.g - ca.g) * t)
                   + byte(ca.b + (cb.b - ca.b) * t);
    }

    function _nearestGnomeAccent(hex: string): string {
        const c = Qt.color(_hex6(hex, "#ffad00"));
        const max = Math.max(c.r, c.g, c.b);
        const min = Math.min(c.r, c.g, c.b);
        if (max - min < 0.08) return "slate";

        const presets = [
            { name: "blue",   r: 0.21, g: 0.52, b: 0.89 },
            { name: "teal",   r: 0.13, g: 0.56, b: 0.64 },
            { name: "green",  r: 0.23, g: 0.58, b: 0.29 },
            { name: "yellow", r: 0.90, g: 0.65, b: 0.04 },
            { name: "orange", r: 0.90, g: 0.38, b: 0.00 },
            { name: "red",    r: 0.90, g: 0.18, b: 0.26 },
            { name: "pink",   r: 0.84, g: 0.38, b: 0.60 },
            { name: "purple", r: 0.57, g: 0.25, b: 0.67 },
            { name: "slate",  r: 0.44, g: 0.49, b: 0.55 }
        ];
        let best = "orange";
        let bestDist = 1e9;
        for (let i = 0; i < presets.length; i++) {
            const p = presets[i];
            const dr = c.r - p.r;
            const dg = c.g - p.g;
            const db = c.b - p.b;
            const d = dr * dr + dg * dg + db * db;
            if (d < bestDist) {
                bestDist = d;
                best = p.name;
            }
        }
        return best;
    }

    function _gtkPointSize(cur): int {
        const px = Number(cur?.fontSize || 14);
        return Math.max(8, Math.min(18, Math.round(px * 0.72)));
    }

    function _buildGtkCss(cur, includeAdwaitaRootVars: bool): string {
        const bg = _hex6(cur.bg, "#1b1b1b");
        const primary = _hex6(cur.primary, "#272727");
        const secondary = _hex6(cur.secondary, "#343434");
        const fg = _hex6(cur.text, "#eeeeee");
        const fgStrong = _hex6(cur.textStrong, "#ffffff");
        const bgDivider = _hex6(cur.bgDivider, "#454545");
        const accent = _hex6(cur.accent, "#ffad00");
        const fgOnAccent = _hex6(cur.fgOnAccent, "#000000");
        const destructive = _hex6(cur.destructive, "#ffa09a");
        const warning = _hex6(cur.warning, "#ffa37d");
        const success = _hex6(cur.success, "#5edb8c");
        const light = isLightColor(bg);

        const cardBg = light ? primary : _mixHex(bg, fgStrong, 0.083);
        const popoverBg = light ? primary : _mixHex(primary, secondary, 0.55);
        const sidebarBackdrop = light ? _mixHex(bg, secondary, 0.45) : _mixHex(primary, fgStrong, 0.05);
        const secondarySidebarBackdrop = light ? _mixHex(secondary, bg, 0.5) : _mixHex(secondary, fgStrong, 0.05);
        const shade = light ? "rgba(0, 0, 0, 0.08)" : "rgba(0, 0, 0, 0.32)";
        const borderShade = light ? "rgba(0, 0, 0, 0.12)" : "rgba(0, 0, 0, 0.36)";
        const scrollbarOutline = light ? "rgba(255, 255, 255, 0.65)" : "rgba(27, 27, 27, 0.50)";

        const destructiveFg = isLightColor(destructive) ? "#000000" : "#ffffff";
        const warningFg = isLightColor(warning) ? "#000000" : "#ffffff";
        const successFg = isLightColor(success) ? "#000000" : "#ffffff";

        const lines = [
            "/* Managed by HCS Quickshell ThemeSync (hcs-theme.json) */",
            `@define-color window_bg_color ${bg};`,
            `@define-color window_fg_color ${fg};`,
            "",
            `@define-color view_bg_color ${primary};`,
            `@define-color view_fg_color ${fgStrong};`,
            "",
            `@define-color headerbar_bg_color ${bg};`,
            `@define-color headerbar_fg_color ${fg};`,
            `@define-color headerbar_border_color ${bgDivider};`,
            `@define-color headerbar_backdrop_color ${bg};`,
            `@define-color headerbar_shade_color ${borderShade};`,
            "",
            `@define-color sidebar_bg_color ${primary};`,
            `@define-color sidebar_fg_color ${fgStrong};`,
            `@define-color sidebar_backdrop_color ${sidebarBackdrop};`,
            `@define-color sidebar_shade_color ${shade};`,
            `@define-color sidebar_border_color ${bgDivider};`,
            "",
            `@define-color secondary_sidebar_bg_color ${secondary};`,
            `@define-color secondary_sidebar_fg_color ${fgStrong};`,
            `@define-color secondary_sidebar_backdrop_color ${secondarySidebarBackdrop};`,
            `@define-color secondary_sidebar_shade_color ${shade};`,
            `@define-color secondary_sidebar_border_color ${bgDivider};`,
            "",
            `@define-color card_bg_color ${cardBg};`,
            `@define-color card_fg_color ${fgStrong};`,
            `@define-color card_shade_color ${shade};`,
            "",
            `@define-color thumbnail_bg_color ${cardBg};`,
            `@define-color thumbnail_fg_color ${fgStrong};`,
            "",
            `@define-color dialog_bg_color ${primary};`,
            `@define-color dialog_fg_color ${fgStrong};`,
            "",
            `@define-color popover_bg_color ${popoverBg};`,
            `@define-color popover_fg_color ${fgStrong};`,
            `@define-color popover_shade_color ${shade};`,
            "",
            `@define-color shade_color ${shade};`,
            `@define-color scrollbar_outline_color ${scrollbarOutline};`,
            "",
            `@define-color accent_color ${accent};`,
            `@define-color accent_bg_color ${accent};`,
            `@define-color accent_fg_color ${fgOnAccent};`,
            "",
            `@define-color destructive_color ${destructive};`,
            `@define-color destructive_bg_color ${destructive};`,
            `@define-color destructive_fg_color ${destructiveFg};`,
            "",
            `@define-color warning_color ${warning};`,
            `@define-color warning_bg_color ${warning};`,
            `@define-color warning_fg_color ${warningFg};`,
            "",
            `@define-color success_color ${success};`,
            `@define-color success_bg_color ${success};`,
            `@define-color success_fg_color ${successFg};`,
            "",
            `@define-color error_color ${destructive};`,
            `@define-color error_bg_color ${destructive};`,
            `@define-color error_fg_color ${destructiveFg};`,
            ""
        ];

        if (includeAdwaitaRootVars) {
            lines.push(
                "/* Libadwaita 1.6+ CSS custom properties */",
                ":root {",
                `  --window-bg-color: ${bg};`,
                `  --window-fg-color: ${fg};`,
                `  --view-bg-color: ${primary};`,
                `  --view-fg-color: ${fgStrong};`,
                `  --headerbar-bg-color: ${bg};`,
                `  --headerbar-fg-color: ${fg};`,
                `  --headerbar-border-color: ${bgDivider};`,
                `  --headerbar-backdrop-color: ${bg};`,
                `  --headerbar-shade-color: ${borderShade};`,
                `  --sidebar-bg-color: ${primary};`,
                `  --sidebar-fg-color: ${fgStrong};`,
                `  --sidebar-backdrop-color: ${sidebarBackdrop};`,
                `  --sidebar-shade-color: ${shade};`,
                `  --sidebar-border-color: ${bgDivider};`,
                `  --secondary-sidebar-bg-color: ${secondary};`,
                `  --secondary-sidebar-fg-color: ${fgStrong};`,
                `  --secondary-sidebar-backdrop-color: ${secondarySidebarBackdrop};`,
                `  --secondary-sidebar-shade-color: ${shade};`,
                `  --secondary-sidebar-border-color: ${bgDivider};`,
                `  --card-bg-color: ${cardBg};`,
                `  --card-fg-color: ${fgStrong};`,
                `  --card-shade-color: ${shade};`,
                `  --thumbnail-bg-color: ${cardBg};`,
                `  --thumbnail-fg-color: ${fgStrong};`,
                `  --dialog-bg-color: ${primary};`,
                `  --dialog-fg-color: ${fgStrong};`,
                `  --popover-bg-color: ${popoverBg};`,
                `  --popover-fg-color: ${fgStrong};`,
                `  --popover-shade-color: ${shade};`,
                `  --shade-color: ${shade};`,
                `  --scrollbar-outline-color: ${scrollbarOutline};`,
                `  --accent-color: ${accent};`,
                `  --accent-bg-color: ${accent};`,
                `  --accent-fg-color: ${fgOnAccent};`,
                `  --destructive-color: ${destructive};`,
                `  --destructive-bg-color: ${destructive};`,
                `  --destructive-fg-color: ${destructiveFg};`,
                `  --warning-color: ${warning};`,
                `  --warning-bg-color: ${warning};`,
                `  --warning-fg-color: ${warningFg};`,
                `  --success-color: ${success};`,
                `  --success-bg-color: ${success};`,
                `  --success-fg-color: ${successFg};`,
                `  --error-color: ${destructive};`,
                `  --error-bg-color: ${destructive};`,
                `  --error-fg-color: ${destructiveFg};`,
                "}",
                ""
            );
        }

        return lines.join("\n");
    }

    function _mergeIniSettings(existingText: string, updates: var): string {
        const raw = (typeof existingText === "string" && existingText.trim().length > 0)
            ? existingText
            : "[Settings]\n";
        const lines = raw.replace(/\r\n/g, "\n").split("\n");
        if (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();

        const out = [];
        let inSettings = false;
        let foundSettings = false;
        const seen = {};

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const trimmed = line.trim();
            if (trimmed.startsWith("[") && trimmed.endsWith("]")) {
                if (inSettings) {
                    const keys = Object.keys(updates);
                    for (let k = 0; k < keys.length; k++) {
                        if (!seen[keys[k]]) out.push(`${keys[k]}=${updates[keys[k]]}`);
                    }
                }
                inSettings = trimmed === "[Settings]";
                if (inSettings) foundSettings = true;
                out.push(line);
                continue;
            }
            if (inSettings && line.indexOf("=") > 0) {
                const key = line.slice(0, line.indexOf("=")).trim();
                if (updates[key] !== undefined) {
                    out.push(`${key}=${updates[key]}`);
                    seen[key] = true;
                    continue;
                }
            }
            out.push(line);
        }

        if (inSettings) {
            const keys = Object.keys(updates);
            for (let k = 0; k < keys.length; k++) {
                if (!seen[keys[k]]) out.push(`${keys[k]}=${updates[keys[k]]}`);
            }
        } else if (!foundSettings) {
            out.push("[Settings]");
            const keys = Object.keys(updates);
            for (let k = 0; k < keys.length; k++) {
                out.push(`${keys[k]}=${updates[keys[k]]}`);
            }
        }

        return out.join("\n") + "\n";
    }

    function setSyncHyprland(v: bool) { root.syncHyprland = v; save(); if (v) applyHyprland(); }
    function setSyncGtk(v: bool) { root.syncGtk = v; save(); if (v) applyGtk(); }
    function setSyncQt(v: bool) { root.syncQt = v; save(); if (v) applyQt(); }
    function setAutoWallpaperAccent(v: bool) {
        root.autoWallpaperAccent = v;
        save();
        if (v) requestWallpaperAccent();
    }

    function applyHyprland() {
        const cur = ThemeConfig.current;
        if (!cur) return;
        const accent = String(cur.accent || "#FFAD00");
        const secondary = isLightColor(cur.bg) ? String(cur.text || "#18181B") : "#FFFFFF";
        const inactive = String(cur.bgDivider || "#595959");
        const rad = Math.max(0, Math.min(20, Math.round(Number(cur.radiusS ?? 8))));
        HyprSettings.applyThemeBorders(accent, secondary, inactive, rad);
    }

    property bool _gtkPending: false
    property bool hasAdwGtk3: false
    property string activeGtkTheme: ""

    function _gvariantStr(s: string): string {
        return "'" + String(s || "").replace(/\\/g, "\\\\").replace(/'/g, "\\'") + "'";
    }

    function applyGtk() {
        const cur = ThemeConfig.current;
        if (!cur || !root.homeDir) return;
        if (adwProbeProc.running || gtkProc.running) {
            root._gtkPending = true;
            return;
        }
        const light = isLightColor(cur.bg || "#1B1B1B");
        const target = light ? "adw-gtk3" : "adw-gtk3-dark";
        adwProbeProc.command = [
            "sh", "-c",
            'target="$1"; ' +
            'for d in "$HOME/.themes" "${XDG_DATA_HOME:-$HOME/.local/share}/themes" ' +
            '  /run/current-system/sw/share/themes "/etc/profiles/per-user/${USER:-$(id -un)}/share/themes" ' +
            '  /usr/share/themes; do ' +
            '  [ -f "$d/$target/gtk-3.0/gtk.css" ] && exit 0; ' +
            'done; ' +
            'OLD_IFS="$IFS"; IFS=:; ' +
            'for d in ${XDG_DATA_DIRS:-}; do ' +
            '  [ -n "$d" ] && [ -f "$d/themes/$target/gtk-3.0/gtk.css" ] && exit 0; ' +
            'done; ' +
            'IFS="$OLD_IFS"; exit 1',
            "_",
            target
        ];
        adwProbeProc.running = true;
    }

    function _applyGtkResolved(hasAdw: bool) {
        const cur = ThemeConfig.current;
        if (!cur || !root.homeDir) return;

        // Only select adw-gtk3(-dark) when actually installed; GTK 3 strips the
        // "dark" variant when falling back from a missing theme name, leaving
        // GTK 3 apps (like xdg-desktop-portal-gtk's AppChooser) stuck in light Adwaita.
        const light = isLightColor(cur.bg || "#1B1B1B");
        const gtkTheme = hasAdw ? (light ? "adw-gtk3" : "adw-gtk3-dark") : "Adwaita";
        root.hasAdwGtk3 = hasAdw;
        root.activeGtkTheme = gtkTheme;
        const colorScheme = light ? "prefer-light" : "prefer-dark";
        const accentName = _nearestGnomeAccent(cur.accent || "#FFAD00");
        const pt = _gtkPointSize(cur);
        const uiFont = `${cur.fontFamily || "Fira Sans"} ${pt}`;
        const monoFont = `${cur.monoFamily || "JetBrainsMono Nerd Font"} ${pt}`;

        gtk3CssFile.setText(_buildGtkCss(cur, false));
        gtk4CssFile.setText(_buildGtkCss(cur, true));

        const iniUpdates = {
            "gtk-application-prefer-dark-theme": light ? "false" : "true",
            "gtk-theme-name": gtkTheme,
            "gtk-font-name": uiFont,
            "gtk-icon-theme-name": root.iconTheme
        };
        if (gtk3SettingsFile.loaded || gtk3SettingsMissing) {
            gtk3SettingsFile.setText(_mergeIniSettings(gtk3SettingsFile.text(), iniUpdates));
        }
        if (gtk4SettingsFile.loaded || gtk4SettingsMissing) {
            gtk4SettingsFile.setText(_mergeIniSettings(gtk4SettingsFile.text(), iniUpdates));
        }

        // Prefer `dconf write` because Quickshell's NixOS wrapper does not include
        // system GSettings schema dirs in XDG_DATA_DIRS (so `gsettings` prints "No schemas installed").
        const cmd = [
            "sh", "-c",
            'if command -v dconf >/dev/null 2>&1; then ' +
            '  dconf write /org/gnome/desktop/interface/color-scheme "$1" && ' +
            '  dconf write /org/gnome/desktop/interface/gtk-theme "$2" && ' +
            '  dconf write /org/gnome/desktop/interface/accent-color "$3" && ' +
            '  dconf write /org/gnome/desktop/interface/font-name "$4" && ' +
            '  dconf write /org/gnome/desktop/interface/document-font-name "$4" && ' +
            '  dconf write /org/gnome/desktop/interface/monospace-font-name "$5" && ' +
            '  dconf write /org/gnome/desktop/interface/icon-theme "$6"; ' +
            'elif command -v gsettings >/dev/null 2>&1; then ' +
            '  gsettings set org.gnome.desktop.interface color-scheme "$7" && ' +
            '  gsettings set org.gnome.desktop.interface gtk-theme "$8" && ' +
            '  gsettings set org.gnome.desktop.interface accent-color "$9" && ' +
            '  gsettings set org.gnome.desktop.interface font-name "${10}" && ' +
            '  gsettings set org.gnome.desktop.interface document-font-name "${10}" && ' +
            '  gsettings set org.gnome.desktop.interface monospace-font-name "${11}" && ' +
            '  gsettings set org.gnome.desktop.interface icon-theme "${12}"; ' +
            'fi',
            "_",
            _gvariantStr(colorScheme), _gvariantStr(gtkTheme), _gvariantStr(accentName),
            _gvariantStr(uiFont), _gvariantStr(monoFont), _gvariantStr(root.iconTheme),
            colorScheme, gtkTheme, accentName, uiFont, monoFont, root.iconTheme
        ];
        if (gtkProc.running) {
            root._gtkPending = true;
            return;
        }
        gtkProc.command = cmd;
        gtkProc.running = true;
    }

    property bool _qtPending: false

    function applyQt() {
        ThemeConfig.saveNow();
        if (qtProc.running) {
            root._qtPending = true;
            return;
        }
        root.syncing = true;
        qtProc.running = true;
    }

    function syncNow() {
        const ran = [];
        if (root.syncHyprland) { applyHyprland(); ran.push("Hyprland"); }
        if (root.syncGtk) { applyGtk(); ran.push("GTK"); }
        if (root.syncQt) { applyQt(); ran.push("Qt/KDE"); }
        if (ran.length > 0) {
            root.lastSyncStatus = "Synced " + ran.join(", ") + " at " + Qt.formatTime(new Date(), "HH:mm:ss");
        }
    }

    function forceSyncAll() {
        applyHyprland();
        applyGtk();
        applyQt();
        root.lastSyncStatus = "Synced Hyprland, GTK & Qt/KDE at " + Qt.formatTime(new Date(), "HH:mm:ss");
    }

    // Trigger dominant-color extraction from the current wallpaper via QML Canvas.
    function requestWallpaperAccent() {
        let url = "";
        if (Wallpapers.mode === "image") {
            url = Wallpapers.resolvedSingleImageUrl || "";
        } else if (Wallpapers.mode === "folder") {
            const screens = Quickshell.screens;
            const sn = screens.length > 0 ? screens[0].name : "";
            url = (sn && Wallpapers.screenUrls[sn]) || Wallpapers.current || "";
        } else if (Wallpapers.mode === "solid") {
            const col = String(Wallpapers.solidColor || "#FFAD00");
            finishAccentExtraction(col);
            return;
        } else if (Wallpapers.mode === "animated") {
            const pal = Wallpapers.activePalette();
            if (pal && pal.c1) {
                finishAccentExtraction(pal.c1);
                return;
            }
        }
        if (!url) {
            root.lastSyncStatus = "No static wallpaper available to sample";
            return;
        }
        root.extractImageUrl = url;
        root.extractingAccent = true;
    }

    function finishAccentExtraction(hex: string) {
        root.extractingAccent = false;
        if (!hex || !hex.startsWith("#")) return;
        root.lastExtractedHex = hex;
        ThemeConfig.setSetting("accent", hex);
        root.lastSyncStatus = "Accent matched to wallpaper (" + hex.toUpperCase() + ")";
    }

    function save() {
        store.setText(JSON.stringify({
            syncHyprland: root.syncHyprland,
            syncGtk: root.syncGtk,
            syncQt: root.syncQt,
            autoWallpaperAccent: root.autoWallpaperAccent
        }, null, 2));
    }

    Timer {
        id: syncDebounce
        interval: 450
        onTriggered: root.syncNow()
    }

    Connections {
        target: ThemeConfig
        function onRevisionChanged() {
            if (!ThemeConfig.ready) return;
            if (root.syncHyprland || root.syncGtk || root.syncQt)
                syncDebounce.restart();
        }
    }

    Connections {
        target: Wallpapers
        function onCurrentChanged() {
            if (root.autoWallpaperAccent && Wallpapers.ready)
                accentDebounce.restart();
        }
        function onModeChanged() {
            if (root.autoWallpaperAccent && Wallpapers.ready)
                accentDebounce.restart();
        }
        function onResolvedSingleImageUrlChanged() {
            if (root.autoWallpaperAccent && Wallpapers.ready)
                accentDebounce.restart();
        }
    }

    Timer {
        id: accentDebounce
        interval: 600
        onTriggered: root.requestWallpaperAccent()
    }

    property bool gtk3SettingsMissing: false
    property bool gtk4SettingsMissing: false

    FileView {
        id: gtk3CssFile
        path: root.homeDir ? (root.homeDir + "/.config/gtk-3.0/gtk.css") : ""
        atomicWrites: true
        printErrors: false
    }

    FileView {
        id: gtk4CssFile
        path: root.homeDir ? (root.homeDir + "/.config/gtk-4.0/gtk.css") : ""
        atomicWrites: true
        printErrors: false
    }

    FileView {
        id: gtk3SettingsFile
        path: root.homeDir ? (root.homeDir + "/.config/gtk-3.0/settings.ini") : ""
        atomicWrites: true
        printErrors: false
        onLoadFailed: root.gtk3SettingsMissing = true
    }

    FileView {
        id: gtk4SettingsFile
        path: root.homeDir ? (root.homeDir + "/.config/gtk-4.0/settings.ini") : ""
        atomicWrites: true
        printErrors: false
        onLoadFailed: root.gtk4SettingsMissing = true
    }

    Process {
        id: adwProbeProc
        onExited: code => {
            root._applyGtkResolved(code === 0);
        }
    }

    Process {
        id: gtkProc
        stderr: SplitParser {
            onRead: line => console.warn("[ThemeSync gtk]", line)
        }
        onExited: code => {
            if (code !== 0)
                console.warn("[ThemeSync gtk] exited with code", code);
            if (root._gtkPending) {
                root._gtkPending = false;
                Qt.callLater(() => root.applyGtk());
            }
        }
    }

    Process {
        id: qtProc
        command: [
            "python3",
            root.homeDir + "/.config/qt6ct/make-cosmic-shell-theme.py",
            "--from-theme-json",
            ThemeConfig.stateFile
        ]
        stderr: SplitParser {
            onRead: line => console.warn("[ThemeSync qt]", line)
        }
        onExited: code => {
            root.syncing = false;
            if (code === 0)
                root.lastSyncStatus = "Qt/KDE/Kvantum updated at " + Qt.formatTime(new Date(), "HH:mm:ss");
            else
                console.warn("[ThemeSync qt] exited with code", code);
            if (root._qtPending) {
                root._qtPending = false;
                Qt.callLater(() => root.applyQt());
            }
        }
    }

    FileView {
        id: store
        path: root.stateFile
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && typeof d === "object") {
                    if (d.syncHyprland !== undefined) root.syncHyprland = Boolean(d.syncHyprland);
                    if (d.syncGtk !== undefined) root.syncGtk = Boolean(d.syncGtk);
                    if (d.syncQt !== undefined) root.syncQt = Boolean(d.syncQt);
                    if (d.autoWallpaperAccent !== undefined) root.autoWallpaperAccent = Boolean(d.autoWallpaperAccent);
                }
            } catch (e) {}
        }
    }

    IpcHandler {
        target: "themesync"
        function syncAll(): string {
            root.forceSyncAll();
            return root.lastSyncStatus;
        }
        function syncGtk(): string {
            root.applyGtk();
            return "Synced GTK3/GTK4 CSS, settings.ini & gsettings";
        }
        function syncQt(): string {
            root.applyQt();
            return "Triggered Qt6/Qt5/KDE/Kvantum sync";
        }
        function status(): string {
            return JSON.stringify({
                syncHyprland: root.syncHyprland,
                syncGtk: root.syncGtk,
                syncQt: root.syncQt,
                hasAdwGtk3: root.hasAdwGtk3,
                activeGtkTheme: root.activeGtkTheme,
                syncing: root.syncing,
                lastSyncStatus: root.lastSyncStatus
            });
        }
    }
}
