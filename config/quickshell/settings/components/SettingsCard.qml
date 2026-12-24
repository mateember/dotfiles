import QtQuick
import QtQuick.Layouts
import qs

// Rounded card container for grouping related settings rows.
Rectangle {
    id: root

    default property alias content: inner.data
    property int padding: 4
    property int spacing: 0

    Layout.fillWidth: true
    implicitHeight: inner.implicitHeight + 2 * padding
    radius: 18
    color: Theme.component
    border.width: 1
    border.color: Theme.alpha(Theme.text, 0.07)

    ColumnLayout {
        id: inner
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: root.padding
        }
        spacing: root.spacing
    }
}
