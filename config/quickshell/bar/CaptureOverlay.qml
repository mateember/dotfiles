import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Screenshot & screen recording launcher: one 48px toolbar over the dimmed desktop.
// Pick Region / Window / Screen, then the camera (screenshot) or the red dot (record).
// The action (copy / save / annotate), delay and recording audio cycle on click.
// Triggered via `qs ipc call capture toggle` (SUPER + Print), Quick Settings, Display menu, or `!capture`.
Scope {
    id: root

    // Toolbar selection: "region" | "window" | "screen".
    property string mode: "region"

    readonly property var actions: [
        { id: "copy", icon: "content_copy", label: "Copy" },
        { id: "save", icon: "save", label: "Save" },
        { id: "annotate", icon: "edit", label: "Annotate" }
    ]
    readonly property var audios: [
        { id: "none", icon: "mic_off", tip: "Record without audio" },
        { id: "system", icon: "volume_up", tip: "Record system audio" },
        { id: "mic", icon: "mic", tip: "Record the microphone" }
    ]
    readonly property var delays: [0, 3, 5]

    function cycle(list: var, cur: var, key: string): var {
        const i = list.findIndex(x => (key ? x[key] : x) === cur);
        const next = list[(i + 1) % list.length];
        return key ? next[key] : next;
    }

    function shoot() { Recorder.takeScreenshot(root.mode === "screen" ? "output" : root.mode); }
    function record() {
        if (Recorder.recording || Recorder.starting) {
            Recorder.stopRecording();
            Recorder.closeOverlay();
        } else {
            Recorder.startRecording(root.mode, Recorder.recordAudio);
        }
    }

    Connections {
        target: Recorder
        function onOverlayOpenChanged() {
            if (!Recorder.overlayOpen) return;
            if (Recorder.tab === "record" && Recorder.recordMode) root.mode = Recorder.recordMode;
        }
    }

    LazyLoader {
        active: Recorder.overlayOpen

        PanelWindow {
            id: win

            screen: Quickshell.screens.find(s => s.name === Recorder.targetScreen) ?? Quickshell.screens[0] ?? null
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"

            WlrLayershell.namespace: "hcs-launcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.35)
                focus: true
                Component.onCompleted: forceActiveFocus()
                MouseArea {
                    anchors.fill: parent
                    onClicked: Recorder.closeOverlay()
                }

                Keys.onPressed: e => {
                    switch (e.key) {
                    case Qt.Key_Escape: Recorder.backOverlay(); break;
                    case Qt.Key_1: case Qt.Key_R: root.mode = "region"; break;
                    case Qt.Key_2: case Qt.Key_W: root.mode = "window"; break;
                    case Qt.Key_3: case Qt.Key_S: root.mode = "screen"; break;
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.shoot(); break;
                    case Qt.Key_V: root.record(); break;
                    default: return;
                    }
                    e.accepted = true;
                }
            }

            Rectangle {
                id: bar
                width: row.implicitWidth + 10
                height: 48
                radius: 24
                x: Math.round((win.width - width) / 2)
                y: Recorder.fromQuickSettings
                    ? Theme.panelMargin + Theme.barHeight + Theme.popupGap
                    : win.height - height - 32
                color: Theme.popupBg
                border.color: Theme.popupBorder
                border.width: Theme.popupBorderWidth

                MouseArea { anchors.fill: parent }

                RowLayout {
                    id: row
                    anchors.centerIn: parent
                    spacing: 2

                    ToolbarButton {
                        visible: WidgetHistory.canGoBack
                        icon: "arrow_back"
                        tooltip: "Back"
                        onClicked: Recorder.backOverlay()
                    }

                    Repeater {
                        model: [
                            { id: "region", icon: "screenshot_region", label: "Region" },
                            { id: "window", icon: "select_window", label: "Window" },
                            { id: "screen", icon: "fullscreen", label: "Screen" }
                        ]
                        delegate: ToolbarButton {
                            required property var modelData
                            icon: modelData.icon
                            label: modelData.label
                            selected: root.mode === modelData.id
                            enabled: !Recorder.recording
                            onClicked: root.mode = modelData.id
                        }
                    }
                    ToolbarButton {
                        icon: "colorize"
                        tooltip: "Pick a color (copies #HEX)"
                        onClicked: { Recorder.closeOverlay(); ColorPicker.pick(); }
                    }

                    Rectangle { implicitWidth: 1; implicitHeight: 22; Layout.leftMargin: 5; Layout.rightMargin: 5; color: Theme.popupBorder }

                    ToolbarButton {
                        readonly property var act: root.actions.find(a => a.id === Recorder.shotAction) ?? root.actions[0]
                        icon: act.icon
                        label: act.label
                        trailingIcon: "expand_more"
                        tooltip: "After the screenshot: click to change"
                        onClicked: Recorder.shotAction = root.cycle(root.actions, Recorder.shotAction, "id")
                    }
                    ToolbarButton {
                        icon: Recorder.shotDelay > 0 ? "timer" : "timer_off"
                        badge: Recorder.shotDelay > 0 ? Recorder.shotDelay + "s" : ""
                        selected: Recorder.shotDelay > 0
                        tooltip: "Screenshot delay"
                        onClicked: Recorder.shotDelay = root.cycle(root.delays, Recorder.shotDelay, "")
                    }
                    ToolbarButton {
                        readonly property var aud: root.audios.find(a => a.id === Recorder.recordAudio) ?? root.audios[0]
                        icon: aud.icon
                        selected: Recorder.recordAudio !== "none"
                        enabled: !Recorder.recording
                        tooltip: aud.tip
                        onClicked: Recorder.recordAudio = root.cycle(root.audios, Recorder.recordAudio, "id")
                    }

                    Rectangle { implicitWidth: 1; implicitHeight: 22; Layout.leftMargin: 5; Layout.rightMargin: 5; color: Theme.popupBorder }

                    ToolbarButton {
                        primary: true
                        icon: "photo_camera"
                        enabled: !Recorder.recording
                        tooltip: "Take screenshot (Enter)"
                        onClicked: root.shoot()
                    }

                    // Record / stop. While recording it shows the elapsed time.
                    Rectangle {
                        Layout.leftMargin: 4
                        implicitHeight: 38
                        implicitWidth: Recorder.recording ? recRow.implicitWidth + 24 : 38
                        radius: 19
                        color: recMouse.containsMouse ? Theme.alpha(Theme.text, 0.14) : Theme.alpha(Theme.text, 0.09)
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        RowLayout {
                            id: recRow
                            anchors.centerIn: parent
                            spacing: 8
                            Rectangle {
                                implicitWidth: 14
                                implicitHeight: 14
                                radius: Recorder.recording ? 3 : 7
                                color: Theme.destructive
                            }
                            StyledText {
                                visible: Recorder.recording
                                text: Recorder.formattedTime
                                font.pixelSize: 13
                                font.features: { "tnum": 1 }
                            }
                        }
                        MouseArea {
                            id: recMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: TooltipState.requestShow(parent, Recorder.recording ? "Stop and save recording" : "Record (V)", "")
                            onExited: TooltipState.hide(parent)
                            onPressed: TooltipState.hide(parent)
                            onClicked: root.record()
                        }
                    }

                    ToolbarButton {
                        Layout.leftMargin: 2
                        icon: "close"
                        tooltip: "Close (Esc)"
                        onClicked: Recorder.closeOverlay()
                    }
                }
            }
        }
    }
}
