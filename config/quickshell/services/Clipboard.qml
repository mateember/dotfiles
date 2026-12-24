pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// cliphist-backed clipboard history with:
// - Pinned favorite text snippets (persisted independently; preserved across Wipe)
// - Pause History toggle (stops Wayland clipboard watchers immediately)
// - Secret Hygiene toggle (auto-skips copies flagged with x-kde-passwordManagerHint
//   or made while Bitwarden / KeePassXC / 1Password / Proton Pass is focused)
Singleton {
    id: root

    readonly property string pinsFile: Quickshell.statePath("clipboard-pins.json")
    readonly property string configFile: Quickshell.statePath("clipboard-config.json")

    property var entries: []             // [{ id, text, isImage }]
    property var pins: []                // [{ id, text }]
    property bool paused: false
    property bool skipPasswordManagers: true
    readonly property bool loading: list.running

    // Inline secret-hygiene guard for wl-paste --watch (text & image):
    // Checks Wayland password-manager MIME hint (with timeout) AND focused Hyprland window class/initialClass
    // (not window title, avoiding false positives on browser tabs/docs mentioning password managers).
    readonly property string storeGuardCmd:
        "if [ \"$1\" = \"1\" ]; then " +
        "  timeout 1 wl-paste --list-types < /dev/null 2>/dev/null | grep -qiE 'passwordManagerHint|password-manager' && exit 0; " +
        "  cls=$(timeout 1 hyprctl activewindow -j < /dev/null 2>/dev/null | jq -r '(.class // \"\") + \" \" + (.initialClass // \"\")' 2>/dev/null | tr '[:upper:]' '[:lower:]'); " +
        "  printf '%s' \"$cls\" | grep -qE 'bitwarden|keepassxc|1password|proton.?pass|vaultwarden|enpass' && exit 0; " +
        "fi; " +
        "cliphist store"

    function refresh() {
        list.running = true;
    }

    function copy(id: string) {
        Quickshell.execDetached(["sh", "-c", 'cliphist decode -- "$1" | wl-copy', "sh", id]);
    }

    function copyPin(text: string) {
        if (!text) return;
        // Pass pinned snippet via stdin (never CLI argv, avoiding /proc/<pid>/cmdline exposure & E2BIG).
        pinCopyProc.queuedText = text;
        if (!pinCopyProc.running) {
            pinCopyProc.stdinEnabled = true;
            pinCopyProc.running = true;
        }
    }

    function remove(id: string) {
        const cleanId = String(id || "");
        if (!/^\d+$/.test(cleanId)) return;
        const thumb = Quickshell.cachePath("clipboard/" + cleanId + ".png");
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\t\\n" "$1" | cliphist delete; rm -f -- "$2"', "sh", cleanId, thumb]);
        root.entries = root.entries.filter(e => e.id !== cleanId);
    }

    // Wipes cliphist history and cached image thumbnails while preserving all pinned snippets.
    function wipe() {
        const cacheDir = Quickshell.cachePath("clipboard");
        Quickshell.execDetached(["sh", "-c", 'cliphist wipe; rm -rf -- "$1"', "sh", cacheDir]);
        root.entries = [];
    }

    function _matchesPin(pinText: string, previewText: string): bool {
        const normPin = String(pinText || "").trim().replace(/\s+/g, " ");
        const normPreview = String(previewText || "").trim().replace(/\s+/g, " ");
        if (!normPin || !normPreview) return false;
        if (normPin === normPreview) return true;
        // cliphist truncates previews longer than -preview-width (default 100) with a trailing "…".
        if (normPreview.endsWith("…") && normPreview.length >= 100) {
            const prefix = normPreview.slice(0, -1).replace(/\s+$/, "");
            return prefix.length > 0 && normPin.length > prefix.length && normPin.startsWith(prefix);
        }
        return false;
    }

    function isPinnedPreview(previewText: string): bool {
        if (!String(previewText || "").trim()) return false;
        return root.pins.some(p => _matchesPin(p.text, previewText));
    }

    function pinEntry(entry) {
        if (!entry || entry.isImage) return;
        // If already pinned, unpin matching item.
        const existing = root.pins.find(p => _matchesPin(p.text, entry.text));
        if (existing) {
            unpin(existing.id);
            return;
        }
        // Decode full text from cliphist so multiline snippets pin completely.
        pinDecodeProc.enqueue(entry.id, entry.text);
    }

    function addPinText(fullText: string) {
        const clean = String(fullText || "");
        if (clean.trim() === "") return;
        if (root.pins.some(p => p.text === clean)) return;
        const item = { id: String(Date.now()) + "-" + Math.floor(Math.random() * 10000), text: clean };
        root.pins = [item].concat(root.pins);
        savePins();
    }

    function unpin(pinId: string) {
        root.pins = root.pins.filter(p => p.id !== pinId);
        savePins();
    }

    function togglePaused() {
        root.paused = !root.paused;
        saveConfig();
    }

    function toggleSkipPasswordManagers() {
        root.skipPasswordManagers = !root.skipPasswordManagers;
        saveConfig();
    }

    function savePins() {
        pinsStore.setText(JSON.stringify(root.pins, null, 2));
    }

    function saveConfig() {
        cfgStore.setText(JSON.stringify({
            paused: root.paused,
            skipPasswordManagers: root.skipPasswordManagers
        }, null, 2));
    }

    // Clean up any legacy bare `wl-paste --type ... --watch cliphist store` from before
    // Clipboard.qml managed the watchers directly.
    Process {
        id: legacyCleanup
        running: true
        command: ["sh", "-c", "pkill -f '^wl-paste --type (text|image) --watch cliphist store$' 2>/dev/null || true"]
        onExited: root._watchersReady = true
    }
    property bool _watchersReady: false
    property bool _restartingWatchers: false

    // Managed text clipboard watcher (auto-stops when paused, restarts cleanly if secret hygiene changes)
    Process {
        id: textWatcher
        running: root._watchersReady && !root.paused && !root._restartingWatchers
        command: ["wl-paste", "--type", "text", "--watch", "sh", "-c", root.storeGuardCmd, "sh", root.skipPasswordManagers ? "1" : "0"]
    }

    // Managed image clipboard watcher (also respects secret hygiene for 2FA QR codes / password manager images)
    Process {
        id: imageWatcher
        running: root._watchersReady && !root.paused && !root._restartingWatchers
        command: ["wl-paste", "--type", "image", "--watch", "sh", "-c", root.storeGuardCmd, "sh", root.skipPasswordManagers ? "1" : "0"]
    }

    // Restart watchers declaratively when skipPasswordManagers changes (preserving the running binding).
    onSkipPasswordManagersChanged: {
        if (root._watchersReady && !root.paused) {
            root._restartingWatchers = true;
            watcherRestartTimer.restart();
        }
    }
    Timer {
        id: watcherRestartTimer
        interval: 80
        onTriggered: root._restartingWatchers = false
    }

    Process {
        id: pinCopyProc
        property string queuedText: ""
        command: ["wl-copy"]
        onStarted: {
            const t = queuedText;
            queuedText = "";
            if (t !== "") write(t);
            stdinEnabled = false;
        }
        onExited: {
            if (queuedText !== "") {
                stdinEnabled = true;
                running = true;
            }
        }
    }

    Process {
        id: pinDecodeProc
        property var queue: []
        property string pendingFallback: ""
        function enqueue(id: string, fallback: string) {
            queue.push({ id: id, fallback: fallback });
            if (!running) startNext();
        }
        function startNext() {
            if (queue.length === 0) return;
            const job = queue.shift();
            pendingFallback = job.fallback;
            command = ["cliphist", "decode", "--", job.id];
            running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const decoded = text;
                root.addPinText(decoded !== "" ? decoded : pinDecodeProc.pendingFallback);
            }
        }
        onExited: startNext()
    }

    Process {
        id: list
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.entries = text.split("\n").filter(l => l.includes("\t")).map(l => {
                    const tab = l.indexOf("\t");
                    const t = l.slice(tab + 1);
                    return { id: l.slice(0, tab), text: t, isImage: t.startsWith("[[ binary data") };
                });
            }
        }
    }

    FileView {
        id: pinsStore
        path: root.pinsFile
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (Array.isArray(d)) root.pins = d;
            } catch (e) {}
        }
    }

    FileView {
        id: cfgStore
        path: root.configFile
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && typeof d === "object") {
                    if (d.paused !== undefined) root.paused = Boolean(d.paused);
                    if (d.skipPasswordManagers !== undefined) root.skipPasswordManagers = Boolean(d.skipPasswordManagers);
                }
            } catch (e) {}
        }
    }
}
