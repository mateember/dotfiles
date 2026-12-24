import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// On-screen display on the focused monitor, click-through (empty input mask):
// - levels (volume, brightness, ...): a 232x40 pill near the bottom center with a thin track;
// - status messages (Caps Lock, Wi-Fi on, ...): a 32px pill centered under the bar.
Scope {
    id: root

    readonly property ShellScreen targetScreen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null
    readonly property bool isLevel: Osd.value >= 0
    readonly property real fraction: Math.max(0, Math.min(1, Osd.value / Osd.max))
    readonly property bool muted: isLevel && Osd.value <= 0.0001

    // ---- level pill ----
    PanelWindow {
        screen: root.targetScreen
        visible: (Osd.visible && root.isLevel) || levelPill.opacity > 0
        color: "transparent"
        anchors.bottom: true
        margins.bottom: 56
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        implicitWidth: 232
        implicitHeight: 40
        mask: Region {}

        WlrLayershell.namespace: "hcs-osd"
        WlrLayershell.layer: WlrLayer.Overlay

        Rectangle {
            id: levelPill
            anchors.fill: parent
            radius: height / 2
            color: Theme.osdBg
            border.color: Theme.popupBorder
            border.width: Theme.popupBorderWidth
            opacity: Osd.visible && root.isLevel ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 14
                spacing: 10

                Icon {
                    icon: Osd.icon
                    filled: true
                    size: 19
                    color: root.muted ? Theme.textFaint : Theme.text
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    color: Theme.alpha(Theme.text, 0.14)
                    Rectangle {
                        width: parent.width * root.fraction
                        height: parent.height
                        radius: parent.radius
                        color: root.muted ? Theme.textFaint
                             : Osd.value > 1.0001 ? Theme.warning   // above 100 % volume
                             : Theme.accent
                        Behavior on width { NumberAnimation { duration: Theme.animFast } }
                    }
                }
                StyledText {
                    Layout.preferredWidth: 28
                    horizontalAlignment: Text.AlignRight
                    text: Math.round(Osd.value * 100)
                    font.pixelSize: 13
                    font.features: { "tnum": 1 }
                    color: Theme.textDim
                }
            }
        }
    }

    // ---- status pill ----
    PanelWindow {
        screen: root.targetScreen
        visible: (Osd.visible && !root.isLevel) || statusPill.opacity > 0
        color: "transparent"
        anchors.top: true
        margins.top: Theme.panelMargin + Theme.barHeight + Theme.popupGap + 2
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        implicitWidth: Math.min(480, statusRow.implicitWidth + 24)
        implicitHeight: 32
        mask: Region {}

        WlrLayershell.namespace: "hcs-osd"
        WlrLayershell.layer: WlrLayer.Overlay

        Rectangle {
            id: statusPill
            anchors.fill: parent
            radius: height / 2
            color: Theme.osdBg
            border.color: Theme.popupBorder
            border.width: Theme.popupBorderWidth
            opacity: Osd.visible && !root.isLevel ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }

            RowLayout {
                id: statusRow
                anchors.verticalCenter: parent.verticalCenter
                x: 10
                width: parent.width - 24
                spacing: 8

                Rectangle {
                    visible: Osd.swatch.a > 0
                    implicitWidth: 18
                    implicitHeight: 18
                    radius: 9
                    color: Osd.swatch
                    border.color: Theme.componentBorder
                    border.width: 1
                }
                Icon {
                    visible: Osd.swatch.a === 0
                    icon: Osd.icon
                    filled: true
                    size: 17
                    color: Theme.accentInk
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Osd.label
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }
        }
    }
}
