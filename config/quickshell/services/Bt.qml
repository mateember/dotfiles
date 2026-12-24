pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Bluetooth

// BlueZ state via Quickshell.Bluetooth + UPower battery fallback + BlueZ Agent1 via bluetoothctl.
// Quickshell.Bluetooth wraps Adapter1/Device1/Battery1 only and does not register an org.bluez.Agent1;
// without a registered agent, BlueZ disables Pairable/bondable on the controller and rejects pairing
// and untrusted profile authorization.
Singleton {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool available: adapter !== null
    readonly property bool enabled: adapter?.enabled ?? false
    readonly property bool discovering: adapter?.discovering ?? false
    readonly property bool discoverable: adapter?.discoverable ?? false
    readonly property string adapterName: adapter?.name || "Bluetooth Adapter"
    readonly property var devices: (adapter?.devices.values ?? []).slice().sort((a, b) =>
        (b.connected - a.connected) || (b.paired - a.paired) || (a.name || "").localeCompare(b.name || ""))
    readonly property var connected: devices.filter(d => d.connected && !d.pairing && d.address !== root.pendingPairAddress)
    readonly property var pairedDevices: devices.filter(d =>
        d.paired || d.bonded || (d.connected && !d.pairing && d.address !== root.pendingPairAddress))
    // Unnamed devices advertise their MAC as the name; hide those unless actively pairing.
    readonly property var discoveredDevices: devices
        .filter(d => !d.paired && !d.bonded
            && (!d.connected || d.pairing || d.address === root.pendingPairAddress)
            && (d.pairing || d.address === root.pendingPairAddress || !/^([0-9A-F]{2}[:-]){5}[0-9A-F]{2}$/i.test(d.name || "")))
        .sort((a, b) => (b.pairing - a.pairing) || (a.name || "").localeCompare(b.name || ""))

    // Pairing & post-pair profile-connect state.
    property string pendingPairAddress: ""
    property string pendingPairName: ""
    property bool _pairObservedActive: false
    property string postPairConnectAddress: ""
    property bool _postPairRetried: false
    property string _queuedConnectAddress: ""
    property string lastError: ""

    // Active interactive BlueZ agent prompt:
    // null | { kind: "confirm"|"authorize"|"service"|"passkey"|"pin"|"display_passkey"|"display_pin",
    //          deviceName: string, passkey: string, service: string }
    property var pairingPrompt: null
    property bool agentReady: false
    property string _agentBuf: ""

    // Owner-keyed discovery requests (e.g. "popup", "settings") + pause hold during pair/connect.
    property var _scanOwners: ({})
    property bool _scanPauseHeld: false
    readonly property bool scanningRequested: Object.keys(_scanOwners).length > 0
    readonly property bool busyPairingOrConnecting: pendingPairAddress !== ""
        || postPairConnectAddress !== ""
        || _scanPauseHeld
        || devices.some(d => d.pairing || d.state === BluetoothDeviceState.Connecting)
    readonly property bool wantDiscovering: enabled && scanningRequested && !busyPairingOrConnecting

    readonly property BluetoothDevice pendingPairDevice: pendingPairAddress !== ""
        ? (devices.find(d => d.address === pendingPairAddress) ?? null) : null
    readonly property BluetoothDevice postPairDevice: postPairConnectAddress !== ""
        ? (devices.find(d => d.address === postPairConnectAddress) ?? null) : null

    // UPower fallback battery percentages keyed by uppercase MAC ("AA:BB:CC:DD:EE:FF": 85)
    property var upowerBatteries: ({})

    readonly property string icon: !enabled ? "bluetooth_disabled"
                                 : connected.length > 0 ? "bluetooth_connected" : "bluetooth"

    // Primary connected device battery (0..100 or -1 if none)
    readonly property int primaryBattery: {
        for (const d of root.connected) {
            const b = root.deviceBattery(d);
            if (b >= 0) return b;
        }
        return -1;
    }

    function toggle() { if (root.adapter) root.adapter.enabled = !root.adapter.enabled; }

    function setScanRequested(owner: string, on: bool) {
        const key = owner || "default";
        const next = Object.assign({}, root._scanOwners);
        if (on) next[key] = true;
        else delete next[key];
        root._scanOwners = next;
        _syncDiscovery();
    }

    // Backwards-compatible wrapper for single-caller discovery toggles.
    function setDiscovering(on: bool) {
        setScanRequested("default", on);
    }

    function setDiscoverable(on: bool) {
        if (root.adapter && root.adapter.enabled)
            root.adapter.discoverable = on;
    }
    function setTrusted(device, on: bool) {
        if (device) device.trusted = on;
    }

    function isPairing(device): bool {
        return !!device && (device.pairing || device.address === root.pendingPairAddress);
    }

    function isConnecting(device): bool {
        return !!device && (device.state === BluetoothDeviceState.Connecting
            || device.address === root.postPairConnectAddress
            || device.address === root._queuedConnectAddress);
    }

    function clearError() {
        root.lastError = "";
        errorClearTimer.stop();
    }

    function _setError(msg: string) {
        root.lastError = msg;
        errorClearTimer.restart();
    }

    function _holdScanPause(ms: int) {
        root._scanPauseHeld = true;
        scanPauseTimer.interval = Math.max(500, ms);
        scanPauseTimer.restart();
        _syncDiscovery();
    }

    function _syncDiscovery() {
        if (!root.adapter) {
            scanStartTimer.stop();
            return;
        }
        if (!root.wantDiscovering) {
            scanStartTimer.stop();
            if (root.adapter.enabled && root.adapter.discovering)
                root.adapter.discovering = false;
        } else if (!root.adapter.discovering) {
            scanStartTimer.restart();
        }
    }

    onWantDiscoveringChanged: _syncDiscovery()
    onEnabledChanged: {
        if (!enabled) {
            _resetPairingState();
            _resetPostPairState();
            clearError();
            agentReady = false;
            _agentBuf = "";
            agentRestartTimer.stop();
        }
        _syncDiscovery();
    }

    function _resetPairingState() {
        pairStartTimer.stop();
        pairTimeoutTimer.stop();
        pairFailCheckTimer.stop();
        root.pendingPairAddress = "";
        root.pendingPairName = "";
        root._pairObservedActive = false;
        root.pairingPrompt = null;
    }

    function _resetPostPairState() {
        postPairWindowTimer.stop();
        postPairRetryTimer.stop();
        postPairDoneTimer.stop();
        root.postPairConnectAddress = "";
        root._postPairRetried = false;
    }

    // Connected → disconnect. Paired → pause scan, trust + connect.
    // Unpaired → ensure BlueZ agent & pairable, pause scan, pair(), then trust + connect profiles.
    function activate(device) {
        if (!device) return;
        clearError();

        // Ignore duplicate clicks while a transition is already in flight.
        if (isPairing(device) || isConnecting(device) || device.state === BluetoothDeviceState.Disconnecting)
            return;

        if (device.connected) {
            if (root.postPairConnectAddress === device.address) _resetPostPairState();
            device.disconnect();
            return;
        }

        if (device.paired || device.bonded) {
            const wasDiscovering = root.discovering;
            _holdScanPause(4000);
            if (!device.trusted) device.trusted = true;
            if (wasDiscovering) {
                root._queuedConnectAddress = device.address;
                queuedConnectTimer.restart();
            } else {
                device.connect();
            }
            return;
        }

        // Unpaired device: make sure our BlueZ Agent1 is running and set as default.
        if (!agentProc.running && root.available && root.enabled)
            agentProc.running = true;
        else if (agentProc.running && root.agentReady)
            agentProc.write("default-agent\n");

        const wasDiscovering = root.discovering;
        const waitMs = (!root.agentReady) ? 450 : (wasDiscovering ? 200 : 40);

        _resetPostPairState();
        root.pairingPrompt = null;
        root.pendingPairAddress = device.address;
        root.pendingPairName = device.name || device.address;
        root._pairObservedActive = false;
        _syncDiscovery();

        pairTimeoutTimer.restart();
        pairStartTimer.interval = waitMs;
        pairStartTimer.restart();
    }

    function cancelPairing() {
        const prompt = root.pairingPrompt;
        const dev = root.pendingPairDevice ?? root.devices.find(d => d.pairing) ?? null;
        if (prompt && agentProc.running) {
            if (prompt.kind === "confirm" || prompt.kind === "authorize" || prompt.kind === "service")
                agentProc.write("no\n");
            else if (prompt.kind === "passkey" || prompt.kind === "pin")
                agentProc.write("\n");
        }
        if (dev && dev.pairing) dev.cancelPair();
        _resetPairingState();
    }

    function respondPrompt(accepted: bool, value: string) {
        const prompt = root.pairingPrompt;
        if (!prompt) return;
        root.pairingPrompt = null;

        if (prompt.kind === "display_passkey" || prompt.kind === "display_pin") {
            if (!accepted) cancelPairing();
            return;
        }

        if (!agentProc.running) return;
        if (prompt.kind === "confirm" || prompt.kind === "authorize" || prompt.kind === "service") {
            agentProc.write(accepted ? "yes\n" : "no\n");
        } else if (prompt.kind === "passkey" || prompt.kind === "pin") {
            if (accepted && (value || "").trim() !== "")
                agentProc.write((value || "").trim() + "\n");
            else
                agentProc.write("\n");
        }
        if (!accepted && root.pendingPairDevice && root.pendingPairDevice.pairing)
            root.pendingPairDevice.cancelPair();
    }

    function forget(device) {
        if (!device) return;
        if (root.pendingPairAddress === device.address) _resetPairingState();
        if (root.postPairConnectAddress === device.address) _resetPostPairState();
        device.forget();
    }

    function _completePairAndConnect(device) {
        if (!device) return;
        const addr = device.address;
        const path = device.dbusPath || "";
        _resetPairingState();

        // Mark trusted immediately so BlueZ allows A2DP/HFP/AVRCP profiles and future auto-reconnects.
        if (!device.trusted) device.trusted = true;

        root.postPairConnectAddress = addr;
        root._postPairRetried = false;
        _holdScanPause(5000);
        postPairWindowTimer.restart();
        _connectProfiles(device, path);
    }

    // Quickshell's BluetoothDevice.connect() returns early when device.connected is already true
    // (which happens on BlueZ's temporary pairing ACL link before audio profiles attach).
    // Calling org.bluez.Device1.Connect via busctl attaches profiles over the live ACL link.
    function _connectProfiles(device, dbusPath: string) {
        if (!device) return;
        if (device.connected && dbusPath && dbusPath.startsWith("/org/bluez/")) {
            if (connectProc.running) connectProc.running = false;
            connectProc.command = ["busctl", "--system", "call", "org.bluez", dbusPath, "org.bluez.Device1", "Connect"];
            connectProc.running = true;
        } else {
            device.connect();
        }
    }

    function _activePairDeviceName(): string {
        if (root.pendingPairName !== "") return root.pendingPairName;
        const pairingDev = root.devices.find(d => d.pairing);
        if (pairingDev) return pairingDev.name || pairingDev.address;
        return "Bluetooth device";
    }

    function _surfacePairingPrompt() {
        const settingsOnBt = SettingsState.open && SettingsState.activePage === "bluetooth";
        const popupOnBt = Popups.current.startsWith("bluetooth@");
        if (settingsOnBt || popupOnBt) return;
        const scr = Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        if (scr) Popups.open("bluetooth@" + scr);
    }

    function _normalizeMac(raw: string): string {
        const s = (raw || "").trim();
        const m = s.match(/([0-9A-Fa-f]{2}(?:[:_-][0-9A-Fa-f]{2}){5})/);
        return m ? m[1].replace(/[_-]/g, ":").toUpperCase() : "";
    }

    function _extractAgentDevice(beforeText: string, inlineHint: string): var {
        const hint = (inlineHint || "").trim();
        if (hint !== "") {
            const mac = _normalizeMac(hint);
            return { address: mac, name: mac !== "" ? "" : hint };
        }
        const ctx = beforeText || "";
        // Explicit BlueZ device object path if printed in agent context.
        let lastMac = "";
        const pathRe = /\/org\/bluez\/[^/\s]+\/dev_([0-9A-Fa-f]{2}(?:_[0-9A-Fa-f]{2}){5})/g;
        let pm;
        while ((pm = pathRe.exec(ctx)) !== null)
            lastMac = pm[1].replace(/_/g, ":").toUpperCase();
        if (lastMac !== "")
            return { address: lastMac, name: "" };

        // Preceding connection/pairing state changes. [NEW] Device lines are ignored: discovery
        // is usually running while pairing, so they mostly name unrelated nearby devices.
        const evRe = /\[CHG\]\s+Device\s+([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5})\s+(?:Connected|Paired|Bonded|ServicesResolved):\s+yes/g;
        let em;
        while ((em = evRe.exec(ctx)) !== null)
            lastMac = em[1].toUpperCase();
        return { address: lastMac, name: "" };
    }

    function _deviceNameForAgent(devInfo): string {
        if (devInfo && devInfo.address) {
            const dev = root.devices.find(d => (d.address || "").toUpperCase() === devInfo.address);
            if (dev) return dev.name || dev.address;
            return devInfo.address;
        }
        if (devInfo && devInfo.name) return devInfo.name;
        return _activePairDeviceName();
    }

    function _matchesAgentTarget(devInfo, allowedAddresses): bool {
        if (!allowedAddresses || allowedAddresses.length === 0) return false;
        if (devInfo && devInfo.address)
            return allowedAddresses.indexOf(devInfo.address) >= 0;
        if (devInfo && devInfo.name) {
            const target = devInfo.name.toLowerCase();
            if (root.pendingPairName !== "" && root.pendingPairName.toLowerCase() === target
                && allowedAddresses.indexOf(root.pendingPairAddress.toUpperCase()) >= 0)
                return true;
            return root.devices.some(d =>
                allowedAddresses.indexOf((d.address || "").toUpperCase()) >= 0
                && (d.name || "").toLowerCase() === target);
        }
        // BlueZ bluetoothctl does not print the device path inside request_authorization /
        // authorize_service itself; only auto-accept when no other device is actively pairing.
        return !root.devices.some(d => d.pairing && allowedAddresses.indexOf((d.address || "").toUpperCase()) < 0);
    }

    function _handleAgentChunk(raw: string) {
        // Strip ANSI escape codes and backspace erasures emitted by bluetoothctl's readline shell.
        let clean = raw
            .replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, "")
            .replace(/\x1b\][^\x07]*\x07/g, "")
            .replace(/\r/g, "\n");
        while (clean.indexOf("\x08") >= 0)
            clean = clean.replace(/[^\n]\x08|\x08/g, "");

        root._agentBuf += clean;
        if (root._agentBuf.length > 2048)
            root._agentBuf = root._agentBuf.slice(-2048);

        if (root._agentBuf.indexOf("Agent registered") >= 0) {
            const idx = root._agentBuf.lastIndexOf("Agent registered");
            root._agentBuf = root._agentBuf.slice(idx + "Agent registered".length);
            root.agentReady = true;
            if (agentProc.running) agentProc.write("default-agent\n");
        }

        // 1. Numeric passkey confirmation (phones, laptops, some speakers).
        let m = root._agentBuf.match(/Confirm passkey (\d{4,6}) \(yes\/no\):/);
        if (m) {
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            root.pairingPrompt = {
                kind: "confirm",
                deviceName: _activePairDeviceName(),
                passkey: m[1],
                service: ""
            };
            _surfacePairingPrompt();
            return;
        }

        // 2. Just Works / authorization confirmation.
        m = root._agentBuf.match(/Accept pairing(?: with ([^\n(]+))? \(yes\/no\):/);
        if (m) {
            const before = root._agentBuf.slice(0, m.index);
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            const devInfo = _extractAgentDevice(before, m[1] || "");
            const allowed = root.pendingPairAddress !== "" ? [root.pendingPairAddress.toUpperCase()] : [];
            if (_matchesAgentTarget(devInfo, allowed)) {
                if (agentProc.running) agentProc.write("yes\n");
            } else {
                root.pairingPrompt = {
                    kind: "authorize",
                    deviceName: _deviceNameForAgent(devInfo),
                    passkey: "",
                    service: ""
                };
                _surfacePairingPrompt();
            }
            return;
        }

        // 3. Profile/service authorization (e.g. A2DP/HFP right after pairing before Trusted settles).
        m = root._agentBuf.match(/Authorize service ([^\s]+) \(yes\/no\):/);
        if (m) {
            const before = root._agentBuf.slice(0, m.index);
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            const devInfo = _extractAgentDevice(before, "");
            const allowed = [];
            if (root.pendingPairAddress !== "") allowed.push(root.pendingPairAddress.toUpperCase());
            if (root.postPairConnectAddress !== "") allowed.push(root.postPairConnectAddress.toUpperCase());
            if (_matchesAgentTarget(devInfo, allowed)) {
                if (agentProc.running) agentProc.write("yes\n");
            } else {
                root.pairingPrompt = {
                    kind: "service",
                    deviceName: _deviceNameForAgent(devInfo),
                    passkey: "",
                    service: m[1]
                };
                _surfacePairingPrompt();
            }
            return;
        }

        // 4. Passkey entry (legacy/keyboard-entry devices).
        m = root._agentBuf.match(/Enter passkey \([^)]*\):/);
        if (m) {
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            root.pairingPrompt = {
                kind: "passkey",
                deviceName: _activePairDeviceName(),
                passkey: "",
                service: ""
            };
            _surfacePairingPrompt();
            return;
        }

        // 5. Legacy PIN entry.
        m = root._agentBuf.match(/Enter PIN code:/);
        if (m) {
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            root.pairingPrompt = {
                kind: "pin",
                deviceName: _activePairDeviceName(),
                passkey: "",
                service: ""
            };
            _surfacePairingPrompt();
            return;
        }

        // 6. Display passkey / PIN to type on a Bluetooth keyboard.
        m = root._agentBuf.match(/\[agent\]\s*Passkey:\s*([0-9]{4,8})[^\n]*\n/);
        if (m) {
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            root.pairingPrompt = {
                kind: "display_passkey",
                deviceName: _activePairDeviceName(),
                passkey: m[1],
                service: ""
            };
            _surfacePairingPrompt();
            return;
        }

        m = root._agentBuf.match(/\[agent\]\s*PIN code:\s*([^\s\n]+)[^\n]*\n/);
        if (m) {
            root._agentBuf = root._agentBuf.slice(m.index + m[0].length);
            root.pairingPrompt = {
                kind: "display_pin",
                deviceName: _activePairDeviceName(),
                passkey: m[1],
                service: ""
            };
            _surfacePairingPrompt();
            return;
        }
    }

    function deviceBattery(device): int {
        if (!device) return -1;
        if (device.batteryAvailable && device.battery >= 0)
            return Math.round(device.battery * 100);
        const addr = (device.address || "").toUpperCase();
        if (addr && root.upowerBatteries[addr] !== undefined)
            return root.upowerBatteries[addr];
        return -1;
    }

    function batteryIcon(pct: int): string {
        if (pct < 0) return "";
        if (pct <= 15) return "battery_1_bar";
        if (pct <= 35) return "battery_2_bar";
        if (pct <= 55) return "battery_3_bar";
        if (pct <= 75) return "battery_4_bar";
        if (pct <= 90) return "battery_5_bar";
        return "battery_full";
    }

    function deviceIcon(device): string {
        const i = (device && device.icon) ? device.icon : "";
        if (i.includes("headset") || i.includes("headphone")) return "headphones";
        if (i.includes("audio") || i.includes("speaker")) return "speaker";
        if (i.includes("keyboard")) return "keyboard";
        if (i.includes("mouse")) return "mouse";
        if (i.includes("phone")) return "smartphone";
        if (i.includes("gaming") || i.includes("joystick")) return "sports_esports";
        return "bluetooth";
    }

    // ---- Watch active pairing device: pair() → trust → connect profiles ----
    Connections {
        target: root.pendingPairDevice
        function onPairingChanged() {
            const dev = root.pendingPairDevice;
            if (!dev) return;
            if (dev.pairing) {
                root._pairObservedActive = true;
                pairFailCheckTimer.stop();
            } else if (dev.paired || dev.bonded) {
                root._completePairAndConnect(dev);
            } else if (root._pairObservedActive) {
                pairFailCheckTimer.restart();
            }
        }
        function onPairedChanged() {
            const dev = root.pendingPairDevice;
            if (dev && (dev.paired || dev.bonded) && !dev.pairing)
                root._completePairAndConnect(dev);
        }
        function onBondedChanged() {
            const dev = root.pendingPairDevice;
            if (dev && (dev.paired || dev.bonded) && !dev.pairing)
                root._completePairAndConnect(dev);
        }
    }

    // ---- Watch post-pair profile connect: recover if TWS buds drop ACL right after bonding ----
    Connections {
        target: root.postPairDevice
        function onConnectedChanged() {
            const dev = root.postPairDevice;
            if (!dev) return;
            if (!dev.connected && !root._postPairRetried && dev.state !== BluetoothDeviceState.Connecting) {
                root._postPairRetried = true;
                postPairRetryTimer.restart();
            } else if (dev.connected && !connectProc.running) {
                postPairDoneTimer.restart();
            }
        }
        function onStateChanged() {
            const dev = root.postPairDevice;
            if (!dev) return;
            if (dev.connected && dev.state === BluetoothDeviceState.Connected && !connectProc.running)
                postPairDoneTimer.restart();
        }
    }

    // ---- Persistent BlueZ Agent1 via bluetoothctl ----
    Process {
        id: agentProc
        command: ["bluetoothctl", "--agent", "KeyboardDisplay"]
        stdinEnabled: true
        running: root.available && root.enabled
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => root._handleAgentChunk(chunk)
        }
        onExited: {
            root.agentReady = false;
            root._agentBuf = "";
            if (root.available && root.enabled)
                agentRestartTimer.restart();
        }
    }

    Timer {
        id: agentRestartTimer
        interval: 2000
        onTriggered: {
            if (root.available && root.enabled && !agentProc.running)
                agentProc.running = true;
        }
    }

    // Direct D-Bus Connect for post-pair profile attachment when ACL is already up.
    Process {
        id: connectProc
        onExited: code => {
            const dev = root.postPairDevice;
            if (!dev) {
                root._resetPostPairState();
                return;
            }
            if (code === 0) {
                postPairDoneTimer.restart();
            } else if (!dev.connected && !root._postPairRetried) {
                root._postPairRetried = true;
                postPairRetryTimer.restart();
            } else if (!dev.connected) {
                const name = dev.name || dev.address;
                root._resetPostPairState();
                root._setError(`Paired with ${name}, but couldn't connect audio. Click it to retry.`);
            } else {
                postPairDoneTimer.restart();
            }
        }
    }

    Timer {
        id: scanStartTimer
        interval: 350
        onTriggered: {
            if (root.adapter && root.wantDiscovering && !root.adapter.discovering)
                root.adapter.discovering = true;
        }
    }

    Timer {
        id: scanPauseTimer
        interval: 4000
        onTriggered: {
            root._scanPauseHeld = false;
            root._syncDiscovery();
        }
    }

    Timer {
        id: queuedConnectTimer
        interval: 180
        onTriggered: {
            const addr = root._queuedConnectAddress;
            root._queuedConnectAddress = "";
            if (!addr) return;
            const dev = root.devices.find(d => d.address === addr);
            if (dev && !dev.connected && (dev.paired || dev.bonded)) {
                if (!dev.trusted) dev.trusted = true;
                dev.connect();
            }
        }
    }

    Timer {
        id: pairStartTimer
        interval: 180
        onTriggered: {
            const dev = root.pendingPairDevice;
            if (!dev) {
                root._resetPairingState();
                return;
            }
            if (dev.paired || dev.bonded) {
                root._completePairAndConnect(dev);
                return;
            }
            if (root.adapter && root.adapter.enabled && !root.adapter.pairable)
                root.adapter.pairable = true;
            dev.pair();
        }
    }

    Timer {
        id: pairFailCheckTimer
        interval: 450
        onTriggered: {
            const dev = root.pendingPairDevice;
            if (!dev) {
                root._resetPairingState();
                return;
            }
            if (dev.paired || dev.bonded) {
                root._completePairAndConnect(dev);
            } else if (!dev.pairing) {
                const name = root.pendingPairName || dev.name || dev.address;
                root._resetPairingState();
                root._setError(`Couldn't pair with ${name}. Make sure it's in pairing mode.`);
            }
        }
    }

    Timer {
        id: pairTimeoutTimer
        interval: 45000
        onTriggered: {
            const dev = root.pendingPairDevice;
            const name = root.pendingPairName || (dev ? (dev.name || dev.address) : "device");
            if (dev && (dev.paired || dev.bonded)) {
                root._completePairAndConnect(dev);
                return;
            }
            if (dev && dev.pairing) dev.cancelPair();
            root._resetPairingState();
            root._setError(`Pairing with ${name} timed out.`);
        }
    }

    Timer {
        id: postPairRetryTimer
        interval: 650
        onTriggered: {
            const dev = root.postPairDevice;
            if (dev && !dev.connected && dev.state !== BluetoothDeviceState.Connecting) {
                if (!dev.trusted) dev.trusted = true;
                dev.connect();
            }
        }
    }

    Timer {
        id: postPairDoneTimer
        interval: 1200
        onTriggered: {
            if (root.postPairDevice && root.postPairDevice.connected)
                root._resetPostPairState();
        }
    }

    Timer {
        id: postPairWindowTimer
        interval: 10000
        onTriggered: root._resetPostPairState()
    }

    Timer {
        id: errorClearTimer
        interval: 7000
        onTriggered: root.lastError = ""
    }

    // Only spawn the UPower fallback poll when a connected device lacks native BlueZ battery reporting.
    readonly property bool needsUpowerFallback: root.connected.some(d => !d.batteryAvailable || d.battery < 0)

    Timer {
        interval: 30000
        repeat: true
        running: root.needsUpowerFallback
        triggeredOnStart: true
        onTriggered: if (!batProc.running) batProc.running = true
    }

    Process {
        id: batProc
        command: ["python3", Quickshell.shellPath("scripts/hardware-status.py"), "bt-battery"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const m = JSON.parse(text.trim());
                    if (m && typeof m === "object") root.upowerBatteries = m;
                } catch (e) {}
            }
        }
    }
}
