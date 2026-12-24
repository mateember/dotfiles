import QtQuick
import qs
import qs.services

// Icon/text button for the bar: a 28px pill, transparent until hovered, accent-tinted
// while its popup is open, with an optional hover tooltip. The click area covers the
// full bar height. Put content inside; it is centered. Emits clicked(button) and scrolled(deltaY).
Item {
    id: root

    default property alias content: inner.data
    property bool active: false          // e.g. popup open
    property int horizontalPadding: 7
    property string tooltip: ""
    property string tooltipSubtext: ""
    property alias hovered: mouse.containsMouse
    property alias pressed: mouse.pressed

    signal clicked(int button)
    signal scrolled(real deltaY)

    onTooltipChanged: if (mouse.containsMouse) TooltipState.updateText(root, root.tooltip, root.tooltipSubtext)
    onTooltipSubtextChanged: if (mouse.containsMouse) TooltipState.updateText(root, root.tooltip, root.tooltipSubtext)
    onActiveChanged: if (active) TooltipState.hide(root)
    Component.onDestruction: TooltipState.hide(root)

    implicitHeight: Math.min(28, Theme.barHeight - 6)
    implicitWidth: Math.max(implicitHeight + 2, inner.childrenRect.width + 2 * horizontalPadding)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: mouse.pressed ? Theme.iconButtonPressed
             : root.active ? (mouse.containsMouse ? Theme.accentSoftHover : Theme.accentSoft)
             : mouse.containsMouse ? Theme.componentHover
             : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
    }

    Item {
        id: inner
        anchors.centerIn: parent
        width: childrenRect.width
        height: childrenRect.height
    }

    // scrolled() fires once per mouse notch, also for touchpad scrolling (see ScrollStepper).
    ScrollStepper {
        id: stepper
        onStepped: dir => root.scrolled(dir * 120)
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        // Extend the hit area to the full bar height (touchpad-friendly).
        anchors.topMargin: -Math.max(0, (Theme.barHeight - root.height) / 2)
        anchors.bottomMargin: -Math.max(0, (Theme.barHeight - root.height) / 2)
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.tooltip !== "" && !root.active) TooltipState.requestShow(root, root.tooltip, root.tooltipSubtext)
        onExited: TooltipState.hide(root)
        onPressed: TooltipState.hide(root)
        onClicked: e => root.clicked(e.button)
        onWheel: e => stepper.feed(e)
    }
}
