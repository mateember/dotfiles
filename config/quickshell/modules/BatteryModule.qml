import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

// Laptop battery (UPower). Hidden on machines without one.
BarButton {
    id: root

    visible: Battery.available
    active: pop.open
    tooltip: `Battery ${Math.round(Battery.percent * 100)}% · ${Battery.status}`
    tooltipSubtext: (PowerProfile.available ? `Power mode: ${PowerProfile.label}` : "")
        + (SystemManager.conservationAvailable && SystemManager.conservationEnabled
            ? (PowerProfile.available ? " · 80% limit" : "Conservation mode: 80% limit")
            : "")
    onClicked: pop.toggle()

    Icon {
        icon: Battery.icon
        filled: true
        color: Battery.percent <= 0.1 && !Battery.charging ? Theme.destructive
             : Battery.percent <= 0.2 && !Battery.charging ? Theme.warning
             : Theme.text
    }

    Popup {
        id: pop
        name: "battery"
        anchorItem: root
        contentWidth: 290

        onOpenChanged: if (open) {
            PowerProfile.refresh();
            SystemManager.refreshConservation();
            Brightness.refreshExternals();
            Hypr.refreshLayout();
        }

        contentComponent: Component {
            ColumnLayout {
                spacing: Theme.spaceXs

                PopupHeader {
                    title: "Battery"
                    IconButton { icon: "settings"; onClicked: { Popups.close(); SettingsState.openPage("power", ""); } }
                }

        RowLayout {
            spacing: Theme.spaceS
            Icon { icon: Battery.icon; filled: true; size: 40; color: Theme.accent }
            ColumnLayout {
                spacing: 0
                StyledText {
                    text: Math.round(Battery.percent * 100) + "%"
                    font.pixelSize: Theme.fontSizeTitle
                    font.weight: Font.Bold
                }
                StyledText { text: Battery.status; color: Theme.textDim }
            }
        }

        StyledText {
            visible: Battery.device?.healthSupported ?? false
            text: "Battery health: " + Math.round(Battery.device?.healthPercentage ?? 0) + "%"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.textDim
        }

        Separator { visible: SystemManager.conservationAvailable }

        // Battery conservation mode (Lenovo IdeaPad charge limit: 80% <-> 100%)
        RowLayout {
            visible: SystemManager.conservationAvailable
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon {
                icon: "battery_saver"
                color: SystemManager.conservationEnabled ? Theme.accent : Theme.textDim
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    text: "Conservation mode"
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                StyledText {
                    text: SystemManager.conservationBusy
                        ? "Updating charge limit…"
                        : (SystemManager.conservationEnabled
                            ? "Charge limit: 80%"
                            : "Charge limit: 100%")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                }
            }
            Toggle {
                checked: SystemManager.conservationEnabled
                enabled: !SystemManager.conservationBusy
                onToggled: SystemManager.setConservationMode(!SystemManager.conservationEnabled)
            }
        }

        StyledText {
            visible: SystemManager.conservationAvailable && SystemManager.conservationError !== ""
            Layout.fillWidth: true
            text: SystemManager.conservationError
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.destructive
            wrapMode: Text.WordWrap
        }

        Separator { visible: PowerProfile.available }

        RowLayout {
            visible: PowerProfile.available
            Layout.fillWidth: true
            spacing: Theme.spaceXxs

            StyledText {
                text: "Power mode"
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            StyledText {
                visible: PowerProfile.manual
                text: "Manual"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.textDim
            }

            Rectangle {
                id: autoPill
                readonly property bool active: !PowerProfile.manual
                implicitWidth: autoRow.implicitWidth + 2 * Theme.spaceXxs
                implicitHeight: 26
                radius: height / 2
                color: active ? Theme.accent
                     : autoMouse.containsMouse ? Theme.componentHover
                     : Theme.button

                RowLayout {
                    id: autoRow
                    anchors.centerIn: parent
                    spacing: Theme.spaceXxxs
                    Icon {
                        icon: "hdr_auto"
                        size: 15
                        color: autoPill.active ? Theme.fgOnAccent : Theme.text
                    }
                    StyledText {
                        text: "Auto"
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: autoPill.active ? Theme.fgOnAccent : Theme.text
                    }
                }

                MouseArea {
                    id: autoMouse
                    anchors.fill: parent
                    enabled: PowerProfile.manual
                    hoverEnabled: PowerProfile.manual
                    cursorShape: PowerProfile.manual ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: PowerProfile.setAuto()
                }
            }
        }

        Repeater {
            model: PowerProfile.available ? [
                { mode: "low-power", label: "Power Saver", sub: "Battery mode · low power", icon: "energy_savings_leaf" },
                { mode: "balanced", label: "Balanced", sub: "Standard performance and battery", icon: "speed" },
                { mode: "performance", label: "Performance", sub: "Maximum speed · higher power limit", icon: "bolt" }
            ] : []
            delegate: ListItem {
                required property var modelData
                icon: modelData.icon
                text: modelData.label
                subtext: modelData.sub
                highlighted: PowerProfile.mode === modelData.mode
                onClicked: PowerProfile.setMode(modelData.mode)
            }
        }

        Separator {}

        StyledText {
            text: "Display & effects"
            font.weight: Font.DemiBold
        }

        // Refresh rate toggle (60 Hz / 120 Hz, synced with Display menu)
        RowLayout {
            visible: Brightness.internalPanelAvailable
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon {
                icon: "speed"
                color: Brightness.refreshRate === 60 ? Theme.accent : Theme.text
            }
            StyledText {
                text: "Refresh rate"
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Repeater {
                model: [60, 120]
                delegate: Rectangle {
                    id: batHzPill
                    required property int modelData
                    readonly property bool current: Brightness.refreshRate === modelData
                    implicitWidth: batHzText.implicitWidth + 2 * Theme.spaceXs
                    implicitHeight: 26
                    radius: height / 2
                    color: current ? Theme.accent : batHzMouse.containsMouse ? Theme.componentHover : Theme.button
                    StyledText {
                        id: batHzText
                        anchors.centerIn: parent
                        text: batHzPill.modelData + " Hz"
                        font.pixelSize: Theme.fontSizeSmall
                        color: batHzPill.current ? Theme.fgOnAccent : Theme.text
                        font.features: { "tnum": 1 }
                    }
                    MouseArea {
                        id: batHzMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Brightness.setRefreshRate(batHzPill.modelData)
                    }
                }
            }
        }

        // Session-only blur toggle (resets on logout / reboot)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon {
                icon: "blur_on"
                color: Hypr.blurEnabled ? Theme.accent : Theme.textDim
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    text: "Window blur"
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                StyledText {
                    text: "Resets after logout"
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                }
            }
            Toggle {
                checked: Hypr.blurEnabled
                onToggled: Hypr.toggleBlur()
            }
        }
            }
        }
    }
}
