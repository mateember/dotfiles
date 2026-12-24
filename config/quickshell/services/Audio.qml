pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// PipeWire audio: default sink/source, device lists, per-app streams.
Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property real volume: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false
    readonly property real micVolume: source?.audio?.volume ?? 0
    readonly property bool micMuted: source?.audio?.muted ?? false
    // Configurable over-amplification (150% vs 100%).
    property bool overAmplification: true
    readonly property real maxVolume: overAmplification ? 1.5 : 1.0

    function setOverAmplification(on: bool) {
        root.overAmplification = on;
        if (!on && root.sink?.audio && root.sink.audio.volume > 1.0)
            root.sink.audio.volume = 1.0;
        audioStore.setText(JSON.stringify({ overAmplification: root.overAmplification }));
    }

    FileView {
        id: audioStore
        path: Quickshell.statePath("audio-config.json")
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && d.overAmplification !== undefined)
                    root.overAmplification = Boolean(d.overAmplification);
            } catch (e) {}
        }
    }

    readonly property var sinks: Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream)
    readonly property var sources: Pipewire.nodes.values.filter(n => n.audio && !n.isSink && !n.isStream)
    readonly property var streams: Pipewire.nodes.values.filter(n => n.audio && n.isSink && n.isStream)

    readonly property string icon: muted || volume <= 0.001 ? "volume_off"
                                 : volume < 0.34 ? "volume_mute"
                                 : volume < 0.67 ? "volume_down" : "volume_up"

    function clamp(v: real): real { return isFinite(v) ? Math.max(0, Math.min(root.maxVolume, v)) : 0; }

    function setNodeVolume(node, v: real) {
        if (!node?.audio) return;
        node.audio.muted = false;
        node.audio.volume = clamp(v);
    }
    function setVolume(v: real) { setNodeVolume(root.sink, v); }
    function step(delta: real) { setVolume(root.volume + delta); }
    function toggleMute() { if (root.sink?.audio) root.sink.audio.muted = !root.sink.audio.muted; }
    function toggleMicMute() { if (root.source?.audio) root.source.audio.muted = !root.source.audio.muted; }
    function setDefaultSink(node) { Pipewire.preferredDefaultAudioSink = node; }
    function setDefaultSource(node) { Pipewire.preferredDefaultAudioSource = node; }

    function nodeName(node): string {
        if (!node) return "None";
        if (node.isStream) return (node.properties && node.properties["application.name"]) || node.description || node.name;
        return node.description || node.nickname || node.name;
    }

    // Short device label for lists: ALSA nodes repeat the sound card name in their description
    // ("Meteor Lake-P HD Audio Controller Speaker"), so prefer the port/profile name there.
    function deviceLabel(node): string {
        if (!node) return "None";
        const p = node.properties || {};
        if (String(node.name || "").startsWith("alsa_")) {
            const short = p["device.profile.description"] || node.nickname || "";
            if (short) return String(short).replace(/ (Output|Input)$/, "");
        }
        return nodeName(node);
    }

    // Material Symbols name for a device node (sink or source).
    function deviceIcon(node): string {
        if (!node) return "speaker";
        const n = String(node.name || "");
        const d = String(node.description || "");
        if (n.startsWith("bluez_")) return node.isSink ? "headphones" : "headset_mic";
        if (/hdmi|displayport/i.test(n + d)) return "tv";
        if (/headphone|headset/i.test(d)) return "headphones";
        if (/usb/i.test(n)) return node.isSink ? "speaker" : "mic_external_on";
        return node.isSink ? "laptop" : "mic";
    }

    // Icon theme name for an application stream, or "" when the app sets none.
    function streamIconName(node): string {
        const p = node?.properties;
        if (!p) return "";
        return p["application.icon-name"] || p["application.process.binary"] || "";
    }

    // Volume/mute of tracked nodes are only live while tracked.
    PwObjectTracker {
        objects: root.sinks.concat(root.sources, root.streams)
    }
}
