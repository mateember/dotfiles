import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs
import qs.components
import qs.services

// Indicators for the workspaces that exist on the monitor this bar is on.
// Active workspace: a wider accent pill that slides between the digits.
// Urgent workspaces get a red tint.
Item {
    id: root

    required property ShellScreen screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(root.screen)
    readonly property int activeId: monitor?.activeWorkspace?.id ?? -1

    readonly property var ids: Hyprland.workspaces.values
        .filter(w => w.id > 0 && root.monitor && w.monitor === root.monitor)
        .map(w => w.id)
        .sort((a, b) => a - b)

    readonly property int activeIndex: ids.indexOf(activeId)
    readonly property int circleSize: Math.min(Theme.workspaceCircle, Math.max(16, Theme.barHeight - 6))
    readonly property int cellPad: 2                       // gap on each side of a circle
    readonly property int cellWidth: circleSize + 2 * cellPad
    readonly property int activeWidth: cellWidth + 8       // active pill is 8px wider
    readonly property int cellHeight: Theme.barHeight

    implicitWidth: ids.length === 0 ? cellWidth : (ids.length - 1) * cellWidth + (activeIndex >= 0 ? activeWidth : cellWidth)
    implicitHeight: cellHeight

    function workspaceFor(id: int): HyprlandWorkspace {
        const all = Hyprland.workspaces.values;
        for (let i = 0; i < all.length; i++)
            if (all[i].id === id) return all[i];
        return null;
    }

    // Smooth sliding active workspace pill
    Rectangle {
        id: activePill
        visible: root.activeIndex >= 0
        width: root.activeWidth - 2 * root.cellPad
        height: root.circleSize
        radius: height / 2
        color: Theme.accent
        y: Math.round((root.cellHeight - height) / 2)
        x: Math.max(0, root.activeIndex) * root.cellWidth + root.cellPad

        Behavior on x {
            NumberAnimation {
                duration: Theme.animNormal
                easing.type: Easing.OutCubic
            }
        }
    }

    Row {
        anchors.fill: parent
        spacing: 0

        Repeater {
            model: root.ids

            delegate: Item {
                id: ws
                required property int modelData
                readonly property bool isActive: modelData === root.activeId
                readonly property HyprlandWorkspace workspace: root.workspaceFor(modelData)
                readonly property bool urgent: workspace?.urgent ?? false

                width: isActive ? root.activeWidth : root.cellWidth
                height: root.cellHeight
                Behavior on width { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: circle
                    x: root.cellPad
                    y: Math.round((root.cellHeight - height) / 2)
                    width: ws.width - 2 * root.cellPad
                    height: root.circleSize
                    radius: height / 2
                    color: ws.isActive ? "transparent"
                         : ws.urgent ? Theme.alpha(Theme.destructive, 0.35)
                         : mouse.containsMouse ? Theme.componentHover
                         : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }

                // Center the digits' visible shape inside the circle.
                // QtRendering avoids FreeType integer hinting shifts at scale=1; vertical
                // alignment uses a symmetric lining figure ("8") so adjacent workspaces
                // share one baseline without 1px per-glyph tightBoundingRect rounding jumps.
                StyledText {
                    id: number
                    text: String(ws.modelData)
                    readonly property bool multiDigit: text.length >= 2
                    font.pixelSize: Math.max(10, Theme.barFontSize - (multiDigit ? 3 : 1))
                    font.weight: ws.isActive ? Font.DemiBold : Font.Medium
                    renderType: Text.QtRendering
                    verticalAlignment: Text.AlignTop
                    color: ws.isActive ? Theme.fgOnAccent : Theme.textDim
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // Proportional optical nudges (fraction of font.pixelSize) for digits with
                    // asymmetrical visual weight or integer tightBoundingRect rounding bias.
                    readonly property var opticalOffsetsX: ({
                        "1": -0.075,
                        "3": -0.055,
                        "7": -0.03,
                        "9": -0.035,
                        "11": -0.075,
                        "16": -0.03,
                        "19": -0.04,
                    })
                    readonly property real opticalShiftX: (opticalOffsetsX[text] ?? 0) * font.pixelSize

                    x: circle.x + (circle.width - metrics.tightBoundingRect.width) / 2 - metrics.tightBoundingRect.x + opticalShiftX
                    // tightBoundingRect.y is relative to the baseline (negative = above it)
                    y: circle.y + (circle.height - refMetrics.tightBoundingRect.height) / 2 - (baselineOffset + refMetrics.tightBoundingRect.y)
                    TextMetrics {
                        id: metrics
                        font: number.font
                        text: number.text
                    }
                    TextMetrics {
                        id: refMetrics
                        font: number.font
                        text: "8"
                    }
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: TooltipState.requestShow(ws, "Workspace " + ws.modelData, "Right-click for Overview · Scroll to switch")
                    onExited: TooltipState.hide(ws)
                    onPressed: TooltipState.hide(ws)
                    onClicked: m => {
                        if (m.button === Qt.LeftButton) Hypr.focusWorkspace(ws.modelData);
                        else Hypr.toggleOverview();
                    }
                }
            }
        }
    }

    // Scroll over the indicators to move between workspaces on this monitor.
    ScrollStepper {
        id: stepper
        cooldown: 250
        onStepped: dir => Hypr.focusWorkspace(dir > 0 ? "m-1" : "m+1")
    }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: e => stepper.feed(e)
    }
}
