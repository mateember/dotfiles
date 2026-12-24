import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs

// Quick settings tile: icon + title + status line, solid accent when on.
// The main area toggles (clicked); with `detail`, a separate 38px strip on the right
// opens the item's full menu (detailClicked).
ClippingRectangle {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property bool checked: false
    property bool detail: false
    property bool enabled: true

    signal clicked()
    signal detailClicked()

    Layout.fillWidth: true
    implicitHeight: 56
    radius: Theme.radiusM
    opacity: enabled ? 1 : 0.45
    color: checked ? Theme.accent : Theme.component
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    readonly property color fg: checked ? Theme.fgOnAccent : Theme.text
    readonly property color fgSoft: checked ? Theme.alpha(Theme.fgOnAccent, 0.68) : Theme.textFaint
    readonly property color hoverTint: checked ? Theme.alpha(Theme.fgOnAccent, mainMouse.pressed ? 0.14 : 0.08)
                                               : Theme.alpha(Theme.text, mainMouse.pressed ? 0.10 : 0.06)

    // Main (toggle) area
    Rectangle {
        id: mainArea
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: root.detail ? detailArea.left : parent.right
        color: mainMouse.containsMouse ? root.hoverTint : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        MouseArea {
            id: mainMouse
            anchors.fill: parent
            enabled: root.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clicked()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: Theme.spaceXxs
            spacing: 10

            Icon {
                icon: root.icon
                filled: root.checked
                size: 21
                color: root.fg
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    text: root.title
                    color: root.fg
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.subtitle
                    color: root.fgSoft
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Detail strip
    Rectangle {
        id: detailArea
        visible: root.detail
        width: 38
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        color: detailMouse.containsMouse
               ? (root.checked ? Theme.alpha(Theme.fgOnAccent, detailMouse.pressed ? 0.14 : 0.08)
                               : Theme.alpha(Theme.text, detailMouse.pressed ? 0.10 : 0.06))
               : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        Rectangle {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: parent.height
            color: root.checked ? Theme.alpha(Theme.fgOnAccent, 0.14) : Theme.alpha(Theme.text, 0.06)
        }
        Icon {
            anchors.centerIn: parent
            icon: "chevron_right"
            size: 19
            color: root.checked ? Theme.alpha(Theme.fgOnAccent, 0.72) : Theme.textFaint
        }
        MouseArea {
            id: detailMouse
            anchors.fill: parent
            enabled: root.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.detailClicked()
        }
    }
}
