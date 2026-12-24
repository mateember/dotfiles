import QtQuick
import QtQuick.Layouts
import qs

// A row in a popup list: icon, title, optional subtitle, optional trailing items.
// highlighted = selected/active (accent-tinted text and icon).
Rectangle {
    id: root

    property string icon: ""
    property bool iconFilled: false
    property string text: ""
    property string subtext: ""
    property bool highlighted: false
    property color iconColor: highlighted ? Theme.accentInk : Theme.textDim
    property color subtextColor: Theme.textFaint
    property bool enabled: true
    property bool selected: false   // keyboard selection (arrow / vim keys), drawn like hover
    default property alias trailing: trail.data

    signal clicked(int button)
    signal hovered()

    Layout.fillWidth: true
    implicitWidth: row.implicitWidth + 16
    implicitHeight: subtext !== "" ? 48 : 40
    radius: Theme.radiusS
    color: mouse.pressed ? Theme.componentPressed
         : (mouse.containsMouse || selected) && enabled ? Theme.componentHover
         : "transparent"
    opacity: enabled ? 1 : 0.5
    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: e => root.clicked(e.button)
        onContainsMouseChanged: if (containsMouse) root.hovered()
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 10

        Icon {
            visible: root.icon !== ""
            icon: root.icon
            filled: root.iconFilled
            size: 19
            color: root.iconColor
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            StyledText {
                Layout.fillWidth: true
                text: root.text
                elide: Text.ElideRight
                color: root.highlighted ? Theme.accentInk : Theme.text
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.subtext !== ""
                text: root.subtext
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeSmall
                color: root.subtextColor
            }
        }

        Row {
            id: trail
            spacing: Theme.spaceXxxs
            Layout.alignment: Qt.AlignVCenter
        }
    }
}
