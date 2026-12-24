pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs

// Notification daemon (replaces dunst / cosmic-notifications).
// Every notification is kept in `history` until dismissed; `toasts` are the ones currently
// shown as pop-ups. Supports Do Not Disturb, Smart Auto-DND (fullscreen & screenshare),
// and per-app mute rules.
Singleton {
    id: root

    readonly property bool dnd: persist.dnd
    property bool autoDndFullscreen: false
    property bool autoDndScreenshare: true
    property var mutedApps: []          // lowercased app names suppressed from toasts
    property var knownApps: []          // app names seen in this/recent sessions
    property real defaultTimeoutSec: 4.5
    property bool _clearing: false
    readonly property var history: _clearing ? [] : (loader.item?.trackedNotifications.values ?? []).slice().reverse()   // newest first
    property var toasts: []
    property var arrival: ({})   // notification id → Date

    readonly property bool fullscreenActive: Hyprland.focusedMonitor?.activeWorkspace?.hasFullscreen ?? false
    readonly property bool smartDndActive: (autoDndFullscreen && fullscreenActive) || (autoDndScreenshare && Privacy.screenActive)
    readonly property string smartDndReason: (autoDndScreenshare && Privacy.screenActive) ? "Screen sharing active"
                                           : (autoDndFullscreen && fullscreenActive) ? "Fullscreen app active" : ""
    readonly property bool effectiveDnd: dnd || smartDndActive

    readonly property bool running: loader.item !== null

    property bool _prefsLoaded: false
    property bool _pendingPrefsSave: false
    property bool _dndChangedPreLoad: false

    function toggleDnd() {
        persist.dnd = !persist.dnd;
        if (!root._prefsLoaded) root._dndChangedPreLoad = true;
        savePrefs();
    }
    function setAutoDndFullscreen(v: bool) { root.autoDndFullscreen = v; savePrefs(); }
    function setAutoDndScreenshare(v: bool) { root.autoDndScreenshare = v; savePrefs(); }
    function setDefaultTimeoutSec(v: real) {
        const clamped = Math.max(2, Math.min(12, Math.round(v * 2) / 2));
        if (root.defaultTimeoutSec === clamped) return;
        root.defaultTimeoutSec = clamped;
        scheduleSavePrefs();
    }

    function isAppMuted(appName: string): bool {
        const key = (appName || "").trim().toLowerCase();
        return key !== "" && root.mutedApps.indexOf(key) >= 0;
    }

    function toggleAppMute(appName: string) {
        const key = (appName || "").trim().toLowerCase();
        if (!key) return;
        const cur = root.mutedApps.slice();
        const idx = cur.indexOf(key);
        if (idx >= 0) cur.splice(idx, 1);
        else cur.push(key);
        root.mutedApps = cur;
        savePrefs();
    }

    function rememberApp(appName: string) {
        const clean = (appName || "").trim();
        if (!clean) return;
        if (!root.knownApps.some(a => a.toLowerCase() === clean.toLowerCase())) {
            root.knownApps = root.knownApps.concat([clean]).sort((a, b) => a.localeCompare(b));
            savePrefs();
        }
    }

    function scheduleSavePrefs() {
        root._pendingPrefsSave = true;
        if (!root._prefsLoaded) return;
        prefsSaveTimer.restart();
    }

    function savePrefs() {
        prefsSaveTimer.stop();
        if (!root._prefsLoaded) {
            root._pendingPrefsSave = true;
            return;
        }
        root._pendingPrefsSave = false;
        prefsStore.setText(JSON.stringify({
            dnd: root.dnd,
            autoDndFullscreen: root.autoDndFullscreen,
            autoDndScreenshare: root.autoDndScreenshare,
            mutedApps: root.mutedApps,
            knownApps: root.knownApps,
            defaultTimeoutSec: root.defaultTimeoutSec
        }, null, 2));
    }

    Timer {
        id: prefsSaveTimer
        interval: 300
        repeat: false
        onTriggered: root.savePrefs()
    }

    Component.onDestruction: {
        if (root._prefsLoaded && (prefsSaveTimer.running || root._pendingPrefsSave)) {
            root.savePrefs();
        }
    }

    FileView {
        id: prefsStore
        path: Quickshell.statePath("notifs-config.json")
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && typeof d === "object") {
                    if (d.dnd !== undefined && !root._dndChangedPreLoad) persist.dnd = Boolean(d.dnd);
                    if (d.autoDndFullscreen !== undefined) root.autoDndFullscreen = Boolean(d.autoDndFullscreen);
                    if (d.autoDndScreenshare !== undefined) root.autoDndScreenshare = Boolean(d.autoDndScreenshare);
                    if (Array.isArray(d.mutedApps)) root.mutedApps = d.mutedApps.map(s => String(s).toLowerCase());
                    if (Array.isArray(d.knownApps)) {
                        const merged = d.knownApps.map(s => String(s));
                        for (const a of root.knownApps) {
                            if (!merged.some(m => m.toLowerCase() === a.toLowerCase())) merged.push(a);
                        }
                        root.knownApps = merged.sort((a, b) => a.localeCompare(b));
                    }
                    if (d.defaultTimeoutSec !== undefined) root.defaultTimeoutSec = Math.max(2, Math.min(12, Number(d.defaultTimeoutSec) || 4.5));
                }
            } catch (e) {
                console.warn("Notifs: failed to parse", prefsStore.path, e);
            }
            root._prefsLoaded = true;
            root._dndChangedPreLoad = false;
            if (root._pendingPrefsSave) root.savePrefs();
        }
        onLoadFailed: {
            root._prefsLoaded = true;
            root._dndChangedPreLoad = false;
            if (root._pendingPrefsSave) root.savePrefs();
        }
    }

    function removeToast(n) {
        root.toasts = root.toasts.filter(t => t !== n);
    }
    // Toast timed out: drop transient notifications, keep the rest in history.
    function toastTimedOut(n) {
        removeToast(n);
        if (n.transient) n.expire();
    }
    function dismiss(n) {
        removeToast(n);
        n.dismiss();
    }
    function dismissGroup(appKey: string) {
        const key = (appKey || "Notification").trim().toLowerCase();
        const matches = root.history.filter(n => ((n.appName || "Notification").trim().toLowerCase()) === key);
        for (const n of matches) {
            removeToast(n);
            n.dismiss();
        }
    }
    function sendReply(n, replyText: string) {
        const msg = (replyText || "").trim();
        if (!n || !msg || !n.hasInlineReply) return;
        n.sendInlineReply(msg);
        dismiss(n);
    }
    function clearAll() {
        const list = root.history;
        root._clearing = true;
        try {
            for (const n of list) n.dismiss();
        } finally {
            root._clearing = false;
        }
        root.toasts = [];
    }

    // Focus matching Hyprland window (or open referenced file path) when a notification is clicked.
    function focusAppOrPath(n) {
        const entry = (n.desktopEntry || "").trim();
        const appName = (n.appName || "").trim();
        const icon = (n.appIcon || "").trim();
        const body = (n.body || "").trim();
        const summary = (n.summary || "").trim();

        Quickshell.execDetached([
            "python3", "-c",
            `
import json, os, re, subprocess, sys
entry, app_name, icon, summary, body = sys.argv[1:6]

# 1. Try to find and focus a matching Hyprland window
try:
    out = subprocess.check_output(["hyprctl", "clients", "-j"], text=True, timeout=2)
    clients = json.loads(out)
except Exception:
    clients = []

candidates = []
for s in (entry, app_name, icon):
    s_clean = s.lower().strip()
    if s_clean:
        candidates.append(s_clean)
        # Also last segment of reverse-DNS desktop entry (e.g. org.gnome.Calendar -> calendar)
        if "." in s_clean:
            candidates.append(s_clean.split(".")[-1])

aliases = {
    "brave": ["brave-browser", "brave"],
    "discord": ["discord", "vesktop", "webcord"],
    "telegram": ["org.telegram.desktop", "telegramdesktop"],
    "spotify": ["spotify"],
    "files": ["org.gnome.nautilus", "nautilus", "thunar"],
    "calendar": ["org.gnome.calendar"],
}
for c in list(candidates):
    for k, vals in aliases.items():
        if k in c:
            candidates.extend(vals)

best_addr = None
for cl in clients:
    if not cl.get("mapped") or cl.get("hidden"):
        continue
    w_class = (cl.get("class") or "").lower()
    w_init = (cl.get("initialClass") or "").lower()
    w_title = (cl.get("title") or "").lower()
    for cand in candidates:
        if not cand or cand in ("notify-send", "notification", "quickshell"):
            continue
        if cand == w_class or cand == w_init or cand in w_class or (w_class and w_class in cand):
            best_addr = cl.get("address")
            break
    if best_addr:
        break

if best_addr and re.fullmatch(r"0x[0-9a-fA-F]+", str(best_addr)):
    subprocess.run(["hyprctl", "dispatch", f'hl.dsp.focus({{ window = "address:{best_addr}" }})'], timeout=2)
    sys.exit(0)

# 2. Only auto-open local file paths from trusted internal shell/system notification sources,
#    canonicalized via realpath and confined to media/screenshot/removable-drive directories.
trusted_senders = {"screenshot", "screen recorder", "removable storage", "capture"}
if app_name.lower().strip() in trusted_senders:
    home_real = os.path.realpath(os.path.expanduser("~"))
    user = os.environ.get("USER") or ""
    allowed_roots = [
        os.path.realpath(os.path.join(home_real, "Pictures")),
        os.path.realpath(os.path.join(home_real, "Videos")),
    ]
    if user:
        allowed_roots.append(os.path.realpath(os.path.join("/run/media", user)))
    path_re = re.compile(r'(/home/[^\\s()<>"\\x27]+|/run/media/[^\\s()<>"\\x27]+)')
    blocked_ext = {".desktop", ".sh", ".bash", ".zsh", ".fish", ".py", ".pl", ".rb", ".exe", ".appimage"}
    for text in (body, summary):
        m = path_re.search(text)
        if not m:
            continue
        real_p = os.path.realpath(m.group(1))
        if not os.path.exists(real_p):
            continue
        if any(real_p == r or real_p.startswith(r + os.sep) for r in allowed_roots):
            _, ext = os.path.splitext(real_p.lower())
            if ext not in blocked_ext:
                subprocess.Popen(["xdg-open", real_p])
                sys.exit(0)
`,
            entry, appName, icon, summary, body
        ]);
    }

    // Clicking a notification runs its default action (if any), focuses the source app/window,
    // closes the notification center popup if open, and dismisses the notification.
    function activate(n) {
        if (!n) return;
        Popups.close();
        const def = n.actions.find(a => a.identifier === "default")
                 || (n.actions.length === 1 ? n.actions[0] : null);
        if (def) def.invoke();
        focusAppOrPath(n);
        dismiss(n);
    }

    // Invoke a specific action button on a notification and focus its app window.
    function invokeAction(n, action) {
        if (!n || !action) return;
        Popups.close();
        action.invoke();
        focusAppOrPath(n);
        dismiss(n);
    }

    // Seconds the toast stays up before fading out (0 = persistent until dismissed).
    // Per freedesktop spec, critical notifications do not auto-expire unless an explicit
    // positive expireTimeout was requested by the sender.
    function timeoutFor(n): real {
        if (!n) return root.defaultTimeoutSec;
        let t = n.expireTimeout;
        if (n.urgency === NotificationUrgency.Critical) {
            if (t <= 0) return 0;
            if (t > 100) t = t / 1000.0;
            return Math.max(3.0, t);
        }
        if (t <= 0) return root.defaultTimeoutSec;
        // FreeDesktop expire_timeout is sometimes passed in milliseconds (e.g. 5000)
        if (t > 100) t = t / 1000.0;
        return Math.max(3.0, Math.min(t, Math.max(6.0, root.defaultTimeoutSec)));
    }

    function timeText(n): string {
        const t = root.arrival[n.id];
        if (!t) return "";
        const min = Math.floor((Date.now() - t.getTime()) / 60000);
        if (min < 1) return "now";
        if (min < 60) return min + " min ago";
        return Qt.formatTime(t, "HH:mm");
    }

    // The application's own icon (ignores the notification image), for group headers.
    function appIconSource(n): string {
        const i = n?.appIcon || n?.desktopEntry || "";
        if (i === "") return "";
        if (i.startsWith("/")) return "file://" + i;
        if (i.startsWith("file://") || i.startsWith("image://")) return i;
        return Quickshell.iconPath(i, true);
    }

    function iconSource(n): string {
        // Never load notification images over the network (see Media.artUrl).
        if (n.image && !/^https?:\/\//i.test(n.image)) return n.image;
        const i = n.appIcon || n.desktopEntry || "";
        if (i === "") return "";
        if (i.startsWith("/")) return "file://" + i;
        if (i.startsWith("file://") || i.startsWith("image://")) return i;
        return Quickshell.iconPath(i, true);
    }

    PersistentProperties {
        id: persist
        reloadableId: "hcs-notifs"
        property bool dnd: false
    }

    // HCS_NO_NOTIFY=1 skips the server so another daemon can keep the D-Bus name.
    LazyLoader {
        id: loader
        active: Config.notificationsEnabled

        NotificationServer {
            keepOnReload: true
            persistenceSupported: true
            bodySupported: true
            bodyMarkupSupported: true
            bodyHyperlinksSupported: true
            actionsSupported: true
            actionIconsSupported: true
            inlineReplySupported: true
            imageSupported: true

            onNotification: n => {
                n.tracked = true;
                const a = Object.assign({}, root.arrival);
                a[n.id] = new Date();
                root.arrival = a;
                root.rememberApp(n.appName);
                const critical = n.urgency === NotificationUrgency.Critical;
                const suppressed = !critical && (root.effectiveDnd || root.isAppMuted(n.appName));
                if (!suppressed) {
                    root.toasts = [n].concat(root.toasts.filter(t => t.id !== n.id)).slice(0, 5);
                    SoundCues.playNotification();
                }
                const notifId = n.id;
                n.closed.connect(() => {
                    root.removeToast(n);
                    if (root.arrival[notifId] !== undefined) {
                        const next = Object.assign({}, root.arrival);
                        delete next[notifId];
                        root.arrival = next;
                    }
                });
            }
        }
    }
}
