pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs

// MPRIS players. `active` = the one the user picked, else the playing one, else the first.
Singleton {
    id: root

    // playerctld mirrors other players; also ignore idle dummy players (e.g. kdeconnect)
    // that are neither playing nor have a track title loaded.
    readonly property var players: Mpris.players.values.filter(
        p => !p.dbusName.includes("playerctld") && (p.isPlaying || Boolean(p.trackTitle))
    )
    property MprisPlayer selected: null
    readonly property MprisPlayer active: (selected && players.includes(selected)) ? selected
                                        : (players.find(p => p.isPlaying) ?? players[0] ?? null)
    readonly property bool playing: active?.isPlaying ?? false

    // Cover art for the active player. Remote (http/https) art is downloaded by curl into the cache
    // and shown from disk, so the shell never loads images over the network itself: Qt's own
    // HTTPS/TLS code once crashed the whole shell while fetching an art URL (Qt 6.12, see
    // docs/USER_GUIDE.md). Local art (file://) is passed straight through.
    readonly property string rawArtUrl: active?.trackArtUrl ?? ""
    readonly property bool _remoteArt: /^https?:\/\//i.test(rawArtUrl)
    property string _cachedFor: ""
    property string _cachedArt: ""
    readonly property string artUrl: !_remoteArt ? rawArtUrl
                                    : (_cachedFor === rawArtUrl ? _cachedArt : "")
    readonly property string artCacheDir: Config.sharedCacheDir + "/hcs-art"

    onRawArtUrlChanged: fetchArt()
    Component.onCompleted: fetchArt()

    function _hash(str: string): string {
        let h = 2166136261;
        for (let i = 0; i < str.length; i++) {
            h ^= str.charCodeAt(i);
            h = Math.imul(h, 16777619);
        }
        return (h >>> 0).toString(16);
    }

    function fetchArt(): void {
        if (!root._remoteArt || root._cachedFor === root.rawArtUrl) return;
        if (artProc.running) return; // onExited picks up the newest URL
        artProc.url = root.rawArtUrl;
        artProc.path = root.artCacheDir + "/" + root._hash(root.rawArtUrl) + "-" + root.rawArtUrl.length;
        artProc.running = true;
    }

    Process {
        id: artProc
        property string url: ""
        property string path: ""
        // Reuse a cached download; otherwise fetch (max 10 MB, 15 s) and prune art older than 7 days.
        command: ["sh", "-c",
            'f=$1; [ -s "$f" ] && exit 0; mkdir -p "${f%/*}" || exit 1; ' +
            'find "${f%/*}" -type f -mtime +7 -delete 2>/dev/null; ' +
            'curl -sfLg --proto "=http,https" -m 15 --max-filesize 10000000 -o "$f.tmp" -- "$2" < /dev/null ' +
            '&& mv -f "$f.tmp" "$f" || { rm -f "$f.tmp"; exit 1; }',
            "sh", path, url]
        onExited: code => {
            if (code === 0) {
                root._cachedArt = "file://" + path;
                root._cachedFor = url;
            }
            if (root._remoteArt && root.rawArtUrl !== url) root.fetchArt();
        }
    }

    function togglePlaying() { if (root.active?.canTogglePlaying) root.active.togglePlaying(); }
    function pause() {
        if (!root.active?.isPlaying) return;
        if (root.active.canPause) root.active.pause();
        else if (root.active.canControl) root.active.stop();
    }
    function next() { if (root.active?.canGoNext) root.active.next(); }
    function previous() { if (root.active?.canGoPrevious) root.active.previous(); }

    function formatTime(s: real): string {
        if (!isFinite(s) || s < 0) s = 0;
        const m = Math.floor(s / 60), sec = Math.floor(s % 60);
        return m + ":" + (sec < 10 ? "0" : "") + sec;
    }
}
