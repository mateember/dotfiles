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
    property bool _ignoreNextChange: false

    signal loaded()
    signal loadFailed()

    function json() {
        if (root._rawText === "") return null;
        return JSON.parse(root._rawText);
    }

    function scheduleSave(payload) {
        if (root.passiveMode) return;
        root._pendingPayload = payload;
        root._hasPending = true;
        if (root.debounceMs > 0) {
            saveTimer.restart();
        } else {
            saveNow(payload);
        }
    }

    function saveNow(payload) {
        if (root.passiveMode) return;
        saveTimer.stop();
        const data = (payload !== undefined) ? payload : root._pendingPayload;
        root._hasPending = false;
        if (data === undefined) return;
        root.loadedFromFile = true;
        if (root.watchChanges) {
            root._ignoreNextChange = true;
            echoTimer.restart();
        }
        const serialized = root.pretty ? JSON.stringify(data, null, 2) : JSON.stringify(data);
        root._rawText = serialized;
        store.setText(serialized);
    }

    function reload() {
        store.reload();
    }

    Timer {
        id: saveTimer
        interval: Math.max(1, root.debounceMs)
        repeat: false
        onTriggered: {
            if (root._hasPending) root.saveNow(root._pendingPayload);
        }
    }

    Timer {
        id: echoTimer
        interval: Math.max(50, root.echoSuppressMs)
        repeat: false
        onTriggered: root._ignoreNextChange = false
    }

    FileView {
        id: store
        path: root.path
        atomicWrites: true
        printErrors: false
        watchChanges: root.watchChanges

        onFileChanged: {
            if (root._ignoreNextChange) return;
            reload();
        }
        onLoaded: {
            try {
                const raw = text();
                JSON.parse(raw);
                root._rawText = raw;
                root.loadedFromFile = true;
                root.loaded();
            } catch (e) {
                console.warn("JsonStore: failed to parse", root.path, e);
            }
            root.ready = true;
        }
        onLoadFailed: {
            root.ready = true;
            root.loadFailed();
        }
    }
}
