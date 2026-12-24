import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// Volume. Scroll to change, middle click to mute, click for the mixer.
BarButton {
    id: root

    active: pop.open
    tooltip: Audio.muted ? "Volume · Muted" : (`Volume ${Math.round(Audio.volume * 100)}% · ${Audio.nodeName(Audio.sink)}`)
    tooltipSubtext: "Scroll to adjust · Middle-click to mute"
    onClicked: button => button === Qt.MiddleButton ? Audio.toggleMute() : pop.toggle()
    onScrolled: delta => Audio.step(delta > 0 ? 0.05 : -0.05)

    Icon { icon: Audio.icon }

    // Level slider with the percentage on the right; tapping the icon toggles mute.
    component VolumeRow: RowLayout {
        id: row
        property PwNode node
        property string icon
        property string mutedIcon
        readonly property bool muted: row.node?.audio?.muted ?? false
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        spacing: 8
        StyledSlider {
            Layout.fillWidth: true
            level: true
            icon: row.muted ? row.mutedIcon : row.icon
            iconClickable: true
            dimmed: row.muted
            to: Audio.maxVolume
            value: row.node?.audio?.volume ?? 0
            onMoved: v => Audio.setNodeVolume(row.node, v)
            onIconClicked: if (row.node?.audio) row.node.audio.muted = !row.node.audio.muted
        }
        StyledText {
            text: row.muted ? "Off" : Math.round((row.node?.audio?.volume ?? 0) * 100) + "%"
            Layout.preferredWidth: 34
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 12
            font.features: { "tnum": 1 }
            color: Theme.textDim
        }
    }

    component SectionLabel: StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.topMargin: 6
        Layout.bottomMargin: 2
        font.pixelSize: 12
        font.weight: Font.Medium
        color: Theme.textFaint
    }

    Popup {
        id: pop
        name: "volume"
        anchorItem: root
        contentWidth: 280

        contentComponent: Component {
            ColumnLayout {
                id: volContent
                spacing: 6

                PopupHeader {
                    title: "Sound"
                    AppButton { icon: "tune"; command: ["pavucontrol"] }
                    IconButton { icon: "settings"; onClicked: { Popups.close(); SettingsState.openPage("sound", ""); } }
                }

                VolumeRow { node: Audio.sink; icon: "volume_up"; mutedIcon: "volume_off" }
                VolumeRow { node: Audio.source; icon: "mic"; mutedIcon: "mic_off"; visible: !!Audio.source }

                SectionLabel { text: "Output" }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Repeater {
                        model: Audio.sinks
                        delegate: ListItem {
                            id: dev
                            required property PwNode modelData
                            readonly property bool current: modelData === Audio.sink
                            icon: Audio.deviceIcon(modelData)
                            text: Audio.deviceLabel(modelData)
                            onClicked: Audio.setDefaultSink(modelData)
                            Icon {
                                visible: dev.current
                                icon: "check"
                                size: 19
                                color: Theme.accentInk
                            }
                            StyledText {
                                visible: !dev.current && String(dev.modelData?.name ?? "").startsWith("bluez_")
                                text: "Bluetooth"
                                font.pixelSize: 12
                                color: Theme.textFaint
                            }
                        }
                    }
                }

                SectionLabel { text: "Input"; visible: Audio.sources.length > 1 }
                ColumnLayout {
                    visible: Audio.sources.length > 1
                    Layout.fillWidth: true
                    spacing: 0
                    Repeater {
                        model: Audio.sources.length > 1 ? Audio.sources : []
                        delegate: ListItem {
                            id: dev
                            required property PwNode modelData
                            readonly property bool current: modelData === Audio.source
                            icon: Audio.deviceIcon(modelData)
                            text: Audio.deviceLabel(modelData)
                            onClicked: Audio.setDefaultSource(modelData)
                            Icon {
                                visible: dev.current
                                icon: "check"
                                size: 19
                                color: Theme.accentInk
                            }
                            StyledText {
                                visible: !dev.current && String(dev.modelData?.name ?? "").startsWith("bluez_")
                                text: "Bluetooth"
                                font.pixelSize: 12
                                color: Theme.textFaint
                            }
                        }
                    }
                }

                SectionLabel { text: "Apps"; visible: Audio.streams.length > 0 }
                Repeater {
                    model: Audio.streams
                    delegate: RowLayout {
                        id: app
                        required property PwNode modelData
                        readonly property bool muted: modelData?.audio?.muted ?? false
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 12
                        implicitHeight: 36
                        spacing: 10

                        Item {
                            implicitWidth: 24
                            implicitHeight: 24
                            readonly property string iconPath: {
                                const n = Audio.streamIconName(app.modelData);
                                return n ? Quickshell.iconPath(n, true) : "";
                            }
                            IconImage {
                                id: appIcon
                                anchors.fill: parent
                                visible: parent.iconPath !== "" && status === Image.Ready
                                source: parent.iconPath
                                asynchronous: true
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: !appIcon.visible
                                radius: 7
                                color: Theme.componentHover
                                Icon { anchors.centerIn: parent; icon: "graphic_eq"; size: 15; color: Theme.textDim }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (app.modelData?.audio) app.modelData.audio.muted = !app.muted
                            }
                        }
                        StyledText {
                            Layout.preferredWidth: 72
                            text: Audio.nodeName(app.modelData)
                            font.pixelSize: 13
                            color: app.muted ? Theme.textFaint : Theme.text
                            elide: Text.ElideRight
                        }
                        StyledSlider {
                            Layout.fillWidth: true
                            to: Audio.maxVolume
                            value: app.modelData?.audio?.volume ?? 0
                            opacity: app.muted ? 0.45 : 1
                            fillColor: Theme.textDim
                            handleColor: Theme.textStrong
                            onMoved: v => Audio.setNodeVolume(app.modelData, v)
                        }
                    }
                }
            }
        }
    }
}
