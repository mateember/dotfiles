import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs
import qs.components
import qs.services
import "../components"

ColumnLayout {
    id: root

    spacing: Theme.spaceM

    property string confirmForgetAddr: ""
    property bool scanning: true

    Component.onCompleted: {
        Bt.setScanRequested("settings", root.scanning);
    }
    Component.onDestruction: {
        Bt.setScanRequested("settings", false);
    }

    function statusText(dev, batPct: int): string {
        if (Bt.isPairing(dev)) return "Pairing…";
        if (Bt.isConnecting(dev)) return "Connecting…";
        if (dev.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
        if (dev.connected) return "Connected" + (batPct >= 0 ? (" · Battery " + batPct + "%") : "");
        if (dev.paired || dev.bonded) return "Paired" + (dev.trusted ? " · Trusted" : "");
        return "Available to pair";
    }

    SettingsPageHeader {
        icon: "bluetooth"
        title: "Bluetooth"
        subtitle: Bt.available ? ("Adapter: " + Bt.adapterName) : "No Bluetooth adapter detected"

        SettingsActionButton {
            visible: Bt.available && Bt.enabled
            icon: Bt.discovering ? "radar" : "search"
            text: root.scanning ? (Bt.discovering ? "Scanning…" : "Scanning") : "Scan"
            active: root.scanning
            onClicked: {
                root.scanning = !root.scanning;
                Bt.setScanRequested("settings", root.scanning);
            }
        }
    }

    BluetoothPairingCard {}

    Rectangle {
        visible: Bt.lastError !== ""
        Layout.fillWidth: true
        implicitHeight: errRow.implicitHeight + 2 * Theme.spaceXs
        radius: Theme.radiusS
        color: Theme.alpha(Theme.danger, 0.14)
        border.width: 1
        border.color: Theme.alpha(Theme.danger, 0.45)

        RowLayout {
            id: errRow
            anchors {
                fill: parent
                margins: Theme.spaceXs
            }
            spacing: Theme.spaceXxs

            Icon { icon: "error"; size: 18; color: Theme.danger }
            StyledText {
                Layout.fillWidth: true
                text: Bt.lastError
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.textStrong
                wrapMode: Text.WordWrap
            }
            IconButton {
                icon: "close"
                implicitWidth: 28
                implicitHeight: 28
                iconSize: 16
                onClicked: Bt.clearError()
            }
        }
    }

    // ---- Adapter Controls ----
    SettingsSection {
        title: "Adapter"

        SettingsRow {
            icon: Bt.icon
            highlighted: Bt.enabled
            title: "Bluetooth"
            subtitle: !Bt.available ? "Unavailable"
                    : !Bt.enabled ? "Off"
                    : Bt.connected.length > 0 ? (Bt.connected.length + " connected") : "On · Ready"

            Toggle {
                checked: Bt.enabled
                enabled: Bt.available
                onToggled: Bt.toggle()
            }
        }

        SettingsRow {
            visible: Bt.available && Bt.enabled
            icon: "visibility"
            title: "Discoverable to Nearby Devices"
            subtitle: Bt.discoverable ? "Visible as " + Bt.adapterName : "Hidden from new pairing requests"

            Toggle {
                checked: Bt.discoverable
                onToggled: Bt.setDiscoverable(!Bt.discoverable)
            }
        }
    }

    // ---- Paired Devices ----
    SettingsSection {
        visible: Bt.available && Bt.enabled
        title: "Paired Devices"
        description: Bt.pairedDevices.length > 0 ? "Tap to connect/disconnect, or manage trust and removal" : "No paired devices yet"
        cardVisible: Bt.pairedDevices.length > 0

        Repeater {
            model: Bt.pairedDevices
            delegate: SettingsRow {
                id: devRow
                required property BluetoothDevice modelData
                readonly property int batPct: Bt.deviceBattery(modelData)
                readonly property bool confirming: root.confirmForgetAddr === modelData.address

                icon: Bt.deviceIcon(modelData)
                highlighted: modelData.connected && !Bt.isPairing(modelData) && !Bt.isConnecting(modelData)
                clickable: true
                title: modelData.name || modelData.address
                subtitle: root.statusText(modelData, batPct) + " · " + modelData.address
                onClicked: {
                    root.confirmForgetAddr = "";
                    Bt.activate(devRow.modelData);
                }

                SettingsActionButton {
                    readonly property bool busy: Bt.isConnecting(devRow.modelData) || devRow.modelData.state === BluetoothDeviceState.Disconnecting
                    variant: (devRow.modelData.connected && !busy) ? "accent" : "subtle"
                    text: Bt.isConnecting(devRow.modelData) ? "Connecting…"
                        : devRow.modelData.state === BluetoothDeviceState.Disconnecting ? "Disconnecting…"
                        : devRow.modelData.connected ? "Disconnect" : "Connect"
                    buttonEnabled: !busy
                    onClicked: Bt.activate(devRow.modelData)
                }

                IconButton {
                    icon: devRow.modelData.trusted ? "verified_user" : "shield"
                    highlighted: devRow.modelData.trusted
                    implicitWidth: 36
                    implicitHeight: 36
                    onClicked: Bt.setTrusted(devRow.modelData, !devRow.modelData.trusted)
                }

                SettingsActionButton {
                    variant: devRow.confirming ? "danger" : "subtle"
                    icon: "delete"
                    text: devRow.confirming ? "Confirm" : ""
                    onClicked: {
                        if (devRow.confirming) {
                            root.confirmForgetAddr = "";
                            Bt.forget(devRow.modelData);
                        } else {
                            root.confirmForgetAddr = devRow.modelData.address;
                        }
                    }
                }
            }
        }
    }

    // ---- Nearby Available Devices ----
    SettingsSection {
        visible: Bt.available && Bt.enabled
        title: "Nearby Devices"
        description: Bt.discovering
            ? ("Scanning for nearby devices… (" + Bt.discoveredDevices.length + " found)")
            : "Press Scan above to search for new Bluetooth devices"

        StyledText {
            visible: Bt.discoveredDevices.length === 0
            Layout.fillWidth: true
            Layout.margins: Theme.spaceS
            horizontalAlignment: Text.AlignHCenter
            color: Theme.textDim
            text: Bt.discovering ? "Looking for nearby Bluetooth devices…" : "No new devices discovered"
        }

        Repeater {
            model: Bt.discoveredDevices
            delegate: SettingsRow {
                id: nearRow
                required property BluetoothDevice modelData
                readonly property bool pairingNow: Bt.isPairing(modelData)
                icon: Bt.deviceIcon(modelData)
                iconColor: pairingNow ? Theme.accent : Theme.text
                clickable: !pairingNow
                title: modelData.name || modelData.address
                subtitle: root.statusText(modelData, -1) + " · " + modelData.address
                onClicked: Bt.activate(nearRow.modelData)

                SettingsActionButton {
                    variant: nearRow.pairingNow ? "subtle" : "accent"
                    text: nearRow.pairingNow ? "Cancel" : "Pair"
                    onClicked: nearRow.pairingNow ? Bt.cancelPairing() : Bt.activate(nearRow.modelData)
                }
            }
        }
    }
}
