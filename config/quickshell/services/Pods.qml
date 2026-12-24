pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Superwhisper Pods (podsd) integration.
// Watches $XDG_STATE_HOME/pods/status.json directly via FileView (zero polling)
// and sends setting changes through `pods set` / `pods do`.
Singleton {
    id: root

    readonly property int noiseOff: 0
    readonly property int noiseAnc: 1
    readonly property int noiseTransparency: 2
    readonly property int noiseAdaptive: 3
    readonly property int noiseUnknown: -1

    readonly property int lidOpen: 0
    readonly property int lidClosed: 1
    readonly property int lidUnknown: 2

    readonly property int earPauseOneOut: 0
    readonly property int earPauseBothOut: 1
    readonly property int earDisabled: 2

    readonly property int levelUnknown: -1
    readonly property int lowBatteryPercent: 20

    readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (Config.home + "/.local/state")
    readonly property string stateDir: stateHome + "/pods"
    readonly property string statePath: stateDir + "/status.json"

    property bool daemonReachable: false
    property bool connected: false
    property string deviceName: ""
    property string modelName: ""
    property int modelInt: 0
    property bool isProSeries: false
    property bool isHeadset: false

    property bool supportsNoiseOff: true
    property bool supportsNoiseControl: true
    property bool supportsAdaptive: false
    property bool supportsConversationalAwareness: false
    property bool supportsOneBudANC: false

    property int noiseMode: noiseUnknown
    property int adaptiveNoiseLevel: 50
    property bool conversationalAwareness: false
    property bool oneBudANC: false
    property int earDetectionBehavior: earPauseOneOut

    property string mic: ""
    property string micDictation: ""
    property int lidState: lidUnknown

    property var leftPod: ({ level: -1, charging: false, inEar: false })
    property var rightPod: ({ level: -1, charging: false, inEar: false })
    property var caseBattery: ({ level: -1, charging: false })
    property var headsetBattery: ({ level: -1, charging: false })

    property string actionError: ""
    property bool connecting: false

    property var _holds: null
    property var _queue: []
    property string _runningField: ""

    readonly property string displayName: {
        if (deviceName !== "") return deviceName;
        if (modelName !== "") return modelName;
        return "AirPods";
    }

    readonly property string barIcon: isHeadset ? "headphones" : "earbuds"

    readonly property var availableModes: {
        if (!supportsNoiseControl) return [];
        const modes = [];
        if (supportsNoiseOff) modes.push(noiseOff);
        modes.push(noiseTransparency);
        if (supportsAdaptive) modes.push(noiseAdaptive);
        modes.push(noiseAnc);
        return modes;
    }

    readonly property bool showsEarDetection: connected && modelInt > 0

    readonly property string micCue: {
        if (micDictation === "streaming") return "Dictating";
        if (mic === "recording") return "Mic in use";
        return "";
    }

    readonly property bool micActive: micCue !== ""

    readonly property bool hasAnyBattery: {
        if (isHeadset) return headsetBattery.level >= 0;
        return leftPod.level >= 0 || rightPod.level >= 0 || caseBattery.level >= 0;
    }

    readonly property int lowestLevel: {
        const list = isHeadset ? [headsetBattery] : [leftPod, rightPod];
        let low = -1;
        for (const p of list) {
            if (p && p.level >= 0 && (low < 0 || p.level < low))
                low = p.level;
        }
        return low;
    }

    readonly property bool anyLow: {
        const list = isHeadset ? [headsetBattery] : [leftPod, rightPod];
        for (const p of list) {
            if (p && p.level >= 0 && p.level <= lowBatteryPercent && !p.charging)
                return true;
        }
        return false;
    }

    readonly property string lidText: {
        if (lidState === lidOpen) return "Case open";
        if (lidState === lidClosed) return "Case closed";
        return "";
    }

    readonly property string noiseModeText: noiseModeLabel(noiseMode)

    readonly property string tooltipText: {
        if (!connected) return "AirPods · Not connected";
        const parts = [displayName];
        if (isHeadset) {
            if (headsetBattery.level >= 0) parts.push(headsetBattery.level + "%");
        } else {
            const buds = [];
            if (leftPod.level >= 0) buds.push("L " + leftPod.level + "%");
            if (rightPod.level >= 0) buds.push("R " + rightPod.level + "%");
            if (buds.length > 0) parts.push(buds.join(" "));
        }
        if (supportsNoiseControl && noiseMode !== noiseUnknown)
            parts.push(noiseModeLabel(noiseMode));
        return parts.join(" · ");
    }

    function noiseModeLabel(mode: int): string {
        if (mode === noiseOff) return "Off";
        if (mode === noiseAnc) return "Noise Cancellation";
        if (mode === noiseTransparency) return "Transparency";
        if (mode === noiseAdaptive) return "Adaptive";
        return "Unknown";
    }

    function noiseModeIcon(mode: int): string {
        if (mode === noiseOff) return "noise_control_off";
        if (mode === noiseAnc) return "noise_aware";
        if (mode === noiseTransparency) return "hearing";
        if (mode === noiseAdaptive) return "auto_awesome";
        return "tune";
    }

    function earChoices(): var {
        if (isHeadset) {
            return [
                { shortLabel: "When removed", label: "Pause when removed", sets: earPauseOneOut, covers: [earPauseOneOut, earPauseBothOut] },
                { shortLabel: "Never", label: "Never pause", sets: earDisabled, covers: [earDisabled] }
            ];
        }
        return [
            { shortLabel: "One out", label: "Pause when one is out", sets: earPauseOneOut, covers: [earPauseOneOut] },
            { shortLabel: "Both out", label: "Pause when both are out", sets: earPauseBothOut, covers: [earPauseBothOut] },
            { shortLabel: "Never", label: "Never pause", sets: earDisabled, covers: [earDisabled] }
        ];
    }

    function earDescription(): string {
        for (const c of earChoices()) {
            if (c.covers.indexOf(earDetectionBehavior) >= 0)
                return c.label;
        }
        return "";
    }

    function podStatusText(pod): string {
        if (!pod || pod.level < 0) return "Unavailable";
        if (pod.charging) return "Charging";
        if (pod.inEar) return "In ear";
        return "Ready";
    }

    function _parsePod(raw): var {
        if (!raw || typeof raw !== "object" || raw.available !== true)
            return { level: -1, charging: false, inEar: false };
        const n = parseInt(raw.level, 10);
        return {
            level: isFinite(n) ? Math.max(-1, Math.min(100, n)) : -1,
            charging: raw.charging === true,
            inEar: raw.in_ear === true
        };
    }

    function _parseSimpleBattery(raw): var {
        if (!raw || typeof raw !== "object" || raw.available !== true)
            return { level: -1, charging: false };
        const n = parseInt(raw.level, 10);
        return {
            level: isFinite(n) ? Math.max(-1, Math.min(100, n)) : -1,
            charging: raw.charging === true
        };
    }

    function _intOr(val, fallback: int): int {
        const n = parseInt(val, 10);
        return isFinite(n) ? n : fallback;
    }

    function _boolOr(val, fallback: bool): bool {
        return val === undefined ? fallback : val === true;
    }

    function _resetState() {
        root.daemonReachable = false;
        root.connected = false;
        root.connecting = false;
        connectTimeoutTimer.stop();
        btPowerDelayTimer.stop();
        root.deviceName = "";
        root.modelName = "";
        root.modelInt = 0;
        root.isProSeries = false;
        root.isHeadset = false;
        root.supportsNoiseOff = true;
        root.supportsNoiseControl = true;
        root.supportsAdaptive = false;
        root.supportsConversationalAwareness = false;
        root.supportsOneBudANC = false;
        root.noiseMode = noiseUnknown;
        root.adaptiveNoiseLevel = 50;
        root.conversationalAwareness = false;
        root.oneBudANC = false;
        root.earDetectionBehavior = earPauseOneOut;
        root.mic = "";
        root.micDictation = "";
        root.lidState = lidUnknown;
        root.leftPod = { level: -1, charging: false, inEar: false };
        root.rightPod = { level: -1, charging: false, inEar: false };
        root.caseBattery = { level: -1, charging: false };
        root.headsetBattery = { level: -1, charging: false };
        root._holds = null;
    }

    function _applyRaw(rawText: string) {
        const trimmed = String(rawText || "").trim();
        if (trimmed === "") {
            _resetState();
            return;
        }
        let d;
        try {
            d = JSON.parse(trimmed);
        } catch (e) {
            return;
        }
        if (!d || typeof d !== "object" || d.schema_version === undefined) return;
        if (_intOr(d.schema_version, 0) > 1) return;

        const isPro = d.is_pro_series === true;
        const holds = root._holds || {};

        root.daemonReachable = true;
        root.connected = d.connected === true;
        if (root.connected) {
            root.connecting = false;
            connectTimeoutTimer.stop();
        }
        root.deviceName = String(d.device_name || "");
        root.modelName = String(d.model_name || "");
        root.modelInt = _intOr(d.model_int, 0);
        root.isProSeries = isPro;
        root.isHeadset = d.is_headset === true;
        root.supportsNoiseOff = d.supports_noise_off !== false;
        root.supportsNoiseControl = _boolOr(d.supports_noise_control, true);
        root.supportsAdaptive = _boolOr(d.supports_adaptive, isPro);
        root.supportsConversationalAwareness = _boolOr(d.supports_conversational_awareness, isPro);
        root.supportsOneBudANC = _boolOr(d.supports_one_bud_anc, isPro);

        if (holds.noiseMode === undefined)
            root.noiseMode = _intOr(d.noise_mode, noiseUnknown);
        if (holds.adaptiveNoiseLevel === undefined)
            root.adaptiveNoiseLevel = Math.max(0, Math.min(100, _intOr(d.adaptive_noise_level, 50)));
        if (holds.conversationalAwareness === undefined)
            root.conversationalAwareness = d.conversational_awareness === true;
        if (holds.oneBudANC === undefined)
            root.oneBudANC = d.one_bud_anc_mode === true;
        if (holds.earDetectionBehavior === undefined)
            root.earDetectionBehavior = _intOr(d.ear_detection_behavior, earPauseOneOut);

        root.mic = typeof d.mic === "string" ? d.mic : "";
        root.micDictation = typeof d.mic_dictation === "string" ? d.mic_dictation : "";
        root.lidState = _intOr(d.lid_state, lidUnknown);
        root.leftPod = _parsePod(d.left);
        root.rightPod = _parsePod(d.right);
        root.caseBattery = _parseSimpleBattery(d["case"]);
        root.headsetBattery = _parseSimpleBattery(d.headset);
    }

    function refresh() {
        if (Config.passiveMode) return;
        stateFile.reload();
    }

    function _enqueue(cmd, field: string, optimisticVal) {
        if (Config.passiveMode) return;
        if (field !== "") {
            const nextHolds = Object.assign({}, root._holds || {});
            nextHolds[field] = optimisticVal;
            root._holds = nextHolds;
            root[field] = optimisticVal;
            settleTimer.restart();
        }
        const entry = { cmd: cmd, field: field };
        if (cmdProc.running) {
            // Coalesce queued changes for the same field so rapid slider drags don't back up.
            const filtered = root._queue.filter(q => field === "" || q.field !== field);
            filtered.push(entry);
            root._queue = filtered;
        } else {
            _runEntry(entry);
        }
    }

    function _runEntry(entry) {
        root._runningField = entry.field;
        cmdProc.command = entry.cmd;
        cmdProc.running = true;
    }

    function setNoiseMode(mode: int) {
        if (!connected || availableModes.indexOf(mode) < 0) return;
        const names = ["off", "anc", "transparency", "adaptive"];
        if (mode < 0 || mode >= names.length) return;
        _enqueue(["pods", "set", "noise", names[mode]], "noiseMode", mode);
    }

    function cycleNoiseMode() {
        if (!connected) return;
        const modes = availableModes;
        if (modes.length === 0) return;
        const idx = modes.indexOf(noiseMode);
        setNoiseMode(idx < 0 ? modes[0] : modes[(idx + 1) % modes.length]);
    }

    function setAdaptiveNoiseLevel(level: real) {
        if (!connected || !supportsAdaptive) return;
        const clamped = Math.max(0, Math.min(100, Math.round(level)));
        if (clamped === adaptiveNoiseLevel) return;
        _enqueue(["pods", "set", "adaptive_level", String(clamped)], "adaptiveNoiseLevel", clamped);
    }

    function stepAdaptiveNoiseLevel(delta: int) {
        if (!connected || noiseMode !== noiseAdaptive) return;
        setAdaptiveNoiseLevel(adaptiveNoiseLevel + delta);
    }

    function setConversationalAwareness(enabled: bool) {
        if (!connected || !supportsConversationalAwareness) return;
        _enqueue(["pods", "set", "conversational_awareness", enabled ? "true" : "false"], "conversationalAwareness", enabled);
    }

    function setOneBudANC(enabled: bool) {
        if (!connected || !supportsOneBudANC) return;
        _enqueue(["pods", "set", "one_bud_anc", enabled ? "true" : "false"], "oneBudANC", enabled);
    }

    function setEarDetectionBehavior(behavior: int) {
        if (!connected || !showsEarDetection) return;
        const names = ["one", "both", "off"];
        if (behavior < 0 || behavior >= names.length) return;
        _enqueue(["pods", "set", "ear_detection", names[behavior]], "earDetectionBehavior", behavior);
    }

    function connect() {
        if (!daemonReachable) return;
        root.connecting = true;
        connectTimeoutTimer.restart();
        _enqueue(["pods", "do", "connect"], "", null);
    }

    // Claim the AirPods for this machine (powering Bluetooth on first if needed).
    function takeOver() {
        if (Config.passiveMode || !daemonReachable || connected) return;
        root.actionError = "";
        root.connecting = true;
        connectTimeoutTimer.restart();
        if (!Bt.enabled && Bt.adapter) {
            Bt.adapter.enabled = true;
            btPowerDelayTimer.restart();
            return;
        }
        _enqueue(["pods", "do", "connect"], "", null);
    }

    function disconnect() {
        if (!connected) return;
        root.connecting = false;
        connectTimeoutTimer.stop();
        btPowerDelayTimer.stop();
        _enqueue(["pods", "do", "disconnect"], "", null);
    }

    // Coalesce atomic tmp+rename directory notifications into a single read.
    Timer {
        id: reloadCoalesce
        interval: 25
        repeat: false
        onTriggered: root.refresh()
    }

    Timer {
        id: settleTimer
        interval: 1500
        repeat: false
        onTriggered: {
            root._holds = null;
            root.refresh();
        }
    }

    Timer {
        id: errorClearTimer
        interval: 5000
        repeat: false
        onTriggered: root.actionError = ""
    }

    Timer {
        id: btPowerDelayTimer
        interval: 1200
        repeat: false
        onTriggered: {
            if (root.daemonReachable && !root.connected)
                root._enqueue(["pods", "do", "connect"], "", null);
        }
    }

    Timer {
        id: connectTimeoutTimer
        interval: 16000
        repeat: false
        onTriggered: root.connecting = false
    }

    FileView {
        id: stateFile
        path: root.statePath
        preload: !Config.passiveMode
        watchChanges: false
        printErrors: false
        onLoaded: root._applyRaw(text())
        onLoadFailed: root._resetState()
    }

    // Watch the pods state directory continuously so atomic renames and unlinks never drop the watch.
    FileView {
        id: stateDirWatch
        path: root.stateDir
        preload: false
        watchChanges: !Config.passiveMode
        printErrors: false
        onFileChanged: reloadCoalesce.restart()
    }

    // If $XDG_STATE_HOME/pods does not exist yet on boot, watch $XDG_STATE_HOME until it appears.
    FileView {
        id: stateHomeWatch
        path: root.stateHome
        preload: false
        watchChanges: !Config.passiveMode && !root.daemonReachable
        printErrors: false
        onFileChanged: {
            stateDirWatch.watchChanges = false;
            stateDirWatch.watchChanges = !Config.passiveMode;
            reloadCoalesce.restart();
        }
    }

    Process {
        id: cmdProc
        running: false
        command: []
        stderr: StdioCollector { id: cmdErr; waitForEnd: true }
        onExited: exitCode => {
            if (cmdProc.command.length >= 3 && cmdProc.command[1] === "do" && cmdProc.command[2] === "connect") {
                if (exitCode !== 0) {
                    root.connecting = false;
                    connectTimeoutTimer.stop();
                }
            }
            if (exitCode !== 0) {
                if (root._holds && root._runningField !== "") {
                    const nextHolds = Object.assign({}, root._holds);
                    delete nextHolds[root._runningField];
                    root._holds = Object.keys(nextHolds).length > 0 ? nextHolds : null;
                }
                const firstLine = String(cmdErr.text || "").split("\n")[0].trim();
                root.actionError = exitCode === 69
                    ? "Pods daemon is not running"
                    : (firstLine !== "" ? firstLine : "Pods refused the change");
                errorClearTimer.restart();
                root.refresh();
            }
            root._runningField = "";
            if (root._queue.length > 0) {
                const next = root._queue[0];
                root._queue = root._queue.slice(1);
                root._runEntry(next);
            }
        }
    }

    IpcHandler {
        target: "pods"
        function cycle(): void { root.cycleNoiseMode(); }
        function refresh(): void { root.refresh(); }
        function status(): string { return JSON.stringify({ daemonReachable: root.daemonReachable, connected: root.connected, displayName: root.displayName, noiseMode: root.noiseMode, lowestLevel: root.lowestLevel }); }
    }
}
