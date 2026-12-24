pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// System management backend for HCS Settings (pure QML + direct native CLI/FileView,
// zero external scripts):
// - About / hardware / NixOS summary
// - Lenovo IdeaPad Battery Conservation Mode
// - Tailscale status & exit-node switcher
// - Default applications (`xdg-mime`)
// - XDG Autostart entries
// - User systemd services (`systemctl --user`)
// - Date/time & timezone (`timedatectl`)
Singleton {
    id: root

    // ---- About & Hardware ----
    property string osName: "NixOS"
    property string nixosGeneration: ""
    property string kernel: ""
    property string hostname: ""
    property string cpuModel: ""
    property string gpuModel: ""
    property string ramTotal: ""
    property string diskUsage: ""
    property string hyprlandVersion: ""
    property string quickshellVersion: ""
    property string uptimeText: ""

    // ---- IdeaPad Battery Conservation Mode ----
    readonly property string conservationPath: "/sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode"
    property bool conservationAvailable: false
    property bool conservationEnabled: false
    property bool conservationBusy: false
    property string conservationError: ""

    // ---- Tailscale ----
    property bool tailscaleAvailable: false
    property bool tailscaleRunning: false
    property string tailscaleSelfName: ""
    property string tailscaleSelfIp: ""
    property string tailscaleActiveExitId: ""
    property string tailscaleActiveExitName: ""
    property var tailscaleExitNodes: []   // [{ id, name, dnsName, online, active }]
    property bool tailscaleBusy: false
    property string tailscaleError: ""

    // ---- Date & Time ----
    property string timezone: ""
    property bool ntpEnabled: true
    property bool ntpSynced: true
    property string clockFormat: persistClock.format
    property bool clockUse24h: persistClock.use24h
    property bool clockShowSeconds: persistClock.showSeconds
    property bool clockShowDate: persistClock.showDate

    // ---- Default Apps ----
    readonly property var defaultRoles: [
        {
            id: "browser",
            label: "Web Browser",
            icon: "public",
            summary: "HTTP/HTTPS links, HTML & XHTML files",
            mime: "x-scheme-handler/https",
            matchMimes: ["x-scheme-handler/https", "x-scheme-handler/http"],
            preferCategories: ["WebBrowser"],
            extraMimes: [
                "x-scheme-handler/http",
                "text/html",
                "application/xhtml+xml",
                "application/xhtml_xml",
                "application/x-extension-htm",
                "application/x-extension-html",
                "application/x-extension-shtml",
                "application/x-extension-xhtml",
                "application/x-extension-xht",
                "x-scheme-handler/about",
                "x-scheme-handler/unknown"
            ],
            optionalMimes: [
                "x-scheme-handler/ftp",
                "application/rss+xml",
                "application/rdf+xml",
                "application/vnd.mozilla.xul+xml",
                "text/mml"
            ]
        },
        {
            id: "pdf",
            label: "PDF Viewer",
            icon: "picture_as_pdf",
            summary: "PDF & compressed PDF documents",
            mime: "application/pdf",
            matchMimes: ["application/pdf"],
            preferCategories: ["Viewer", "Office"],
            extraMimes: [
                "application/x-pdf",
                "application/x-bzpdf",
                "application/x-gzpdf",
                "application/x-xzpdf",
                "application/x-wwf"
            ],
            optionalMimes: [
                "application/postscript",
                "application/x-gzpostscript",
                "application/x-bzpostscript",
                "application/oxps",
                "application/vnd.ms-xpsdocument",
                "image/vnd.djvu"
            ]
        },
        {
            id: "files",
            label: "File Manager",
            icon: "folder",
            summary: "Folders & local file locations",
            mime: "inode/directory",
            matchMimes: ["inode/directory"],
            preferCategories: ["FileManager"],
            extraMimes: [
                "x-scheme-handler/file"
            ],
            optionalMimes: [
                "application/x-gnome-saved-search"
            ]
        },
        {
            id: "editor",
            label: "Text Editor",
            icon: "edit_note",
            summary: "Plain text, Markdown, JSON, YAML, scripts & code",
            mime: "text/plain",
            matchMimes: ["text/plain"],
            preferCategories: ["TextEditor", "IDE", "Development"],
            extraMimes: [
                "application/x-zerosize",
                "text/markdown",
                "text/x-markdown",
                "application/json",
                "text/yaml",
                "application/x-yaml",
                "application/yaml",
                "application/toml",
                "text/x-toml",
                "text/csv",
                "text/xml",
                "application/xml",
                "text/x-log",
                "text/x-ini",
                "text/x-patch",
                "text/x-diff",
                "text/x-shellscript",
                "application/x-shellscript",
                "text/x-python",
                "text/x-csrc",
                "text/x-chdr",
                "text/x-c++src",
                "text/x-c++hdr",
                "text/x-makefile",
                "text/css",
                "text/javascript",
                "application/javascript",
                "text/x-lua",
                "text/x-nix"
            ],
            extraPrefix: "text/",
            excludeExtras: ["text/html", "text/calendar", "text/vcard", "text/x-vcard", "text/directory", "text/mml"]
        },
        {
            id: "image",
            label: "Image Viewer",
            icon: "image",
            summary: "PNG, JPEG, WebP, GIF, SVG, AVIF, HEIF, BMP, TIFF…",
            mime: "image/png",
            matchMimes: ["image/png", "image/jpeg"],
            preferCategories: ["Viewer", "Photography", "Graphics"],
            extraMimes: [
                "image/jpeg",
                "image/webp",
                "image/x-webp",
                "image/gif",
                "image/bmp",
                "image/tiff",
                "image/svg+xml",
                "image/avif",
                "image/heif",
                "image/heic",
                "image/jxl",
                "image/x-icon",
                "image/vnd.microsoft.icon",
                "image/x-tga",
                "image/x-portable-pixmap",
                "image/x-portable-bitmap",
                "image/x-portable-graymap",
                "image/x-portable-anymap",
                "image/jp2"
            ],
            extraPrefix: "image/",
            excludeExtras: ["image/vnd.djvu", "image/vnd.adobe.photoshop", "image/x-psd", "image/x-psb", "image/x-xcf"]
        },
        {
            id: "video",
            label: "Video Player",
            icon: "movie",
            summary: "MP4, MKV, WebM, MOV, AVI, FLV, MPEG, Ogg…",
            mime: "video/mp4",
            matchMimes: ["video/mp4", "video/x-matroska", "video/webm"],
            preferCategories: ["Video", "Player"],
            extraMimes: [
                "video/x-matroska",
                "application/x-matroska",
                "video/webm",
                "video/quicktime",
                "video/x-msvideo",
                "video/avi",
                "video/x-flv",
                "video/mpeg",
                "video/ogg",
                "video/x-ogm+ogg",
                "video/x-theora+ogg",
                "video/x-ms-wmv",
                "video/x-m4v",
                "video/3gpp",
                "video/3gpp2",
                "video/mp2t",
                "video/x-ms-asf"
            ],
            extraPrefix: "video/"
        },
        {
            id: "audio",
            label: "Audio Player",
            icon: "music_note",
            summary: "MP3, FLAC, Ogg, Opus, M4A, AAC, WAV & playlists",
            mime: "audio/mpeg",
            matchMimes: ["audio/mpeg", "audio/flac", "audio/ogg"],
            preferCategories: ["Audio", "Music", "Player"],
            extraMimes: [
                "audio/mp3",
                "audio/flac",
                "audio/x-flac",
                "audio/ogg",
                "audio/opus",
                "audio/vorbis",
                "audio/x-vorbis+ogg",
                "audio/mp4",
                "audio/x-m4a",
                "audio/m4a",
                "audio/aac",
                "audio/x-aac",
                "audio/wav",
                "audio/x-wav",
                "audio/webm",
                "audio/x-ms-wma",
                "audio/x-ape",
                "audio/x-wavpack",
                "audio/aiff",
                "audio/x-aiff",
                "audio/mpegurl",
                "audio/x-mpegurl",
                "application/ogg"
            ],
            extraPrefix: "audio/"
        },
        {
            id: "archive",
            label: "Archive Manager",
            icon: "folder_zip",
            summary: "ZIP, TAR, GZ, BZ2, XZ, ZSTD, 7z & RAR archives",
            mime: "application/zip",
            matchMimes: ["application/zip", "application/x-tar"],
            preferCategories: ["Archiving", "Compression"],
            extraMimes: [
                "application/x-tar",
                "application/gzip",
                "application/x-gzip",
                "application/x-compressed-tar",
                "application/x-bzip2",
                "application/x-bzip-compressed-tar",
                "application/x-bzip2-compressed-tar",
                "application/x-xz",
                "application/x-xz-compressed-tar",
                "application/zstd",
                "application/x-zstd-compressed-tar",
                "application/x-7z-compressed",
                "application/vnd.rar",
                "application/x-rar",
                "application/x-rar-compressed"
            ]
        },
        {
            id: "mail",
            label: "Email Client",
            icon: "mail",
            summary: "mailto: links & .eml email messages",
            mime: "x-scheme-handler/mailto",
            matchMimes: ["x-scheme-handler/mailto"],
            preferCategories: ["Email"],
            extraMimes: [
                "message/rfc822"
            ]
        }
    ]
    property var defaultAppMap: ({})       // roleId -> desktopFile (e.g. "ardia.desktop")
    property var defaultAppCoverage: ({})  // roleId -> { matched, total }
    property var roleHandlers: ({})        // roleId -> [{ desktopFile, name, genericName, comment, icon, noDisplay, preferred }]
    property var desktopAppsCatalog: []    // all visible installed desktop entries sorted by name
    property var desktopMetaMap: ({})      // desktopFile -> { desktopFile, name, genericName, comment, icon, noDisplay, mimes }
    property bool defaultAppsLoading: false
    property string defaultAppsStatus: ""
    property var _mimeSetQueue: []

    // ---- Autostart Entries ----
    property var autostartApps: []       // [{ file, name, exec, enabled, system, path }]
    property bool autostartLoading: false

    // ---- User Systemd Services ----
    property var userServices: []        // [{ unit, load, active, sub, description }]
    property bool servicesLoading: false
    property string serviceJournalUnit: ""
    property string serviceJournalText: ""

    // ---- Clock Format Persistence ----
    function rebuildClockFormat() {
        const timePart = root.clockUse24h
            ? (root.clockShowSeconds ? "HH:mm:ss" : "HH:mm")
            : (root.clockShowSeconds ? "h:mm:ss AP" : "h:mm AP");
        persistClock.format = root.clockShowDate ? ("ddd, MMM d, " + timePart) : timePart;
        clockStore.setText(JSON.stringify({
            use24h: persistClock.use24h,
            showSeconds: persistClock.showSeconds,
            showDate: persistClock.showDate,
            format: persistClock.format
        }));
    }

    function setClockUse24h(v: bool) { persistClock.use24h = v; rebuildClockFormat(); }
    function setClockShowSeconds(v: bool) { persistClock.showSeconds = v; rebuildClockFormat(); }
    function setClockShowDate(v: bool) { persistClock.showDate = v; rebuildClockFormat(); }

    QtObject {
        id: persistClock
        property bool use24h: true
        property bool showSeconds: false
        property bool showDate: true
        property string format: "ddd, MMM d, HH:mm"
    }

    FileView {
        id: clockStore
        path: Quickshell.statePath("clock-config.json")
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && typeof d === "object") {
                    if (d.use24h !== undefined) persistClock.use24h = Boolean(d.use24h);
                    if (d.showSeconds !== undefined) persistClock.showSeconds = Boolean(d.showSeconds);
                    if (d.showDate !== undefined) persistClock.showDate = Boolean(d.showDate);
                    if (d.format) persistClock.format = String(d.format);
                }
            } catch (e) {}
        }
    }

    // ---- IdeaPad Conservation Mode ----
    FileView {
        id: conservationFile
        path: root.conservationPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.conservationAvailable = true;
            root.conservationEnabled = text().trim() === "1";
        }
        onLoadFailed: root.conservationAvailable = false
    }

    function refreshConservation() {
        conservationFile.reload();
    }

    function setConservationMode(on: bool) {
        if (!root.conservationAvailable || root.conservationBusy) return;
        root.conservationBusy = true;
        root.conservationError = "";
        const val = on ? "1" : "0";
        conservationProc.command = [
            "sh", "-c",
            "printf '%s\\n' \"$1\" | sudo -n tee \"$2\" >/dev/null 2>&1 || printf '%s\\n' \"$1\" | pkexec tee \"$2\" >/dev/null",
            "sh", val, root.conservationPath
        ];
        conservationProc.running = true;
    }

    Process {
        id: conservationProc
        property string _errBuf: ""
        property bool _exited: false
        property bool _stderrDone: false
        property int _exitCode: 0
        function tryFinalize() {
            if (!_exited || !_stderrDone) return;
            root.conservationBusy = false;
            if (_exitCode === 0 || _exitCode === 126) root.conservationError = "";
            else if (_errBuf && !_errBuf.includes("Request dismissed")) root.conservationError = _errBuf;
            conservationFile.reload();
        }
        onStarted: { _errBuf = ""; _exited = false; _stderrDone = false; _exitCode = 0; }
        stderr: StdioCollector {
            onStreamFinished: {
                conservationProc._errBuf = text.trim();
                conservationProc._stderrDone = true;
                conservationProc.tryFinalize();
            }
        }
        onExited: code => {
            _exitCode = code;
            _exited = true;
            tryFinalize();
        }
    }

    // ---- Tailscale ----
    function refreshTailscale() {
        if (!tsStatusProc.running) tsStatusProc.running = true;
    }

    function setTailscaleExitNode(nodeNameOrEmpty: string) {
        if (root.tailscaleBusy) return;
        root.tailscaleBusy = true;
        root.tailscaleError = "";
        const target = String(nodeNameOrEmpty || "");
        tsSetProc.command = [
            "sh", "-c",
            "err=$(tailscale set --exit-node=\"$1\" 2>&1) && exit 0; " +
            "rc=$?; " +
            "if printf '%s' \"$err\" | grep -qiE 'access denied|permission denied|must be run as root|operator|not permitted'; then " +
            "  sudo -n tailscale set --exit-node=\"$1\" 2>/dev/null || pkexec tailscale set --exit-node=\"$1\"; " +
            "  exit $?; " +
            "fi; " +
            "printf '%s\\n' \"$err\" >&2; exit $rc",
            "sh", target
        ];
        tsSetProc.running = true;
    }

    Process {
        id: tsStatusProc
        command: ["timeout", "4", "tailscale", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim());
                    root.tailscaleAvailable = true;
                    root.tailscaleRunning = (d.BackendState === "Running");
                    const self = d.Self || {};
                    root.tailscaleSelfName = self.HostName || "";
                    root.tailscaleSelfIp = (Array.isArray(self.TailscaleIPs) && self.TailscaleIPs.length > 0) ? self.TailscaleIPs[0] : "";

                    const nodes = [];
                    let activeId = "";
                    let activeName = "";
                    const peers = d.Peer || {};
                    for (const k in peers) {
                        const p = peers[k];
                        if (!p) continue;
                        if (p.ExitNodeOption || p.ExitNode) {
                            const name = p.HostName || (p.DNSName || "").split(".")[0] || k;
                            const isAct = Boolean(p.ExitNode);
                            if (isAct) { activeId = p.ID || k; activeName = name; }
                            nodes.push({
                                id: p.ID || k,
                                name: name,
                                dnsName: (p.DNSName || "").replace(/\.$/, ""),
                                ip: (Array.isArray(p.TailscaleIPs) && p.TailscaleIPs.length > 0) ? p.TailscaleIPs[0] : "",
                                online: Boolean(p.Online),
                                active: isAct
                            });
                        }
                    }
                    nodes.sort((a, b) => (b.active - a.active) || (b.online - a.online) || a.name.localeCompare(b.name));
                    root.tailscaleExitNodes = nodes;
                    root.tailscaleActiveExitId = activeId;
                    root.tailscaleActiveExitName = activeName;
                } catch (e) {}
            }
        }
        onExited: code => {
            if (code === 127) root.tailscaleAvailable = false;
        }
    }

    Process {
        id: tsSetProc
        property string _errBuf: ""
        property bool _exited: false
        property bool _stderrDone: false
        property int _exitCode: 0
        function tryFinalize() {
            if (!_exited || !_stderrDone) return;
            root.tailscaleBusy = false;
            if (_exitCode === 0) root.tailscaleError = "";
            else if (_errBuf) root.tailscaleError = _errBuf;
            refreshTailscale();
        }
        onStarted: { _errBuf = ""; _exited = false; _stderrDone = false; _exitCode = 0; }
        stderr: StdioCollector {
            onStreamFinished: {
                tsSetProc._errBuf = text.trim();
                tsSetProc._stderrDone = true;
                tsSetProc.tryFinalize();
            }
        }
        onExited: code => {
            _exitCode = code;
            _exited = true;
            tryFinalize();
        }
    }

    // ---- Date & Time (`timedatectl show`) ----
    function refreshTimeInfo() {
        if (!timeProc.running) timeProc.running = true;
    }

    Process {
        id: timeProc
        command: ["timeout", "3", "timedatectl", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.split("\n")) {
                    const eq = line.indexOf("=");
                    if (eq <= 0) continue;
                    const k = line.slice(0, eq).trim();
                    const v = line.slice(eq + 1).trim();
                    if (k === "Timezone") root.timezone = v;
                    else if (k === "NTP") root.ntpEnabled = (v === "yes");
                    else if (k === "NTPSynchronized") root.ntpSynced = (v === "yes");
                }
            }
        }
    }

    // ---- Default Apps (`mimeapps.list` + desktop entry MIME scanning) ----
    function mimesForRole(roleId: string, desktopId: string): var {
        const role = defaultRoles.find(r => r.id === roleId);
        if (!role) return [];
        const seen = {};
        const out = [];
        const pushMime = m => {
            const s = String(m || "").trim();
            if (!s || s.includes("*") || !/^[A-Za-z0-9.+_-]+\/[A-Za-z0-9.+_-]+$/.test(s)) return;
            if (!seen[s]) { seen[s] = true; out.push(s); }
        };
        pushMime(role.mime);
        for (const m of (role.extraMimes || [])) pushMime(m);

        const df = desktopId ? (desktopId.endsWith(".desktop") ? desktopId : (desktopId + ".desktop")) : "";
        const meta = df ? root.desktopMetaMap[df] : null;
        if (meta && Array.isArray(meta.mimes)) {
            const declared = {};
            for (const m of meta.mimes) declared[m] = true;
            for (const opt of (role.optionalMimes || [])) {
                if (declared[opt]) pushMime(opt);
            }
            if (role.extraPrefix) {
                const excl = {};
                for (const ex of (role.excludeExtras || [])) excl[ex] = true;
                for (const m of meta.mimes) {
                    if (m.startsWith(role.extraPrefix) && !excl[m]) pushMime(m);
                }
            }
        }
        return out;
    }

    function desktopMeta(desktopFile: string): var {
        if (!desktopFile) return null;
        const df = desktopFile.endsWith(".desktop") ? desktopFile : (desktopFile + ".desktop");
        return root.desktopMetaMap[df] || null;
    }

    function refreshDefaultApps() {
        if (mimeQueryProc.running) return;
        root.defaultAppsLoading = true;
        const spec = root.defaultRoles.map(r => ({
            id: r.id,
            mime: r.mime,
            matchMimes: r.matchMimes || [r.mime],
            preferCategories: r.preferCategories || [],
            coreMimes: [r.mime].concat(r.extraMimes || [])
        }));
        mimeQueryProc.command = [
            "python3", "-c",
            `
import glob, json, os, shutil, subprocess, sys

roles = json.loads(sys.argv[1])
data_home = os.path.expanduser(os.environ.get("XDG_DATA_HOME") or "~/.local/share")
data_dirs = [data_home] + [d for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]

apps = {}
for d in data_dirs:
    ad = os.path.join(d, "applications")
    if not os.path.isdir(ad):
        continue
    for p in glob.glob(os.path.join(ad, "*.desktop")):
        bn = os.path.basename(p)
        if bn in apps:
            continue
        in_de = False
        name = generic = comment = icon = ""
        nodisp = hidden = False
        mimes = []
        cats = []
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as f:
                for raw in f:
                    line = raw.strip()
                    if not line or line.startswith("#"):
                        continue
                    if line.startswith("[") and line.endswith("]"):
                        in_de = (line == "[Desktop Entry]")
                        continue
                    if not in_de or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    if k == "Name" and not name: name = v
                    elif k == "GenericName" and not generic: generic = v
                    elif k == "Comment" and not comment: comment = v
                    elif k == "Icon" and not icon: icon = v
                    elif k == "NoDisplay": nodisp = (v.lower() == "true")
                    elif k == "Hidden": hidden = (v.lower() == "true")
                    elif k == "MimeType": mimes = [m.strip() for m in v.split(";") if m.strip()]
                    elif k == "Categories": cats = [c.strip() for c in v.split(";") if c.strip()]
        except OSError:
            continue
        if hidden or not name:
            continue
        apps[bn] = {
            "desktopFile": bn,
            "name": name,
            "genericName": generic,
            "comment": comment,
            "icon": icon,
            "noDisplay": nodisp,
            "mimes": mimes,
            "categories": cats
        }

cfg_home = os.path.expanduser(os.environ.get("XDG_CONFIG_HOME") or "~/.config")
desktop_env = os.environ.get("XDG_CURRENT_DESKTOP") or ""
desktops = []
for raw_d in desktop_env.split(":"):
    d = raw_d.strip().lower()
    if d and "/" not in d and os.sep not in d and d not in desktops:
        desktops.append(d)

mimeapps_candidates = [os.path.join(cfg_home, f"{d}-mimeapps.list") for d in desktops]
mimeapps_candidates.append(os.path.join(cfg_home, "mimeapps.list"))

user_defaults = {}
for mimeapps_path in mimeapps_candidates:
    if not os.path.isfile(mimeapps_path):
        continue
    file_defaults = {}
    in_def = False
    try:
        with open(mimeapps_path, "r", encoding="utf-8", errors="replace") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("[") and line.endswith("]"):
                    in_def = (line == "[Default Applications]")
                    continue
                if in_def and "=" in line:
                    k, v = line.split("=", 1)
                    vals = [x.strip() for x in v.split(";") if x.strip()]
                    if vals:
                        file_defaults[k.strip()] = vals[0]
    except OSError:
        continue
    for k, v in file_defaults.items():
        user_defaults.setdefault(k, v)

has_gio = shutil.which("gio") is not None
env_c = dict(os.environ)
env_c["LC_ALL"] = "C"

def query_primary(mime):
    if mime in user_defaults:
        return user_defaults[mime]
    if has_gio:
        try:
            res = subprocess.run(["gio", "mime", mime], capture_output=True, text=True, env=env_c, timeout=2)
            for line in res.stdout.splitlines():
                if line.startswith("Default application for") and ":" in line:
                    cand = line.rsplit(":", 1)[1].strip()
                    if cand.endswith(".desktop"):
                        return cand
        except Exception:
            pass
        return ""
    try:
        res = subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True, timeout=2)
        return res.stdout.strip()
    except Exception:
        return ""

defaults = {}
coverage = {}
handlers = {}
used_meta = set()

for r in roles:
    rid = r["id"]
    cur = query_primary(r["mime"])
    defaults[rid] = cur
    if cur:
        used_meta.add(cur)

    core = r["coreMimes"]
    matched = sum(1 for m in core if cur and user_defaults.get(m) == cur)
    coverage[rid] = {"matched": matched, "total": len(core)}

    match_set = set(r["matchMimes"])
    pref_cats = set(r["preferCategories"])
    r_list = []
    for bn, a in apps.items():
        if match_set.intersection(a["mimes"]) or bn == cur:
            preferred = (not a["noDisplay"]) and bool(pref_cats.intersection(a["categories"]))
            r_list.append({
                "desktopFile": bn,
                "name": a["name"],
                "genericName": a["genericName"],
                "comment": a["comment"],
                "icon": a["icon"],
                "noDisplay": a["noDisplay"],
                "preferred": preferred
            })
            used_meta.add(bn)
    r_list.sort(key=lambda x: (not x["preferred"], x["noDisplay"], x["name"].lower(), x["desktopFile"]))
    handlers[rid] = r_list

catalog = []
for bn, a in apps.items():
    if not a["noDisplay"]:
        catalog.append({
            "desktopFile": bn,
            "name": a["name"],
            "genericName": a["genericName"],
            "comment": a["comment"],
            "icon": a["icon"]
        })
        used_meta.add(bn)
catalog.sort(key=lambda x: (x["name"].lower(), x["desktopFile"]))

meta = {}
for bn in used_meta:
    a = apps.get(bn)
    if a:
        meta[bn] = {
            "desktopFile": bn,
            "name": a["name"],
            "genericName": a["genericName"],
            "comment": a["comment"],
            "icon": a["icon"],
            "noDisplay": a["noDisplay"],
            "mimes": a["mimes"]
        }

print(json.dumps({
    "defaults": defaults,
    "coverage": coverage,
    "handlers": handlers,
    "catalog": catalog,
    "meta": meta
}))
`,
            JSON.stringify(spec)
        ];
        mimeQueryProc.running = true;
    }

    function setDefaultApp(roleId: string, desktopId: string) {
        const role = defaultRoles.find(r => r.id === roleId);
        if (!role || !desktopId) return;
        const desktopFile = desktopId.endsWith(".desktop") ? desktopId : (desktopId + ".desktop");
        if (!/^[A-Za-z0-9._+-]+\.desktop$/.test(desktopFile)) return;
        const mimes = root.mimesForRole(roleId, desktopFile);
        if (mimes.length === 0) return;

        // Optimistic UI update
        const next = Object.assign({}, root.defaultAppMap);
        next[roleId] = desktopFile;
        root.defaultAppMap = next;
        const nextCov = Object.assign({}, root.defaultAppCoverage);
        const coreCount = 1 + (role.extraMimes ? role.extraMimes.length : 0);
        nextCov[roleId] = { matched: coreCount, total: coreCount };
        root.defaultAppCoverage = nextCov;

        const meta = root.desktopMetaMap[desktopFile];
        const appLabel = meta ? meta.name : desktopFile.replace(/\.desktop$/, "");
        root.defaultAppsStatus = "Set " + appLabel + " as default " + role.label + " (" + mimes.length + " file types)";
        defaultAppsStatusClear.restart();

        root._mimeSetQueue = root._mimeSetQueue.concat([{ desktopFile: desktopFile, mimes: mimes }]);
        _drainMimeSetQueue();
    }

    function syncDefaultRole(roleId: string) {
        const cur = root.defaultAppMap[roleId] || "";
        if (!cur) return;
        root.setDefaultApp(roleId, cur);
    }

    function _drainMimeSetQueue() {
        if (mimeSetProc.running || root._mimeSetQueue.length === 0) return;
        const item = root._mimeSetQueue[0];
        root._mimeSetQueue = root._mimeSetQueue.slice(1);
        mimeSetProc.command = [
            "python3", "-c",
            `
import json, os, sys, tempfile

desktop_file = sys.argv[1]
mimes = json.loads(sys.argv[2])
cfg_home = os.path.expanduser(os.environ.get("XDG_CONFIG_HOME") or "~/.config")
mime_set = set(mimes)

def atomic_write(path, out_lines):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".mimeapps-", dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.writelines(out_lines)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            try: os.unlink(tmp)
            except OSError: pass

def update_mimeapps_file(path, add_missing=True):
    if os.path.islink(path):
        path = os.path.realpath(path)
    if not add_missing and not os.path.isfile(path):
        return
    lines = []
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines(True)

    written = set()
    out = []
    section = ""
    has_default_section = False

    def flush_missing_defaults(preserve_blank=False):
        if not add_missing:
            return
        trailing_blanks = []
        while out and out[-1].strip() == "":
            trailing_blanks.append(out.pop())
        if out and not out[-1].endswith("\\n"):
            out[-1] += "\\n"
        for m in mimes:
            if m not in written:
                out.append(f"{m}={desktop_file}\\n")
                written.add(m)
        if preserve_blank:
            if trailing_blanks:
                out.extend(reversed(trailing_blanks))
            else:
                out.append("\\n")

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if section == "[Default Applications]":
                flush_missing_defaults(preserve_blank=True)
            section = stripped
            if section == "[Default Applications]":
                has_default_section = True
            out.append(line)
            continue

        if section == "[Default Applications]" and "=" in stripped and not stripped.startswith("#"):
            k = stripped.split("=", 1)[0].strip()
            if k in mime_set:
                if k not in written:
                    out.append(f"{k}={desktop_file}\\n")
                    written.add(k)
                continue

        if section == "[Removed Associations]" and "=" in stripped and not stripped.startswith("#"):
            k, v = stripped.split("=", 1)
            k = k.strip()
            if k in mime_set:
                kept = [x.strip() for x in v.split(";") if x.strip() and x.strip() != desktop_file]
                if kept:
                    out.append(f"{k}=" + ";".join(kept) + ";\\n")
                continue

        out.append(line)

    if section == "[Default Applications]":
        flush_missing_defaults()
    elif add_missing and not has_default_section:
        if out and not out[-1].endswith("\\n"):
            out[-1] += "\\n"
        if out and out[-1].strip() != "":
            out.append("\\n")
        out.append("[Default Applications]\\n")
        flush_missing_defaults()

    if not add_missing and out == lines:
        return
    atomic_write(path, out)

update_mimeapps_file(os.path.join(cfg_home, "mimeapps.list"), add_missing=True)

desktop_env = os.environ.get("XDG_CURRENT_DESKTOP") or ""
seen_desktops = set()
for raw_d in desktop_env.split(":"):
    d = raw_d.strip().lower()
    if not d or "/" in d or os.sep in d or d in seen_desktops:
        continue
    seen_desktops.add(d)
    dt_path = os.path.join(cfg_home, f"{d}-mimeapps.list")
    if os.path.isfile(dt_path):
        try:
            update_mimeapps_file(dt_path, add_missing=False)
        except OSError:
            pass
`,
            item.desktopFile,
            JSON.stringify(item.mimes)
        ];
        mimeSetProc.running = true;
    }

    Timer {
        id: defaultAppsStatusClear
        interval: 4500
        onTriggered: root.defaultAppsStatus = ""
    }

    Process {
        id: mimeSetProc
        onExited: {
            if (root._mimeSetQueue.length > 0) root._drainMimeSetQueue();
            else root.refreshDefaultApps();
        }
    }

    Process {
        id: mimeQueryProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.defaultAppsLoading = false;
                try {
                    const data = JSON.parse(text.trim());
                    if (data && typeof data === "object") {
                        if (data.defaults) root.defaultAppMap = data.defaults;
                        if (data.coverage) root.defaultAppCoverage = data.coverage;
                        if (data.handlers) root.roleHandlers = data.handlers;
                        if (Array.isArray(data.catalog)) root.desktopAppsCatalog = data.catalog;
                        if (data.meta) root.desktopMetaMap = data.meta;
                    }
                } catch (e) {}
            }
        }
        onExited: root.defaultAppsLoading = false
    }

    // ---- XDG Autostart Entries ----
    function refreshAutostart() {
        if (autostartProc.running) return;
        root.autostartLoading = true;
        autostartProc.running = true;
    }

    function setAutostartEnabled(fileName: string, appName: string, execCmd: string, enabled: bool) {
        const cleanFile = String(fileName || "").trim();
        if (!/^[A-Za-z0-9._-]+\.desktop$/.test(cleanFile)) return;
        const dir = (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/autostart";
        const hiddenVal = enabled ? "false" : "true";
        Quickshell.execDetached([
            "python3", "-c",
            `
import os, sys, tempfile
user_dir, fname, hidden_val, app_name, exec_cmd = sys.argv[1:6]
os.makedirs(user_dir, exist_ok=True)
target = os.path.join(user_dir, fname)
sys_src = os.path.join("/etc/xdg/autostart", fname)

if os.path.isfile(target):
    with open(target, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines(True)
elif os.path.isfile(sys_src):
    with open(sys_src, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines(True)
else:
    clean_name = app_name.replace("\\r", "").replace("\\n", " ")
    clean_exec = exec_cmd.replace("\\r", "").replace("\\n", " ")
    lines = ["[Desktop Entry]\\n", "Type=Application\\n", f"Name={clean_name}\\n", f"Exec={clean_exec}\\n"]

out = []
in_de = False
replaced = False
inserted = False
for line in lines:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_de and not replaced and not inserted:
            if out and not out[-1].endswith("\\n"):
                out[-1] += "\\n"
            out.append(f"Hidden={hidden_val}\\n")
            inserted = True
        in_de = (stripped == "[Desktop Entry]")
        out.append(line)
        continue
    if in_de and line.startswith("Hidden="):
        if not replaced:
            out.append(f"Hidden={hidden_val}\\n")
            replaced = True
        continue
    out.append(line)

if in_de and not replaced and not inserted:
    if out and not out[-1].endswith("\\n"):
        out[-1] += "\\n"
    out.append(f"Hidden={hidden_val}\\n")
elif not replaced and not inserted:
    if out and not out[-1].endswith("\\n"):
        out[-1] += "\\n"
    out.extend(["[Desktop Entry]\\n", f"Hidden={hidden_val}\\n"])

fd, tmp = tempfile.mkstemp(prefix=".autostart-", dir=user_dir)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.writelines(out)
    os.replace(tmp, target)
finally:
    if os.path.exists(tmp):
        try: os.unlink(tmp)
        except OSError: pass
`,
            dir, cleanFile, hiddenVal, appName || cleanFile, execCmd || "true"
        ]);
        autostartRefreshLater.restart();
    }

    Timer {
        id: autostartRefreshLater
        interval: 300
        onTriggered: root.refreshAutostart()
    }

    Process {
        id: autostartProc
        command: [
            "sh", "-c",
            "user_dir=\"${XDG_CONFIG_HOME:-$HOME/.config}/autostart\"; " +
            "for dir in \"$user_dir\" /etc/xdg/autostart; do " +
            "  [ -d \"$dir\" ] || continue; " +
            "  for f in \"$dir\"/*.desktop; do " +
            "    [ -f \"$f\" ] || continue; " +
            "    bn=$(basename \"$f\"); " +
            "    name=$(grep -m1 '^Name=' \"$f\" | cut -d= -f2-); " +
            "    exe=$(grep -m1 '^Exec=' \"$f\" | cut -d= -f2-); " +
            "    hid=$(grep -m1 '^Hidden=' \"$f\" | cut -d= -f2- | tr '[:upper:]' '[:lower:]'); " +
            "    sys=1; [ \"$dir\" = \"$user_dir\" ] && sys=0; " +
            "    printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$bn\" \"${name:-$bn}\" \"$exe\" \"${hid:-false}\" \"$sys\"; " +
            "  done; " +
            "done"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.autostartLoading = false;
                const seen = {};
                const list = [];
                for (const line of text.split("\n")) {
                    if (!line.trim()) continue;
                    const cols = line.split("\t");
                    if (cols.length < 5) continue;
                    const file = cols[0];
                    if (seen[file]) continue; // user override wins over /etc/xdg/autostart
                    seen[file] = true;
                    list.push({
                        file: file,
                        name: cols[1] || file,
                        exec: cols[2] || "",
                        enabled: cols[3].trim() !== "true",
                        system: cols[4].trim() === "1"
                    });
                }
                list.sort((a, b) => a.name.localeCompare(b.name));
                root.autostartApps = list;
            }
        }
        onExited: root.autostartLoading = false
    }

    // ---- User Systemd Services ----
    function refreshUserServices() {
        if (svcListProc.running) return;
        root.servicesLoading = true;
        svcListProc.running = true;
    }

    function controlUserService(unit: string, action: string) {
        const cleanUnit = String(unit || "").trim();
        const allowed = ["start", "stop", "restart", "reload", "enable", "disable"];
        if (!cleanUnit || cleanUnit.startsWith("-") || allowed.indexOf(action) < 0) return;
        Quickshell.execDetached(["timeout", "6", "systemctl", "--user", action, "--", cleanUnit]);
        svcRefreshLater.restart();
    }

    function loadServiceJournal(unit: string) {
        const cleanUnit = String(unit || "").trim();
        if (!cleanUnit || cleanUnit.startsWith("-") || journalProc.running) return;
        root.serviceJournalUnit = cleanUnit;
        root.serviceJournalText = "Loading journal…";
        journalProc.command = ["timeout", "4", "journalctl", "--user", "-u", cleanUnit, "-n", "25", "--no-pager", "-o", "short-iso"];
        journalProc.running = true;
    }

    Timer {
        id: svcRefreshLater
        interval: 700
        onTriggered: root.refreshUserServices()
    }

    Process {
        id: svcListProc
        command: ["timeout", "4", "systemctl", "--user", "list-units", "--type=service", "--all", "--output=json", "--no-pager"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.servicesLoading = false;
                try {
                    const arr = JSON.parse(text.trim());
                    if (!Array.isArray(arr)) return;
                    const out = arr.map(u => ({
                        unit: u.unit || "",
                        load: u.load || "",
                        active: u.active || "",
                        sub: u.sub || "",
                        description: u.description || ""
                    }));
                    out.sort((a, b) => {
                        const aRun = a.active === "active" ? 1 : 0;
                        const bRun = b.active === "active" ? 1 : 0;
                        return (bRun - aRun) || a.unit.localeCompare(b.unit);
                    });
                    root.userServices = out;
                } catch (e) {}
            }
        }
        onExited: root.servicesLoading = false
    }

    Process {
        id: journalProc
        stdout: StdioCollector {
            onStreamFinished: root.serviceJournalText = text.trim() || "(no recent journal lines)"
        }
    }

    // ---- About / Hardware Summary ----
    function refreshAbout() {
        if (!aboutProc.running) aboutProc.running = true;
    }

    function copyAboutSummary() {
        const lines = [
            "OS: " + root.osName + (root.nixosGeneration ? (" (" + root.nixosGeneration + ")") : ""),
            "Host: " + root.hostname,
            "Kernel: " + root.kernel,
            "Hyprland: " + root.hyprlandVersion,
            "Quickshell: " + root.quickshellVersion,
            "CPU: " + root.cpuModel,
            "GPU: " + root.gpuModel,
            "Memory: " + root.ramTotal,
            "Disk (/): " + root.diskUsage,
            "Uptime: " + root.uptimeText
        ].join("\n");
        Quickshell.execDetached(["wl-copy", lines]);
    }

    Process {
        id: aboutProc
        command: [
            "sh", "-c",
            "os=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null | tr -d '\"' | head -n1); " +
            "gen=$(basename \"$(readlink /nix/var/nix/profiles/system 2>/dev/null)\" 2>/dev/null); " +
            "kern=$(uname -r); " +
            "host=$(cat /etc/hostname 2>/dev/null || uname -n); " +
            "cpu=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//'); " +
            "gpu=$(lspci 2>/dev/null | grep -Ei 'vga|3d|display' | head -n1 | cut -d: -f3- | sed 's/^ *//'); " +
            "ram=$(awk '/MemTotal/{printf \"%.1f GiB\", $2/1048576}' /proc/meminfo 2>/dev/null); " +
            "disk=$(df -h / 2>/dev/null | awk 'NR==2{print $3\" / \"$2\" (\"$5\")\"}'); " +
            "hypr=$(timeout 2 hyprctl version 2>/dev/null | head -n1 | sed 's/^Hyprland //'); " +
            "qsver=$(timeout 2 qs --version 2>/dev/null | head -n1); " +
            "up=$(uptime -p 2>/dev/null | sed 's/^up //'); " +
            "printf 'OS=%s\\nGEN=%s\\nKERN=%s\\nHOST=%s\\nCPU=%s\\nGPU=%s\\nRAM=%s\\nDISK=%s\\nHYPR=%s\\nQS=%s\\nUP=%s\\n' " +
            "  \"$os\" \"$gen\" \"$kern\" \"$host\" \"$cpu\" \"$gpu\" \"$ram\" \"$disk\" \"$hypr\" \"$qsver\" \"$up\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const line of text.split("\n")) {
                    const eq = line.indexOf("=");
                    if (eq <= 0) continue;
                    const k = line.slice(0, eq).trim();
                    const v = line.slice(eq + 1).trim();
                    if (k === "OS" && v) root.osName = v;
                    else if (k === "GEN") root.nixosGeneration = v;
                    else if (k === "KERN") root.kernel = v;
                    else if (k === "HOST") root.hostname = v;
                    else if (k === "CPU") root.cpuModel = v;
                    else if (k === "GPU") root.gpuModel = v;
                    else if (k === "RAM") root.ramTotal = v;
                    else if (k === "DISK") root.diskUsage = v;
                    else if (k === "HYPR") root.hyprlandVersion = v;
                    else if (k === "QS") root.quickshellVersion = v;
                    else if (k === "UP") root.uptimeText = v;
                }
            }
        }
    }
}
