import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import qs
import qs.components
import qs.services

// Wi-Fi, Ethernet & VPN manager via NetworkManager.
// Click a network or VPN to connect/disconnect; secured unknown Wi-Fi networks or
// prompt-only VPNs ask for the password inline.
BarButton {
    id: root

    active: pop.open
    tooltip: Net.wiredConnected ? "Ethernet · Connected"
           : !Net.wifiAvailable ? "Ethernet · Disconnected"
           : !Net.wifiEnabled ? "Wi-Fi · Off"
           : Net.activeWifi ? (`Wi-Fi · ${Net.activeWifi.name} (${Math.round(Net.activeWifi.signalStrength * 100)}%)`)
           : "Network · Disconnected"
    tooltipSubtext: Net.vpnConnected
        ? (`VPN active: ${Net.activeVpn?.name ?? ""}`)
        : (Net.wifiAvailable ? "Click for Wi-Fi, VPN & Tailscale" : "Click for Ethernet, VPN & Tailscale")
    onClicked: pop.toggle()

    Row {
        spacing: 3
        Icon {
            icon: Net.icon
            filled: true
            anchors.verticalCenter: parent.verticalCenter
        }
        Icon {
            visible: Net.vpnConnected
            icon: "vpn_key"
            size: 14
            color: Theme.accent
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Popup {
        id: pop
        name: "network"
        anchorItem: root
        contentWidth: 312

        backHandler: () => pop.activeContent ? pop.activeContent.handleBack() : false

        contentComponent: Component {
            ColumnLayout {
                id: netContent
                spacing: 6

                property var pending: null      // Wi-Fi network waiting for a password
                property string error: ""
                property string confirmForgetName: ""

                Component.onCompleted: {
                    Net.scanning = true;
                    Net.refreshVpns();
                }
                Component.onDestruction: {
                    Net.scanning = false;
                    Net.vpnError = "";
                    Net.vpnSecretUuid = "";
                }

                function armConfirmForget(name: string) {
                    confirmForgetName = name;
                    forgetResetTimer.restart();
                }

                function clearConfirmForget() {
                    confirmForgetName = "";
                    forgetResetTimer.stop();
                }

                function handleBack(): bool {
                    if (pending !== null || Net.vpnSecretUuid !== "") {
                        pending = null;
                        Net.vpnSecretUuid = "";
                        return true;
                    }
                    if (confirmForgetName !== "") {
                        clearConfirmForget();
                        return true;
                    }
                    return false;
                }

                function activate(n) {
                    netContent.error = "";
                    clearConfirmForget();
                    if (n.connected) n.disconnect();
                    else if (n.known || !Net.isSecure(n)) n.connect();
                    else netContent.pending = n;
                }

                Timer {
                    id: forgetResetTimer
                    interval: 4000
                    onTriggered: netContent.confirmForgetName = ""
                }

                PopupHeader {
                    title: Net.wifiAvailable ? "Wi-Fi" : "Network"
                    Toggle {
                        visible: Net.wifiAvailable
                        anchors.verticalCenter: parent.verticalCenter
                        checked: Net.wifiEnabled
                        enabled: Networking.wifiHardwareEnabled
                        onToggled: Net.setWifiEnabled(!Net.wifiEnabled)
                    }
                    Item { visible: Net.wifiAvailable; width: 4; height: 1 }
                }

                // ---- current connection(s): accent-tinted card ----
                Repeater {
                    model: [
                        Net.wiredDevice !== null ? { kind: "wired" } : null,
                        Net.activeWifi ? { kind: "wifi" } : null
                    ].filter(Boolean)
                    delegate: Rectangle {
                        id: cur
                        required property var modelData
                        readonly property bool wired: modelData.kind === "wired"
                        readonly property bool on: wired ? Net.wiredConnected : true
                        Layout.fillWidth: true
                        implicitHeight: 48
                        radius: Theme.radiusS
                        color: !cur.on ? Theme.component
                             : curMouse.containsMouse ? Theme.accentSoftHover : Theme.accentSoft
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                        MouseArea {
                            id: curMouse
                            anchors.fill: parent
                            enabled: !cur.wired
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (Net.activeWifi) netContent.activate(Net.activeWifi)
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 10
                            Rectangle {
                                implicitWidth: 32
                                implicitHeight: 32
                                radius: 16
                                color: cur.on ? Theme.accent : Theme.componentHover
                                Icon {
                                    anchors.centerIn: parent
                                    icon: cur.wired ? "lan" : Net.strengthIcon(Net.activeWifi?.signalStrength ?? 0)
                                    filled: true
                                    size: 18
                                    color: cur.on ? Theme.fgOnAccent : Theme.textDim
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                StyledText {
                                    Layout.fillWidth: true
                                    text: cur.wired ? "Ethernet" : (Net.activeWifi?.name ?? "")
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: cur.wired ? (Net.wiredConnected ? "Connected" : "Cable unplugged")
                                        : Net.activeWifi?.stateChanging ? "Disconnecting…"
                                        : "Connected · " + Math.round((Net.activeWifi?.signalStrength ?? 0) * 100) + "% signal"
                                    font.pixelSize: 12
                                    color: Theme.textDim
                                    elide: Text.ElideRight
                                }
                            }
                            IconButton {
                                icon: "info"
                                iconSize: 18
                                tooltip: "Connection details"
                                onClicked: { Popups.close(); SettingsState.openPage("network", ""); }
                            }
                        }
                    }
                }

                // ---- available Wi-Fi networks ----
                StyledText {
                    visible: Net.wifiAvailable && !Net.wifiEnabled
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    text: Networking.wifiHardwareEnabled ? "Wi-Fi is off" : "Wi-Fi is blocked by a hardware switch"
                    font.pixelSize: 13
                    color: Theme.textDim
                }

                SectionLabel {
                    visible: list.visible && list.count > 0
                    text: "Available"
                }

                ListView {
                    id: list
                    visible: Net.wifiAvailable && Net.wifiEnabled
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(contentHeight, 280)
                    clip: true
                    spacing: 0
                    boundsBehavior: Flickable.StopAtBounds
                    model: (Net.wifiAvailable && Net.wifiEnabled) ? Net.wifiNetworks.filter(n => !n.connected) : []

                    delegate: ColumnLayout {
                        id: entry
                        required property WifiNetwork modelData
                        width: ListView.view.width
                        spacing: 4

                        ListItem {
                            id: wifiRow
                            readonly property bool confirmingForget: entry.modelData.known
                                && netContent.confirmForgetName !== ""
                                && netContent.confirmForgetName === entry.modelData.name

                            icon: confirmingForget ? "delete" : Net.strengthIcon(entry.modelData.signalStrength)
                            iconFilled: !confirmingForget
                            iconColor: confirmingForget ? Theme.destructive : Theme.textDim
                            text: entry.modelData.name
                            subtextColor: confirmingForget ? Theme.destructive : Theme.textFaint
                            subtext: confirmingForget ? "Right-click again to forget"
                                   : entry.modelData.stateChanging ? "Connecting…"
                                   : entry.modelData.known ? "Saved · right-click to forget" : ""
                            onClicked: button => {
                                if (button === Qt.RightButton) {
                                    if (!entry.modelData.known) {
                                        netContent.clearConfirmForget();
                                        return;
                                    }
                                    if (wifiRow.confirmingForget) {
                                        netContent.clearConfirmForget();
                                        entry.modelData.forget();
                                    } else {
                                        netContent.armConfirmForget(entry.modelData.name);
                                    }
                                } else if (button === Qt.LeftButton) {
                                    if (wifiRow.confirmingForget) {
                                        netContent.clearConfirmForget();
                                        return;
                                    }
                                    netContent.activate(entry.modelData);
                                }
                            }

                            Icon {
                                visible: Net.isSecure(entry.modelData) && !wifiRow.confirmingForget
                                icon: "lock"
                                size: 16
                                color: Theme.textFaint
                            }
                        }

                        // Inline password prompt for this network.
                        RowLayout {
                            visible: netContent.pending === entry.modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            Layout.bottomMargin: 4
                            spacing: Theme.spaceXxs
                            TextField {
                                id: psk
                                Layout.fillWidth: true
                                placeholder: "Password"
                                echoMode: TextInput.Password
                                onVisibleChanged: {
                                    text = "";
                                    if (visible) focusInput();
                                }
                                onAccepted: connectBtn.clicked()
                                input.Keys.onEscapePressed: pop.back()
                            }
                            IconButton {
                                id: connectBtn
                                icon: "arrow_forward"
                                highlighted: true
                                onClicked: {
                                    const pw = psk.text;
                                    psk.text = "";
                                    entry.modelData.connectWithPsk(pw);
                                    netContent.pending = null;
                                }
                            }
                        }

                        Connections {
                            target: entry.modelData
                            function onConnectionFailed(reason) {
                                netContent.error = `Couldn't connect to ${entry.modelData.name}: ${ConnectionFailReason.toString(reason)}`;
                            }
                        }
                    }
                }

                StyledText {
                    visible: Net.wifiAvailable && netContent.error !== ""
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    wrapMode: Text.WordWrap
                    text: netContent.error
                    color: Theme.destructive
                    font.pixelSize: 12
                }

                // ---- VPN ----
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    SectionLabel { text: "VPN" }
                    IconButton {
                        icon: "add"
                        implicitWidth: 28
                        implicitHeight: 28
                        iconSize: 18
                        tooltip: "Add VPN"
                        onClicked: { Popups.close(); Net.createVpn(); }
                    }
                    IconButton {
                        icon: "tune"
                        implicitWidth: 28
                        implicitHeight: 28
                        iconSize: 18
                        tooltip: "Connection editor"
                        onClicked: { Popups.close(); Net.openConnectionEditor(); }
                    }
                }

                StyledText {
                    visible: Net.vpns.length === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    font.pixelSize: 12
                    color: Theme.textFaint
                    text: "No VPN profiles. Use + to add one."
                }

                Repeater {
                    model: Net.vpns
                    delegate: ColumnLayout {
                        id: vpnEntry
                        required property var modelData
                        readonly property bool busy: Net.vpnBusyUuid === modelData.uuid || modelData.connecting
                        readonly property string subtitleText: {
                            if (busy) return modelData.connected ? "Disconnecting…" : "Connecting…";
                            if (modelData.connected)
                                return "Connected" + (modelData.server ? " · " + modelData.server : "");
                            return [modelData.server, modelData.kindLabel].filter(Boolean).join(" · ");
                        }

                        Layout.fillWidth: true
                        spacing: 4

                        ListItem {
                            icon: vpnEntry.modelData.connected ? "vpn_lock" : "vpn_key"
                            iconFilled: vpnEntry.modelData.connected
                            text: vpnEntry.modelData.name
                            subtext: vpnEntry.subtitleText
                            highlighted: vpnEntry.modelData.connected
                            enabled: !vpnEntry.busy
                            onClicked: button => {
                                if (button === Qt.RightButton) {
                                    Popups.close();
                                    Net.editVpn(vpnEntry.modelData.uuid);
                                } else {
                                    Net.toggleVpn(vpnEntry.modelData);
                                }
                            }

                            IconButton {
                                icon: "settings"
                                implicitWidth: 28
                                implicitHeight: 28
                                iconSize: 16
                                tooltip: "Edit VPN"
                                anchors.verticalCenter: parent.verticalCenter
                                onClicked: {
                                    Popups.close();
                                    Net.editVpn(vpnEntry.modelData.uuid);
                                }
                            }
                            Toggle {
                                checked: vpnEntry.modelData.connected
                                enabled: !vpnEntry.busy
                                anchors.verticalCenter: parent.verticalCenter
                                onToggled: Net.toggleVpn(vpnEntry.modelData)
                            }
                        }

                        // Inline password prompt if the VPN requires interactive secrets
                        RowLayout {
                            visible: Net.vpnSecretUuid === vpnEntry.modelData.uuid
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            spacing: Theme.spaceXxs

                            TextField {
                                id: vpnPsk
                                Layout.fillWidth: true
                                placeholder: "VPN password"
                                echoMode: TextInput.Password
                                onVisibleChanged: if (visible) { text = ""; focusInput(); }
                                onAccepted: vpnConnectBtn.clicked()
                                input.Keys.onEscapePressed: pop.back()
                            }
                            IconButton {
                                id: vpnConnectBtn
                                icon: "arrow_forward"
                                highlighted: true
                                onClicked: {
                                    const pw = vpnPsk.text;
                                    vpnPsk.text = "";
                                    Net.connectVpn(vpnEntry.modelData.uuid, pw);
                                }
                            }
                        }
                    }
                }

                StyledText {
                    visible: Net.vpnError !== ""
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    wrapMode: Text.WordWrap
                    text: Net.vpnError
                    color: Theme.destructive
                    font.pixelSize: 12
                }

                // ---- footer ----
                Separator { Layout.topMargin: 2 }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: -4
                    implicitHeight: 34
                    radius: Theme.radiusS
                    color: footMouse.containsMouse ? Theme.componentHover : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 4
                        Item { Layout.fillWidth: true }
                        StyledText { text: "Network settings"; font.pixelSize: 13; color: Theme.textDim }
                        Icon { icon: "arrow_forward"; size: 16; color: Theme.textDim }
                    }
                    MouseArea {
                        id: footMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Popups.close(); SettingsState.openPage("network", ""); }
                    }
                }
            }
        }
    }
}
