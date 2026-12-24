import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.services

// AirPods bar widget & control popup backed by Superwhisper Pods (`podsd`).
// Shown on the bar only while AirPods are connected and enabled in Top Bar settings.
// Left/right click: popup. Middle click: cycle listening mode. Scroll: Adaptive noise level.
BarButton {
    id: root

    visible: Pods.connected || pop.open
    active: pop.open
    tooltip: Pods.tooltipText
    tooltipSubtext: Pods.supportsNoiseControl
        ? (Pods.noiseMode === Pods.noiseAdaptive
            ? "Middle-click: cycle mode · Scroll: adaptive level"
            : "Middle-click: cycle listening mode")
        : "Click for AirPods details"

    onClicked: button => {
        if (button === Qt.MiddleButton) Pods.cycleNoiseMode();
        else pop.toggle();
    }
    onScrolled: deltaY => {
        if (Pods.noiseMode === Pods.noiseAdaptive)
            Pods.stepAdaptiveNoiseLevel(deltaY > 0 ? 5 : -5);
    }

    Connections {
        target: Pods
        function onConnectedChanged() {
            if (!Pods.connected && pop.open && !Popups.asWindow && !Popups.fromQuickSettings) pop.close();
        }
    }

    RowLayout {
        spacing: 4

        Icon {
            icon: Pods.barIcon
            filled: Pods.micActive
            color: Pods.anyLow ? Theme.destructive
                 : Pods.micActive ? Theme.accent
                 : Theme.text
        }

        StyledText {
            visible: Pods.lowestLevel >= 0
            text: Pods.lowestLevel + "%"
            font.pixelSize: Theme.fontSizeSmall
            font.features: { "tnum": 1 }
            color: Pods.anyLow ? Theme.destructive : Theme.text
        }
    }

    component BatteryCard: Rectangle {
        id: card
        property string label: ""
        property int level: -1
        property bool charging: false
        property bool inEar: false
        property bool alertWhenLow: true
        property string metaOverride: ""

        readonly property bool available: level >= 0
        readonly property bool low: alertWhenLow && available && level <= Pods.lowBatteryPercent && !charging
        readonly property color meterColor: low ? Theme.destructive
                                          : charging ? Theme.success
                                          : Theme.accent
        readonly property string metaText: {
            if (metaOverride !== "") return metaOverride;
            if (!available) return "—";
            if (charging) return "Charging";
            if (inEar) return "In ear";
            return "Ready";
        }

        Layout.fillWidth: true
        implicitHeight: 74
        radius: Theme.radiusS
        color: Theme.component
        opacity: available ? 1 : 0.55

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.spaceXxs
            spacing: 3

            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    text: card.label
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }

                Icon {
                    visible: card.charging
                    icon: "bolt"
                    size: 14
                    color: Theme.success
                }
            }

            StyledText {
                text: card.available ? (card.level + "%") : "--"
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Bold
                font.features: { "tnum": 1 }
                color: card.low ? Theme.destructive : Theme.text
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 4
                radius: 2
                color: Theme.componentHover

                Rectangle {
                    width: card.available ? (Math.max(0, Math.min(100, card.level)) / 100) * parent.width : 0
                    height: parent.height
                    radius: parent.radius
                    color: card.meterColor
                    Behavior on width { NumberAnimation { duration: Theme.animFast } }
                }
            }

            StyledText {
                text: card.metaText
                font.pixelSize: Math.max(9, Theme.fontSizeSmall - 1)
                color: card.charging ? Theme.success
                     : card.low ? Theme.destructive
                     : Theme.textDim
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
        }
    }

    Popup {
        id: pop
        name: "pods"
        anchorItem: root
        contentWidth: 310

        onOpenChanged: if (open) Pods.refresh()

        contentComponent: Component {
            ColumnLayout {
                spacing: Theme.spaceXs

                PopupHeader {
                    title: Pods.displayName

                    Rectangle {
                        visible: Pods.micActive
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: micPillRow.implicitWidth + 2 * Theme.spaceXxs
                        implicitHeight: 24
                        radius: height / 2
                        color: Theme.alpha(Theme.accent, 0.18)

                        RowLayout {
                            id: micPillRow
                            anchors.centerIn: parent
                            spacing: 4
                            Icon { icon: "mic"; filled: true; size: 14; color: Theme.accent }
                            StyledText {
                                text: Pods.micCue
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.accent
                            }
                        }
                    }

                    IconButton {
                        icon: "settings"
                        onClicked: {
                            Popups.close();
                            SettingsState.openPage("bluetooth", "");
                        }
                    }
                }

                // Model name & connection / case lid subtitle
                StyledText {
                    visible: text !== ""
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                    elide: Text.ElideRight
                    text: {
                        const parts = [];
                        if (Pods.modelName !== "" && Pods.modelName !== Pods.displayName)
                            parts.push(Pods.modelName);
                        if (!Pods.daemonReachable)
                            parts.push("Daemon not running");
                        else if (!Pods.connected)
                            parts.push("Not connected");
                        if (Pods.lidText !== "")
                            parts.push(Pods.lidText);
                        return parts.join(" · ");
                    }
                }

                StyledText {
                    visible: Pods.actionError !== ""
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.destructive
                    wrapMode: Text.WordWrap
                    text: Pods.actionError
                }

                // Empty state when daemon is down or no AirPods are connected / nearby
                StyledText {
                    visible: !Pods.connected && !Pods.hasAnyBattery
                    Layout.fillWidth: true
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                    wrapMode: Text.WordWrap
                    text: !Pods.daemonReachable
                        ? "Start podsd.service (after switching NixOS) to manage AirPods."
                        : "Connect your AirPods via Bluetooth or put a bud in your ear."
                }

                // Battery meters: single headset card for AirPods Max, or Left / Right / Case cards for buds.
                BatteryCard {
                    visible: (Pods.connected || Pods.hasAnyBattery) && Pods.isHeadset
                    label: "Headphones"
                    level: Pods.headsetBattery.level
                    charging: Pods.headsetBattery.charging
                }

                RowLayout {
                    visible: (Pods.connected || Pods.hasAnyBattery) && !Pods.isHeadset
                    Layout.fillWidth: true
                    spacing: Theme.spaceXxs

                    BatteryCard {
                        label: "Left"
                        level: Pods.leftPod.level
                        charging: Pods.leftPod.charging
                        inEar: Pods.leftPod.inEar
                    }

                    BatteryCard {
                        label: "Right"
                        level: Pods.rightPod.level
                        charging: Pods.rightPod.charging
                        inEar: Pods.rightPod.inEar
                    }

                    BatteryCard {
                        label: "Case"
                        level: Pods.caseBattery.level
                        charging: Pods.caseBattery.charging
                        alertWhenLow: false
                        metaOverride: Pods.caseBattery.charging ? "Charging"
                                    : (Pods.lidText !== "" ? Pods.lidText
                                    : (Pods.caseBattery.level >= 0 ? "Case" : "—"))
                    }
                }

                // Listening modes (only while connected on models with noise control)
                Separator { visible: Pods.connected && Pods.supportsNoiseControl && Pods.availableModes.length > 0 }

                StyledText {
                    visible: Pods.connected && Pods.supportsNoiseControl && Pods.availableModes.length > 0
                    text: "Listening mode"
                    font.weight: Font.DemiBold
                }

                ColumnLayout {
                    visible: Pods.connected && Pods.supportsNoiseControl && Pods.availableModes.length > 0
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: Pods.availableModes
                        delegate: ListItem {
                            id: modeRow
                            required property int modelData
                            readonly property bool current: Pods.noiseMode === modelData
                            icon: Pods.noiseModeIcon(modelData)
                            iconFilled: current
                            text: Pods.noiseModeLabel(modelData)
                            highlighted: current
                            onClicked: Pods.setNoiseMode(modelData)

                            Icon {
                                visible: modeRow.current
                                icon: "check"
                                size: 16
                                color: Theme.accent
                            }
                        }
                    }
                }

                // Adaptive noise level slider (only while Adaptive mode is active)
                ColumnLayout {
                    visible: Pods.connected && Pods.supportsAdaptive && Pods.noiseMode === Pods.noiseAdaptive
                    Layout.fillWidth: true
                    spacing: Theme.spaceXxxs

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: "Adaptive noise"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                            Layout.fillWidth: true
                        }
                        StyledText {
                            text: Pods.adaptiveNoiseLevel + "%"
                            font.pixelSize: Theme.fontSizeSmall
                            font.features: { "tnum": 1 }
                            color: Theme.textDim
                        }
                    }

                    StyledSlider {
                        Layout.fillWidth: true
                        from: 0
                        to: 100
                        wheelStep: 5
                        value: Pods.adaptiveNoiseLevel
                        onMoved: v => Pods.setAdaptiveNoiseLevel(v)
                    }
                }

                // Conversation Awareness & One-Bud ANC switches
                Separator { visible: Pods.connected && (Pods.supportsConversationalAwareness || Pods.supportsOneBudANC) }

                RowLayout {
                    visible: Pods.connected && Pods.supportsConversationalAwareness
                    Layout.fillWidth: true
                    spacing: Theme.spaceXs

                    Icon {
                        icon: "record_voice_over"
                        color: Pods.conversationalAwareness ? Theme.accent : Theme.textDim
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            text: "Conversation Awareness"
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: "Lower volume when you start talking"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }

                    Toggle {
                        checked: Pods.conversationalAwareness
                        onToggled: Pods.setConversationalAwareness(!Pods.conversationalAwareness)
                    }
                }

                RowLayout {
                    visible: Pods.connected && Pods.supportsOneBudANC
                    Layout.fillWidth: true
                    spacing: Theme.spaceXs

                    Icon {
                        icon: "earbuds"
                        color: Pods.oneBudANC ? Theme.accent : Theme.textDim
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            text: "One-Bud ANC"
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: "Keep noise cancellation with one bud in"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }

                    Toggle {
                        checked: Pods.oneBudANC
                        onToggled: Pods.setOneBudANC(!Pods.oneBudANC)
                    }
                }

                // Ear detection behavior
                Separator { visible: Pods.showsEarDetection }

                ColumnLayout {
                    visible: Pods.showsEarDetection
                    Layout.fillWidth: true
                    spacing: Theme.spaceXxs

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: "Ear detection"
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }
                        StyledText {
                            text: Pods.earDescription()
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceXxxs

                        Repeater {
                            model: Pods.earChoices()
                            delegate: Rectangle {
                                id: earPill
                                required property var modelData
                                readonly property bool current: modelData.covers.indexOf(Pods.earDetectionBehavior) >= 0

                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: height / 2
                                color: current ? Theme.accent
                                     : earMouse.containsMouse ? Theme.componentHover
                                     : Theme.button
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                StyledText {
                                    anchors.centerIn: parent
                                    text: earPill.modelData.shortLabel
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: earPill.current ? Font.Medium : Font.Normal
                                    color: earPill.current ? Theme.fgOnAccent : Theme.text
                                }

                                MouseArea {
                                    id: earMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Pods.setEarDetectionBehavior(earPill.modelData.sets)
                                }
                            }
                        }
                    }
                }

                Separator {}

                ListItem {
                    visible: Pods.connected
                    icon: "link_off"
                    text: "Disconnect"
                    onClicked: {
                        Pods.disconnect();
                        pop.close();
                    }
                }

                ListItem {
                    visible: !Pods.connected && Pods.daemonReachable
                    icon: "bluetooth_connected"
                    text: Pods.connecting ? "Connecting…" : "Take over AirPods"
                    enabled: !Pods.connecting
                    onClicked: Pods.takeOver()
                }

                ListItem {
                    visible: !Pods.connected && !Pods.daemonReachable
                    icon: "bluetooth"
                    text: "Open Bluetooth settings"
                    onClicked: {
                        Popups.close();
                        SettingsState.openPage("bluetooth", "");
                    }
                }
            }
        }
    }
}
