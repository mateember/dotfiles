import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Quick settings panel (SUPER comma, or the tune icon in the bar), top right of the focused monitor.
// Tiles toggle things directly; the chevron on a tile opens that item's full bar menu.
Scope {
    id: root

    // Open state is shared with the bar button (services/QuickSettingsState.qml).
    readonly property bool open: QuickSettingsState.open
    function dismiss() { QuickSettingsState.close(); }
    function toggle() { QuickSettingsState.toggle(); }

    property real cardOpacity: open ? 1 : 0
    Behavior on cardOpacity { NumberAnimation { duration: Theme.animFast } }

    // Opening Quick Settings hides any open bar popup, and vice versa.
    Connections {
        target: QuickSettingsState
        function onOpenChanged() { if (QuickSettingsState.open && Popups.current !== "") Popups.hide(); }
    }

    // Drill down into a bar popup (e.g. "network"), pushing Quick Settings onto WidgetHistory.
    function openPopup(name: string, screenName: string) {
        Popups.openChildFromQuickSettings(name + "@" + screenName, screenName, QuickSettingsState.asWindow);
    }

    IpcHandler {
        target: "quicksettings"
        function toggle(): void { root.toggle(); }
        function open(): void { QuickSettingsState.openFresh(); }
        function close(): void { root.dismiss(); }
    }

    // A bar popup opening hides the panel (only one dropdown at a time).
    Connections {
        target: Popups
        function onCurrentChanged() { if (Popups.current !== "") QuickSettingsState.hide(); }
    }

    LazyLoader {
        active: root.open || root.cardOpacity > 0

        PanelWindow {
            id: win

            readonly property string preferredScreen: QuickSettingsState.targetScreen
            screen: Quickshell.screens.find(s => s.name === preferredScreen) ?? Quickshell.screens[0] ?? null
            visible: !QuickSettingsState.asWindow && (root.open || root.cardOpacity > 0)
            color: "transparent"
            anchors.top: true
            anchors.right: true
            margins.top: Theme.panelMargin + Theme.barHeight + Theme.popupGap
            margins.right: Theme.panelMargin
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            readonly property int maxPanelHeight: Math.max(200, (screen?.height ?? 900) - margins.top - Theme.spaceL)
            property bool allowHeightAnim: false
            implicitWidth: 392
            implicitHeight: maxPanelHeight

            WlrLayershell.namespace: "hcs-quicksettings"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: (root.open && !QuickSettingsState.asWindow) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            mask: !QuickSettingsState.asWindow && (root.open || root.cardOpacity > 0) ? cardMask : emptyMask
            Region { id: emptyMask }
            Region { id: cardMask; item: card }

            readonly property string screenName: screen?.name ?? ""

            Connections {
                target: QuickSettingsState
                function onOpenChanged() {
                    if (QuickSettingsState.open) {
                        Qt.callLater(() => {
                            card.forceActiveFocus();
                            if (root.open && !QuickSettingsState.asWindow) win.allowHeightAnim = true;
                        });
                    } else {
                        win.allowHeightAnim = false;
                    }
                }
            }
            Component.onCompleted: if (root.open) Qt.callLater(() => {
                card.forceActiveFocus();
                if (root.open && !QuickSettingsState.asWindow) win.allowHeightAnim = true;
            })

            HyprlandFocusGrab {
                active: root.open && !QuickSettingsState.asWindow
                windows: [win]
                onCleared: if (!QuickSettingsState.asWindow) root.dismiss()
            }

            FloatingWindow {
                id: floatWin
                title: "HCS — Quick Settings"
                visible: root.open && QuickSettingsState.asWindow
                readonly property int targetH: Math.max(200, Math.min(Math.ceil(card.implicitHeight), 740))
                implicitWidth: 392
                implicitHeight: targetH
                minimumSize: Qt.size(392, targetH)
                maximumSize: Qt.size(392, targetH)
                color: "transparent"
                onVisibleChanged: if (visible) Qt.callLater(() => card.forceActiveFocus())
                onClosed: if (root.open) root.dismiss()
            }

            Rectangle {
                id: card
                parent: QuickSettingsState.asWindow ? floatWin.contentItem : win.contentItem
                x: 0
                y: 0
                width: parent ? parent.width : 392
                height: QuickSettingsState.asWindow
                    ? (parent ? parent.height : floatWin.targetH)
                    : Math.min(Math.ceil(implicitHeight), win.maxPanelHeight)
                Behavior on height {
                    enabled: !QuickSettingsState.asWindow && win.allowHeightAnim
                    NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
                }
                implicitHeight: col.implicitHeight + 28
                radius: QuickSettingsState.asWindow ? 0 : Theme.radiusL
                color: Theme.popupBg
                border.color: Theme.popupBorder
                border.width: QuickSettingsState.asWindow ? 0 : Theme.popupBorderWidth
                clip: true
                focus: true
                Keys.onEscapePressed: root.dismiss()
                Keys.onLeftPressed: pager.step(-1)
                Keys.onRightPressed: pager.step(1)

                opacity: QuickSettingsState.asWindow ? 1 : root.cardOpacity
                scale: (QuickSettingsState.asWindow || root.open) ? 1.0 : 0.97
                transformOrigin: Item.TopRight
                transform: Translate {
                    y: (QuickSettingsState.asWindow || root.open) ? 0 : -8
                    Behavior on y { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }
                }
                Behavior on scale { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: col
                    x: 14
                    y: 14
                    width: parent.width - 28
                    spacing: 12

                    // ---- header: battery, capture, settings, power ----
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        spacing: Theme.spaceXxs

                        Icon {
                            visible: Battery.available
                            icon: Battery.icon
                            filled: true
                            size: 20
                            color: Battery.charging ? Theme.accent : Theme.text
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceXxs
                            StyledText {
                                visible: Battery.available
                                text: Math.round(Battery.percent * 100) + "%"
                                font.pixelSize: 15
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                            }
                            StyledText {
                                visible: Battery.available
                                Layout.fillWidth: true
                                text: Battery.status
                                font.pixelSize: 12
                                color: Theme.textFaint
                                elide: Text.ElideRight
                            }
                            Item { visible: !Battery.available; Layout.fillWidth: true }
                        }

                        IconButton {
                            visible: Recorder.recording
                            implicitWidth: 36; implicitHeight: 36; iconSize: 19
                            icon: "stop_circle"
                            filled: true
                            highlighted: true
                            tooltip: "Stop Recording"
                            onClicked: { root.dismiss(); Recorder.stopRecording(); }
                        }
                        IconButton {
                            implicitWidth: 36; implicitHeight: 36; iconSize: 19
                            tonal: true
                            icon: "screenshot_region"
                            tooltip: "Screenshot & Recording"
                            onClicked: Recorder.openOverlayFromQuickSettings("shot", win.screenName, QuickSettingsState.asWindow)
                        }
                        IconButton {
                            implicitWidth: 36; implicitHeight: 36; iconSize: 19
                            tonal: true
                            icon: "settings"
                            tooltip: "HCS Settings"
                            onClicked: { root.dismiss(); SettingsState.open = true; }
                        }
                        IconButton {
                            implicitWidth: 36; implicitHeight: 36; iconSize: 19
                            tonal: true
                            icon: "power_settings_new"
                            tooltip: "Power Menu"
                            onClicked: PowerMenu.show()
                        }
                    }

                    // ---- toggles: two pages, swipe horizontally or click the dots ----
                    Item {
                        id: pager
                        Layout.fillWidth: true
                        property int page: 0
                        readonly property int pageCount: page2.visibleTiles > 0 ? 2 : 1
                        onPageCountChanged: if (page >= pageCount) page = 0
                        implicitHeight: page === 0 ? page1.implicitHeight : page2.implicitHeight
                        Behavior on implicitHeight {
                            enabled: win.allowHeightAnim
                            NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
                        }
                        clip: true

                        property real offset: -page * (width + 12)
                        Behavior on offset { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                        function step(dir: int) { page = Math.max(0, Math.min(pageCount - 1, page + dir)); }

                        property real _acc: 0
                        property double _last: 0
                        WheelHandler {
                            orientation: Qt.Horizontal
                            onWheel: e => {
                                const d = e.angleDelta.x !== 0 ? e.angleDelta.x : e.pixelDelta.x * 2;
                                if (d === 0) return;
                                if (pager._acc !== 0 && (d > 0) !== (pager._acc > 0)) pager._acc = 0;
                                pager._acc += d;
                                if (Math.abs(pager._acc) < 120) return;
                                const now = Date.now();
                                const dir = pager._acc < 0 ? 1 : -1;
                                pager._acc = 0;
                                if (now - pager._last < 350) return;
                                pager._last = now;
                                pager.step(dir);
                            }
                        }

                        GridLayout {
                            id: page1
                            x: pager.offset
                            width: pager.width
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            QuickTile {
                                icon: Net.wiredConnected ? "lan" : (!Net.wifiAvailable ? "lan" : (Net.wifiEnabled ? "wifi" : "wifi_off"))
                                title: (Net.wiredConnected || !Net.wifiAvailable) ? "Ethernet" : "Wi-Fi"
                                subtitle: (Net.wiredConnected ? "Connected"
                                        : !Net.wifiAvailable ? "Disconnected"
                                        : !Net.wifiEnabled ? "Off"
                                        : Net.activeWifi ? Net.activeWifi.name : "Not connected")
                                        + (Net.vpnConnected ? " · VPN" : "")
                                checked: Net.wiredConnected || (Net.wifiAvailable && Net.wifiEnabled)
                                detail: true
                                onClicked: (Net.wiredConnected || !Net.wifiAvailable) ? root.openPopup("network", win.screenName) : Net.setWifiEnabled(!Net.wifiEnabled)
                                onDetailClicked: root.openPopup("network", win.screenName)
                            }
                            QuickTile {
                                visible: Bt.available
                                icon: Bt.icon
                                title: "Bluetooth"
                                subtitle: !Bt.enabled ? "Off"
                                        : Bt.connected.length === 1 ? (Bt.connected[0].name + (Bt.primaryBattery >= 0 ? ` · ${Bt.primaryBattery}%` : ""))
                                        : Bt.connected.length > 1 ? Bt.connected.length + " devices"
                                        : "On"
                                checked: Bt.enabled
                                enabled: Bt.available
                                detail: true
                                onClicked: Bt.toggle()
                                onDetailClicked: root.openPopup("bluetooth", win.screenName)
                            }
                            QuickTile {
                                visible: Bt.available && Pods.daemonReachable
                                icon: Pods.barIcon
                                title: Pods.connected ? Pods.displayName : "AirPods"
                                subtitle: Pods.connecting ? "Connecting…"
                                        : Pods.connected ? (
                                            (Pods.lowestLevel >= 0 ? `${Pods.lowestLevel}%` : "Connected")
                                            + (Pods.supportsNoiseControl && Pods.noiseMode !== Pods.noiseUnknown ? ` · ${Pods.noiseModeText}` : "")
                                        )
                                        : Pods.lowestLevel >= 0 ? `${Pods.lowestLevel}% · Take over`
                                        : "Take over"
                                checked: Pods.connected
                                enabled: !Pods.connecting
                                detail: true
                                onClicked: Pods.connected ? Pods.disconnect() : Pods.takeOver()
                                onDetailClicked: root.openPopup("pods", win.screenName)
                            }
                            QuickTile {
                                icon: "bedtime"
                                title: "Night light"
                                subtitle: NightLight.mode === "auto"
                                          ? (NightLight.active ? "On (schedule)" : (NightLight.scheduleText ? "Auto " + NightLight.scheduleText : "Auto"))
                                          : NightLight.active ? NightLight.temperature + " K" : "Off"
                                checked: NightLight.active
                                enabled: NightLight.available
                                detail: true
                                onClicked: NightLight.toggle()
                                onDetailClicked: root.openPopup("nightlight", win.screenName)
                            }
                            QuickTile {
                                icon: "do_not_disturb_on"
                                title: "Do not disturb"
                                subtitle: Notifs.dnd ? "On" : (Notifs.history.length > 0 ? Notifs.history.length + " notifications" : "Off")
                                checked: Notifs.dnd
                                detail: true
                                onClicked: Notifs.toggleDnd()
                                onDetailClicked: root.openPopup("notifications", win.screenName)
                            }
                            QuickTile {
                                icon: "coffee"
                                title: "Caffeine"
                                subtitle: Idle.caffeine ? Idle.statusText : "Off"
                                checked: Idle.caffeine
                                detail: true
                                onClicked: Idle.toggle()
                                onDetailClicked: root.openPopup("caffeine", win.screenName)
                            }
                            QuickTile {
                                visible: PowerProfile.available
                                icon: PowerProfile.icon
                                title: "Power mode"
                                readonly property string modeName: PowerProfile.mode === "low-power" ? "Saver"
                                                                 : PowerProfile.mode === "performance" ? "Performance"
                                                                 : "Balanced"
                                subtitle: modeName + (PowerProfile.manual ? "" : " · Auto")
                                checked: PowerProfile.mode === "performance"
                                detail: true
                                onClicked: PowerProfile.cycle()
                                onDetailClicked: root.openPopup("battery", win.screenName)
                            }
                        }

                        GridLayout {
                            id: page2
                            x: pager.offset + pager.width + 12
                            width: pager.width
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8
                            readonly property int visibleTiles: (kbdTile.visible ? 1 : 0) + 1

                            QuickTile {
                                id: kbdTile
                                visible: Brightness.kbdAvailable
                                icon: "keyboard"
                                title: "Keyboard light"
                                subtitle: Brightness.kbdLevel === 0 ? "Off"
                                        : Brightness.kbdMax === 2 ? (Brightness.kbdLevel === 1 ? "Low" : "High")
                                        : "Level " + Brightness.kbdLevel
                                checked: Brightness.kbdLevel > 0
                                enabled: Brightness.kbdAvailable
                                onClicked: Brightness.cycleKbd()
                            }
                            QuickTile {
                                icon: Hypr.layout === "scrolling" ? "view_column" : "view_quilt"
                                title: "Layout"
                                subtitle: Hypr.layout.charAt(0).toUpperCase() + Hypr.layout.slice(1)
                                checked: Hypr.layout === "scrolling"
                                detail: true
                                onClicked: Hypr.toggleLayout()
                                onDetailClicked: root.openPopup("layout", win.screenName)
                            }
                        }
                    }

                    // Page dots
                    Row {
                        visible: pager.pageCount > 1
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: -4
                        Layout.bottomMargin: -4
                        spacing: 0
                        Repeater {
                            model: pager.pageCount
                            delegate: Item {
                                required property int index
                                width: dot.width + 6
                                height: 14
                                Rectangle {
                                    id: dot
                                    anchors.centerIn: parent
                                    width: pager.page === parent.index ? 14 : 5
                                    height: 5
                                    radius: 2.5
                                    color: pager.page === parent.index ? Theme.textDim : Theme.alpha(Theme.text, 0.25)
                                    Behavior on width { NumberAnimation { duration: Theme.animFast } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: pager.page = parent.index
                                }
                            }
                        }
                    }

                    // ---- level sliders (white fill, icon inside; chevron opens the device menu) ----
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            StyledSlider {
                                Layout.fillWidth: true
                                level: true
                                icon: Audio.icon
                                iconClickable: true
                                dimmed: Audio.muted
                                to: Audio.maxVolume
                                value: Audio.volume
                                onMoved: v => Audio.setVolume(v)
                                onIconClicked: Audio.toggleMute()
                            }
                            IconButton {
                                implicitWidth: 28; implicitHeight: 28; iconSize: 18
                                icon: "chevron_right"
                                tooltip: "Sound"
                                onClicked: root.openPopup("volume", win.screenName)
                            }
                        }
                        RowLayout {
                            visible: !!Audio.source
                            Layout.fillWidth: true
                            spacing: 8
                            StyledSlider {
                                Layout.fillWidth: true
                                level: true
                                icon: Audio.micMuted ? "mic_off" : "mic"
                                iconClickable: true
                                dimmed: Audio.micMuted
                                to: 1
                                value: Audio.micVolume
                                onMoved: v => Audio.setNodeVolume(Audio.source, v)
                                onIconClicked: Audio.toggleMicMute()
                            }
                            Item { implicitWidth: 28 }
                        }
                        RowLayout {
                            visible: Brightness.available
                            Layout.fillWidth: true
                            spacing: 8
                            StyledSlider {
                                Layout.fillWidth: true
                                level: true
                                icon: "light_mode"
                                value: Brightness.value
                                onMoved: v => Brightness.set(v)
                            }
                            IconButton {
                                implicitWidth: 28; implicitHeight: 28; iconSize: 18
                                icon: "chevron_right"
                                tooltip: "Display"
                                onClicked: root.openPopup("display", win.screenName)
                            }
                        }
                    }

                    // ---- removable drives (when plugged in) ----
                    Rectangle {
                        visible: Storage.count > 0
                        Layout.fillWidth: true
                        implicitHeight: qsDrivesCol.implicitHeight + 2 * Theme.spaceXs
                        radius: Theme.radiusM
                        color: Theme.component

                        ColumnLayout {
                            id: qsDrivesCol
                            anchors.fill: parent
                            anchors.margins: Theme.spaceXs
                            spacing: 4

                            Repeater {
                                model: Storage.drives
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: Theme.spaceXs

                                    Icon {
                                        icon: modelData.tran === "mmc" ? "sd_card" : "usb"
                                        color: modelData.mounted ? Theme.accent : Theme.textDim
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.size + (modelData.mounted ? " · Mounted" : " · Unmounted")
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.textDim
                                            elide: Text.ElideRight
                                        }
                                    }
                                    IconButton {
                                        visible: modelData.mounted
                                        icon: "folder_open"
                                        onClicked: {
                                            root.dismiss();
                                            Storage.openInFiles(modelData.mountpoint);
                                        }
                                    }
                                    IconButton {
                                        icon: "eject"
                                        onClicked: Storage.eject(modelData.path, modelData.diskPath)
                                    }
                                }
                            }
                        }
                    }

                    // ---- media ----
                    MediaCard {}
                }
            }
        }
    }
}
