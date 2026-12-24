import QtQuick
import QtQuick.Layouts
import qs
import qs.components

// Segmented control: a dark well with the selected segment as a light pill.
// Model entries: { id, label, icon? }
Rectangle {
    id: root

    property var model: []
    property var selectedId: ""
    property bool groupEnabled: true

    signal picked(var id)

    Layout.fillWidth: true
    implicitWidth: segRow.implicitWidth + 6
    implicitHeight: 38
    radius: height / 2
    color: Qt.rgba(0, 0, 0, 0.22)
    opacity: groupEnabled ? 1.0 : 0.45

    RowLayout {
        id: segRow
        anchors.fill: parent
        anchors.margins: 3
        spacing: 2

        Repeater {
            model: root.model

            delegate: Rectangle {
                id: pill
                required property var modelData
                readonly property bool selected: String(modelData.id) === String(root.selectedId)

                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitWidth: pillRow.implicitWidth + 24
                radius: height / 2
                activeFocusOnTab: root.groupEnabled
                color: selected ? Theme.text
                     : (pillMouse.pressed ? Theme.componentPressed
                      : pillMouse.containsMouse ? Theme.componentHover
                      : "transparent")
                border.width: activeFocus ? 1.5 : 0
                border.color: Theme.accent

                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                Keys.onReturnPressed: if (root.groupEnabled) root.picked(pill.modelData.id)
                Keys.onSpacePressed: if (root.groupEnabled) root.picked(pill.modelData.id)

                RowLayout {
                    id: pillRow
                    anchors.centerIn: parent
                    spacing: 6

                    Icon {
                        visible: Boolean(pill.modelData.icon)
                        icon: pill.modelData.icon || ""
                        size: 16
                        color: pill.selected ? Theme.onLevelFill : Theme.textDim
                    }

                    StyledText {
                        text: pill.modelData.label || String(pill.modelData.id)
                        font.pixelSize: 12
                        font.weight: pill.selected ? Font.DemiBold : Font.Medium
                        color: pill.selected ? Theme.onLevelFill : Theme.textDim
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: pillMouse
                    anchors.fill: parent
                    enabled: root.groupEnabled
                    hoverEnabled: root.groupEnabled
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.picked(pill.modelData.id)
                }
            }
        }
    }
}
