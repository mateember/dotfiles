import QtQuick
import QtQuick.Layouts
import qs
import qs.services

// 38px pill for floating toolbars (capture): icon with an optional label and trailing
// glyph. `selected` uses a raised neutral fill; `primary` is the solid accent action.
Rectangle {
    id: root

    property string icon: ""
    property bool iconFilled: false
    property string label: ""
    property string trailingIcon: ""
    property string badge: ""          // short text after the icon (e.g. "3s")
    property bool selected: false
    property bool primary: false
    property bool enabled: true
    property string tooltip: ""

    signal clicked()

    readonly property bool iconOnly: label === "" && badge === "" && trailingIcon === ""
    readonly property color fg: primary ? Theme.fgOnAccent : selected ? Theme.text : Theme.textDim

    implicitHeight: 38
    implicitWidth: iconOnly ? 38 : content.implicitWidth + 24
    radius: height / 2
    opacity: enabled ? 1 : 0.4
    color: primary ? (mouse.containsMouse ? Theme.accentHover : Theme.accent)
         : selected ? Theme.alpha(Theme.text, 0.14)
         : mouse.pressed ? Theme.alpha(Theme.text, 0.12)
         : mouse.containsMouse ? Theme.alpha(Theme.text, 0.08)
         : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    onTooltipChanged: if (mouse.containsMouse) TooltipState.updateText(root, root.tooltip, "")
    Component.onDestruction: TooltipState.hide(root)

    RowLayout {
        id: content
        anchors.centerIn: parent
        spacing: 6
        Icon {
            visible: root.icon !== ""
            icon: root.icon
            filled: root.iconFilled
            size: root.iconOnly ? 20 : 19
            color: root.fg
        }
        StyledText {
            visible: root.label !== "" || root.badge !== ""
            text: root.label !== "" ? root.label : root.badge
            font.pixelSize: 13
            font.weight: root.selected || root.primary ? Font.Medium : Font.Normal
            font.features: { "tnum": 1 }
            color: root.fg
        }
        Icon {
            visible: root.trailingIcon !== ""
            Layout.leftMargin: -2
            icon: root.trailingIcon
            size: 16
            color: root.primary ? root.fg : Theme.textFaint
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.tooltip !== "") TooltipState.requestShow(root, root.tooltip, "")
        onExited: TooltipState.hide(root)
        onPressed: TooltipState.hide(root)
        onClicked: root.clicked()
    }
}
