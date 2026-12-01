import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs
import qs.components
import qs.services

// Bluetooth: on/off, device list, and connected device battery levels.
BarButton {
    id: root

    visible: Bt.available
    active: pop.open
    tooltip: !Bt.enabled ? "Bluetooth · Off"
           : Bt.connected.length === 1 ? (`Bluetooth · ${Bt.connected[0].name}` + (Bt.primaryBattery >= 0 ? ` (${Bt.primaryBattery}%)` : ""))
           : Bt.connected.length > 1 ? (`Bluetooth · ${Bt.connected.length} devices connected`)
           : "Bluetooth · On"
    tooltipSubtext: "Middle-click to toggle"
    onClicked: button => button === Qt.MiddleButton ? Bt.toggle() : pop.toggle()

    RowLayout {
        spacing: 4

        Icon { icon: Bt.icon; color: Bt.connected.length > 0 ? Theme.accent : Theme.text }

        StyledText {
            visible: Bt.enabled && Bt.primaryBattery >= 0
            text: Bt.primaryBattery + "%"
            font.pixelSize: Theme.fontSizeSmall
            font.features: { "tnum": 1 }
        }
    }

    Popup {
        id: pop
        name: "bluetooth"
        anchorItem: root

        backHandler: () => pop.activeContent ? pop.activeContent.handleBack() : false

        contentComponent: Component {
            ColumnLayout {
                id: btContent
                spacing: Theme.spaceXs

                property bool discoveredOpen: Bt.pairedDevices.length === 0
                property string confirmForgetAddr: ""
                readonly property bool shouldScan: pop.open && Bt.enabled && discoveredOpen

                function handleBack(): bool {
                    if (Bt.pairingPrompt !== null) {
                        Bt.respondPrompt(false, "");
                        return true;
                    }
                    if (confirmForgetAddr !== "") {
                        clearConfirmForget();
                        return true;
                    }
                    return false;
                }

                function armConfirmForget(addr: string) {
                    confirmForgetAddr = addr;
                    forgetResetTimer.restart();
                }

                function clearConfirmForget() {
                    confirmForgetAddr = "";
                    forgetResetTimer.stop();
                }

                function statusText(dev, batPct: int): string {
                    if (Bt.isPairing(dev)) return "Pairing…";
                    if (Bt.isConnecting(dev)) return "Connecting…";
                    if (dev.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…";
                    if (dev.connected) return "Connected" + (batPct >= 0 ? ` · ${batPct}%` : "");
                    if (dev.paired || dev.bonded) return "Paired";
                    return "Click to pair & connect";
                }

                onShouldScanChanged: Bt.setScanRequested("popup", shouldScan)
                Component.onCompleted: if (shouldScan) Bt.setScanRequested("popup", true)
                Component.onDestruction: Bt.setScanRequested("popup", false)

                Timer {
                    id: forgetResetTimer
                    interval: 4000
                    onTriggered: btContent.confirmForgetAddr = ""
                }

                Connections {
                    target: Bt
                    function onPairedDevicesChanged() {
                        if (pop.open && Bt.pairedDevices.length === 0)
                            btContent.discoveredOpen = true;
                    }
                }

                PopupHeader {
                    title: "Bluetooth"
                    Toggle { checked: Bt.enabled; onToggled: Bt.toggle(); anchors.verticalCenter: parent.verticalCenter }
                    IconButton { icon: "settings"; onClicked: { Popups.close(); SettingsState.openPage("bluetooth", ""); } }
                }

                BluetoothPairingCard {}

                StyledText {
                    visible: Bt.lastError !== ""
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.danger
                    wrapMode: Text.WordWrap
                    text: Bt.lastError
                }

                StyledText {
                    visible: !Bt.enabled
                    text: "Bluetooth is off"
                    color: Theme.textDim
                }

                // ---- Paired devices (hidden when none are paired) ----
                StyledText {
                    visible: Bt.enabled && Bt.pairedDevices.length > 0
                    Layout.fillWidth: true
                    text: "Paired devices"
                    font.weight: Font.DemiBold
                }

                ListView {
                    visible: Bt.enabled && Bt.pairedDevices.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(contentHeight, 200)
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: Bt.enabled ? Bt.pairedDevices : []
                    delegate: ListItem {
                        id: pairedRow
                        required property BluetoothDevice modelData
                        readonly property bool confirmingForget: btContent.confirmForgetAddr !== "" && btContent.confirmForgetAddr === modelData.address
                        readonly property int batPct: Bt.deviceBattery(modelData)

                        width: ListView.view.width
                        icon: confirmingForget ? "delete" : Bt.deviceIcon(modelData)
                        iconColor: confirmingForget ? Theme.destructive : (highlighted ? Theme.accent : Theme.text)
                        text: modelData.name || modelData.address
                        highlighted: modelData.connected && !Bt.isPairing(modelData) && !Bt.isConnecting(modelData) && !confirmingForget
                        subtextColor: confirmingForget ? Theme.destructive : Theme.textDim
                        subtext: confirmingForget ? "Right-click again to forget" : btContent.statusText(modelData, batPct)

                        onClicked: button => {
                            if (button === Qt.RightButton) {
                                if (pairedRow.confirmingForget) {
                                    btContent.clearConfirmForget();
                                    Bt.forget(pairedRow.modelData);
                                } else {
                                    btContent.armConfirmForget(pairedRow.modelData.address);
                                }
                            } else {
                                if (pairedRow.confirmingForget) {
                                    btContent.clearConfirmForget();
                                    return;
                                }
                                btContent.clearConfirmForget();
                                Bt.activate(pairedRow.modelData);
                            }
                        }

                        RowLayout {
                            visible: pairedRow.batPct >= 0 && !pairedRow.confirmingForget
                            spacing: 2
                            Icon {
                                icon: Bt.batteryIcon(pairedRow.batPct)
                                size: 16
                                color: pairedRow.batPct <= 20 ? Theme.danger : Theme.textDim
                            }
                            StyledText {
                                text: pairedRow.batPct + "%"
                                font.pixelSize: Theme.fontSizeSmall
                                color: pairedRow.batPct <= 20 ? Theme.danger : Theme.textDim
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                }

                StyledText {
                    visible: Bt.enabled && Bt.pairedDevices.length > 0
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                    text: "Right-click twice to forget a device."
                }

                Separator {
                    visible: Bt.enabled && Bt.pairedDevices.length > 0
                }

                // ---- Discovered / Available devices (collapsible dropdown) ----
                ListItem {
                    visible: Bt.enabled
                    icon: btContent.discoveredOpen ? "expand_less" : "expand_more"
                    text: "Available devices"
                    subtext: !btContent.discoveredOpen ? "Click to scan for new devices"
                           : Bt.discovering ? (Bt.discoveredDevices.length > 0
                               ? `Searching… · ${Bt.discoveredDevices.length} found`
                               : "Searching for devices…")
                           : `${Bt.discoveredDevices.length} found`
                    onClicked: {
                        btContent.clearConfirmForget();
                        btContent.discoveredOpen = !btContent.discoveredOpen;
                    }

                    Icon {
                        visible: btContent.discoveredOpen && Bt.discovering
                        icon: "radar"
                        size: 16
                        color: Theme.accent
                    }
                }

                ListView {
                    visible: Bt.enabled && btContent.discoveredOpen && Bt.discoveredDevices.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(contentHeight, 220)
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: (Bt.enabled && btContent.discoveredOpen) ? Bt.discoveredDevices : []
                    delegate: ListItem {
                        id: discRow
                        required property BluetoothDevice modelData
                        readonly property bool pairingNow: Bt.isPairing(modelData)
                        width: ListView.view.width
                        icon: Bt.deviceIcon(modelData)
                        iconColor: pairingNow ? Theme.accent : Theme.text
                        text: modelData.name || modelData.address
                        subtext: btContent.statusText(modelData, -1)
                        onClicked: button => {
                            if (button === Qt.LeftButton) {
                                btContent.clearConfirmForget();
                                Bt.activate(discRow.modelData);
                            }
                        }

                        IconButton {
                            visible: discRow.pairingNow
                            icon: "close"
                            tooltip: "Cancel pairing"
                            implicitWidth: 28
                            implicitHeight: 28
                            iconSize: 16
                            onClicked: Bt.cancelPairing()
                        }
                    }
                }
            }
        }
    }
}
