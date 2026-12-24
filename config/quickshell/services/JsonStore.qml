import QtQuick
import Quickshell
import Quickshell.Io

// Reusable atomic JSON state store backed by FileView.
// Encapsulates atomicWrites, optional debounced saves, passiveMode gating,
// and watchChanges with automatic self-write echo suppression.
//
// NOTE: `loaded()` intentionally carries no `var` parameter because Qt 6 QML
// marshals `var` signal args through QVariantList/QVariantMap, breaking
// `Array.isArray()`. Callers read pure JS values via `store.json()`.
Scope {
    id: root

    required property string path
    property int debounceMs: 0
    property bool watchChanges: false
    property int echoSuppressMs: 450
    property bool passiveMode: false
    property bool pretty: true

    property bool ready: false
    property bool loadedFromFile: false

    property string _rawText: ""
    property var _pendingPayload: undefined
    property bool _hasPending: false
    property bool _pendingImmediate: false
    property string _lastWrittenText: ""
    property string _lastCorruptText: ""
    property bool _backingUp: false
    property bool _initialLoadDone: false

    signal loaded()
    signal loadFailed()

    function json() {
        if (root._rawText === "") return null;
        return JSON.parse(root._rawText);
    }

    function _writePayload(data) {
        if (root.passiveMode || data === undefined) return;
        root.loadedFromFile = true;
        const serialized = root.pretty ? JSON.stringify(data, null, 2) : JSON.stringify(data);
        root._rawText = serialized;
        root._lastWrittenText = serialized;
        store.setText(serialized);
    }

    function scheduleSave(payload) {
        if (root.passiveMode) return;
        root._pendingPayload = payload;
        root._hasPending = true;
        if (!root.ready || root._backingUp) return;
        if (root.debounceMs > 0) {
            saveTimer.restart();
        } else {
            saveNow(payload);
        }
    }

    function saveNow(payload) {
        if (root.passiveMode) return;
        saveTimer.stop();
        if (payload !== undefined) {
            root._pendingPayload = payload;
            root._hasPending = true;
        }
        if (!root._hasPending || root._pendingPayload === undefined) return;
        if (!root.ready || root._backingUp) {
            root._pendingImmediate = true;
            return;
        }
        const data = root._pendingPayload;
        root._pendingPayload = undefined;
        root._hasPending = false;
        root._pendingImmediate = false;
        root._writePayload(data);
    }

    function _flushPending() {
        if (!root._hasPending || root.passiveMode || !root.ready || root._backingUp) return;
        if (root._pendingImmediate || root.debounceMs <= 0) {
            root.saveNow();
        } else {
            saveTimer.restart();
        }
    }

    function _backupCorrupt(raw: string) {
        if (root.passiveMode || !root.path || raw === root._lastCorruptText) {
            root._finishCorruptBackup();
            return;
        }
        root._lastCorruptText = raw;
        root._backingUp = true;
        const ts = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss-zzz");
        const dst = root.path + ".corrupt-" + ts;
        console.warn("JsonStore: backing up corrupt file to", dst);
        backupProc.command = ["cp", "--", root.path, dst];
        backupProc.running = true;
    }

    function _finishCorruptBackup() {
        root._backingUp = false;
        root._initialLoadDone = true;
        root.ready = true;
        if (root._hasPending) {
            root.saveNow();
            root.loaded();
        } else {
            root.loadFailed();
        }
    }

    function reload() {
        root._lastWrittenText = "";
        store.reload();
    }

    Component.onDestruction: {
        if (root._hasPending && root.ready && !root._backingUp && !root.passiveMode) {
            root.saveNow();
        }
    }

    Timer {
        id: saveTimer
        interval: Math.max(1, root.debounceMs)
        repeat: false
        onTriggered: {
            if (root._hasPending) root.saveNow();
        }
    }

    Process {
        id: backupProc
        onExited: Qt.callLater(() => root._finishCorruptBackup())
    }

    FileView {
        id: store
        path: root.path
        atomicWrites: true
        printErrors: false
        watchChanges: root.watchChanges

        onFileChanged: {
            if (root.watchChanges) reload();
        }
        onLoaded: {
            if (root._backingUp) return;
            const raw = text();
            if (root._initialLoadDone && root.watchChanges && root._lastWrittenText !== "" && raw === root._lastWrittenText) {
                return;
            }
            try {
                JSON.parse(raw);
            } catch (e) {
                console.warn("JsonStore: failed to parse", root.path, e);
                root._backupCorrupt(raw);
                return;
            }
            const wasInitialDone = root._initialLoadDone;
            root._lastWrittenText = "";
            root._lastCorruptText = "";
            root._initialLoadDone = true;
            root.ready = true;
            if (!wasInitialDone && root._hasPending) {
                // A payload queued before the first load was built from in-memory defaults;
                // writing it would replace the user's saved settings. The file wins.
                console.warn("JsonStore: dropping save queued before", root.path, "loaded");
                saveTimer.stop();
                root._pendingPayload = undefined;
                root._hasPending = false;
                root._pendingImmediate = false;
            }
            root._rawText = raw;
            root.loadedFromFile = true;
            root.loaded();
        }
        onLoadFailed: {
            if (root._backingUp) return;
            const wasInitialDone = root._initialLoadDone;
            root._initialLoadDone = true;
            root.ready = true;
            root.loadFailed();
            if (!wasInitialDone && root._hasPending) {
                root._flushPending();
            }
        }
    }
}
