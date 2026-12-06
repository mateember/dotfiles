import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs
import qs.components
import qs.services

// Display: laptop + external brightness, connected monitors, screenshots.
BarButton {
    id: root

    active: pop.open
    tooltip: Brightness.available
        ? (`Display · ${Math.round(Brightness.value * 100)}%` + (Brightness.internalPanelAvailable ? ` · ${Brightness.refreshRate} Hz` : ""))
        : "Display & Capture"
    tooltipSubtext: Brightness.available ? "Scroll to adjust brightness" : "Monitors, screenshots & recording"
    onClicked: pop.toggle()
    onScrolled: delta => { if (Brightness.available) Brightness.set(Brightness.value + (delta > 0 ? 0.05 : -0.05)); }

    Icon { icon: "desktop_windows" }

    Popup {
        id: pop
        name: "display"
        anchorItem: root

        onOpenChanged: if (open) Brightness.refreshExternals()

        // Close first and wait, so the popup isn't in the screenshot.
        function shot(mode: string) {
            pop.close();
            Snip.start(mode || "region", "copy", 0, true);
        }

        contentComponent: Component {
            ColumnLayout {
                spacing: Theme.spaceXs

                PopupHeader {
                    title: "Display"
            IconButton {
                icon: "wallpaper"
                onClicked: {
                    const scr = pop.barWindow?.screen?.name ?? "";
                    WidgetHistory.push({ kind: "popup", id: pop.popupId, asWindow: Popups.asWindow, fromQuickSettings: Popups.fromQuickSettings });
                    Popups.restore("background@" + scr, Popups.asWindow, Popups.fromQuickSettings);
                }
            }
            IconButton {
                icon: "settings"
                onClicked: { Popups.close(); SettingsState.openPage("displays", ""); }
            }
        }

        RowLayout {
            visible: Brightness.available
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon { icon: "brightness_6" }
            StyledSlider {
                Layout.fillWidth: true
                value: Brightness.value
                onMoved: v => Brightness.set(v)
            }
            StyledText {
                text: Math.round(Brightness.value * 100) + "%"
                Layout.preferredWidth: 40
                horizontalAlignment: Text.AlignRight
                font.features: { "tnum": 1 }
            }
        }

        // Keyboard backlight: switch + level buttons (off / 1 / 2 ...).
        RowLayout {
            visible: Brightness.kbdAvailable
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon { icon: "keyboard"; filled: Brightness.kbdLevel > 0; color: Brightness.kbdLevel > 0 ? Theme.accent : Theme.text }
            StyledText { text: "Keyboard"; Layout.fillWidth: true; elide: Text.ElideRight }
            Repeater {
                model: Brightness.kbdMax > 1 ? Brightness.kbdMax : 0
                delegate: Rectangle {
                    id: lvl
                    required property int index
                    readonly property int level: index + 1
                    readonly property bool current: Brightness.kbdLevel === level
                    implicitWidth: lvlText.implicitWidth + 2 * Theme.spaceXs
                    implicitHeight: 26
                    radius: height / 2
                    color: current ? Theme.accent : lvlMouse.containsMouse ? Theme.componentHover : Theme.button
                    StyledText {
                        id: lvlText
                        anchors.centerIn: parent
                        text: Brightness.kbdMax === 2 ? (lvl.level === 1 ? "Low" : "High") : String(lvl.level)
                        font.pixelSize: Theme.fontSizeSmall
                        color: lvl.current ? Theme.fgOnAccent : Theme.text
                    }
                    MouseArea {
                        id: lvlMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Brightness.setKbd(lvl.level)
                    }
                }
            }
            Toggle {
                checked: Brightness.kbdLevel > 0
                onToggled: Brightness.toggleKbd()
            }
        }

        // Refresh rate toggle (60 Hz / 120 Hz for eDP-1)
        RowLayout {
            visible: Brightness.internalPanelAvailable
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            Icon {
                icon: "speed"
                color: Brightness.refreshRate >= 120 ? Theme.accent : Theme.text
            }
            StyledText {
                text: "Refresh rate"
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            Repeater {
                model: [60, 120]
                delegate: Rectangle {
                    id: hzPill
                    required property int modelData
                    readonly property bool current: Brightness.refreshRate === modelData
                    implicitWidth: hzText.implicitWidth + 2 * Theme.spaceXs
                    implicitHeight: 26
                    radius: height / 2
                    color: current ? Theme.accent : hzMouse.containsMouse ? Theme.componentHover : Theme.button
                    StyledText {
                        id: hzText
                        anchors.centerIn: parent
                        text: hzPill.modelData + " Hz"
                        font.pixelSize: Theme.fontSizeSmall
                        color: hzPill.current ? Theme.fgOnAccent : Theme.text
                        font.features: { "tnum": 1 }
                    }
                    MouseArea {
                        id: hzMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Brightness.setRefreshRate(hzPill.modelData)
                    }
                }
            }
        }

        Repeater {
            model: Brightness.externals
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                StyledText { text: modelData.name; font.pixelSize: Theme.fontSizeSmall; color: Theme.textDim }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceXs
                    Icon { icon: "monitor" }
                    StyledSlider {
                        Layout.fillWidth: true
                        value: modelData.value
                        onMoved: v => Brightness.setExternal(modelData.bus, v)
                    }
                    StyledText { text: Math.round(modelData.value * 100) + "%"; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
                }
            }
        }

        Separator { visible: Brightness.available || Brightness.kbdAvailable || Brightness.internalPanelAvailable || Brightness.externals.length > 0 }

        StyledText { text: "Monitors"; color: Theme.textDim; font.pixelSize: Theme.fontSizeSmall }
        Repeater {
            model: Hyprland.monitors
            delegate: ListItem {
                required property HyprlandMonitor modelData
                icon: modelData.name.startsWith("eDP") ? "laptop" : "monitor"
                text: modelData.description || modelData.name
                subtext: `${modelData.name} · ${modelData.width}×${modelData.height} · ${Hypr.fpsFor(modelData.name)} Hz · scale ${modelData.scale}`
                highlighted: modelData.focused
            }
        }

        Separator {}

        StyledText { text: "Capture & Screen Recording"; color: Theme.textDim; font.pixelSize: Theme.fontSizeSmall }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXxs
            Repeater {
                model: [
                    { mode: "region", icon: "screenshot_region", label: "Region" },
                    { mode: "window", icon: "select_window", label: "Window" },
                    { mode: "output", icon: "fullscreen", label: "Screen" },
                    { mode: "record", icon: Recorder.recording ? "stop_circle" : "videocam", label: Recorder.recording ? "Stop Rec" : "Record" },
                    { mode: "color", icon: "colorize", label: "Color" }
                ]
                delegate: Rectangle {
                    id: tile
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 64
                    radius: Theme.radiusS
                    color: tileMouse.containsMouse ? Theme.componentHover : Theme.component
                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.spaceXxxs
                        Icon {
                            icon: tile.modelData.icon
                            color: tile.modelData.mode === "record" && Recorder.recording ? Theme.danger : Theme.text
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                        StyledText { text: tile.modelData.label; font.pixelSize: Theme.fontSizeSmall; anchors.horizontalCenter: parent.horizontalCenter }
                    }
                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (tile.modelData.mode === "color") {
                                pop.close();
                                ColorPicker.pick();
                            } else if (tile.modelData.mode === "record") {
                                if (Recorder.recording) {
                                    pop.close();
                                    Recorder.stopRecording();
                                } else {
                                    Recorder.openOverlayFromPopup("record", {
                                        kind: "popup",
                                        id: pop.popupId,
                                        asWindow: Popups.asWindow,
                                        fromQuickSettings: Popups.fromQuickSettings
                                    });
                                }
                            } else {
                                pop.shot(tile.modelData.mode);
                            }
                        }
                    }
                }
            }
        }
            }
        }
    }
}
