import QtQuick
import qs
import qs.components

// Bare 36px icon button drawn straight over the lock screen backdrop.
// `armed` (waiting for a confirming second press) tints it in the destructive color.
Rectangle {
    id: root

    property string icon: ""
    property bool filled: false
    property bool armed: false
    signal clicked()

    implicitWidth: 36
    implicitHeight: 36
    radius: 18
    color: armed ? Theme.alpha(Theme.destructive, 0.18)
         : mouse.pressed ? Qt.rgba(1, 1, 1, 0.16)
         : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10)
         : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    Icon {
        anchors.centerIn: parent
        icon: root.icon
        filled: root.filled
        size: 20
        color: root.armed ? Theme.destructive : Qt.rgba(1, 1, 1, 0.85)
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
