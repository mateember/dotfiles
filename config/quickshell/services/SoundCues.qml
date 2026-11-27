pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Optional subtle UI sound feedback using PipeWire's `pw-play` and Freedesktop sound files.
// Off by default until enabled in Settings -> Sound & Feedback.
Singleton {
    id: root

    readonly property string stateFile: Quickshell.statePath("sound-cues.json")
    readonly property string soundDir: "/run/current-system/sw/share/sounds/freedesktop/stereo"

    property bool enabled: false
    property real volume: 0.45
    property bool cueVolume: true
    property bool cueNotifications: true
    property bool cuePower: true
    property bool cueCapture: true

    property double _lastPlayMs: 0

    function playFile(filename: string, force: bool) {
        if (!force && !root.enabled) return;
        const clean = String(filename || "");
        if (!/^[A-Za-z0-9._-]+$/.test(clean)) return;
        const now = Date.now();
        if (!force && (now - root._lastPlayMs) < 120) return;
        root._lastPlayMs = now;
        const vol = Math.max(0.05, Math.min(1.0, root.volume)).toFixed(2);
        Quickshell.execDetached(["pw-play", "--volume", vol, "--", root.soundDir + "/" + clean]);
    }

    function playVolumeTick() {
        if (root.enabled && root.cueVolume) playFile("audio-volume-change.oga", false);
    }
    function playNotification() {
        if (root.enabled && root.cueNotifications) playFile("message-new-instant.oga", false);
    }
    function playPower(pluggedIn: bool) {
        if (root.enabled && root.cuePower) playFile(pluggedIn ? "device-added.oga" : "device-removed.oga", false);
    }
    function playCapture() {
        if (root.enabled && root.cueCapture) playFile("camera-shutter.oga", false);
    }
    function testSpeaker() {
        playFile("audio-test-signal.oga", true);
    }
    function testChime() {
        playFile("message-new-instant.oga", true);
    }

    function payload(): var {
        return {
            enabled: root.enabled,
            volume: root.volume,
            cueVolume: root.cueVolume,
            cueNotifications: root.cueNotifications,
            cuePower: root.cuePower,
            cueCapture: root.cueCapture
        };
    }

    function setEnabled(v: bool) { root.enabled = v; store.saveNow(payload()); }
    function setVolume(v: real) { root.volume = Math.max(0.1, Math.min(1.0, Math.round(v * 20) / 20)); store.scheduleSave(payload()); }
    function setCueVolume(v: bool) { root.cueVolume = v; store.saveNow(payload()); }
    function setCueNotifications(v: bool) { root.cueNotifications = v; store.saveNow(payload()); }
    function setCuePower(v: bool) { root.cuePower = v; store.saveNow(payload()); }
    function setCueCapture(v: bool) { root.cueCapture = v; store.saveNow(payload()); }

    JsonStore {
        id: store
        path: root.stateFile
        debounceMs: 150
        onLoaded: {
            const d = store.json();
            if (!d || typeof d !== "object") return;
            if (d.enabled !== undefined) root.enabled = Boolean(d.enabled);
            if (d.volume !== undefined) root.volume = Math.max(0.1, Math.min(1.0, Number(d.volume) || 0.45));
            if (d.cueVolume !== undefined) root.cueVolume = Boolean(d.cueVolume);
            if (d.cueNotifications !== undefined) root.cueNotifications = Boolean(d.cueNotifications);
            if (d.cuePower !== undefined) root.cuePower = Boolean(d.cuePower);
            if (d.cueCapture !== undefined) root.cueCapture = Boolean(d.cueCapture);
        }
    }
}
