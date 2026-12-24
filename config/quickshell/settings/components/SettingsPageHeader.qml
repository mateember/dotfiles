import QtQuick
import QtQuick.Layouts
import qs
import qs.components

// Header strip at the top of each settings page.
RowLayout {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""
    default property alias actions: actionsRow.data

    Layout.fillWidth: true
    Layout.bottomMargin: 6
    spacing: Theme.spaceXs

    // The sidebar already shows the page icon; the header is title + description only.
    Rectangle {
        visible: false
        implicitWidth: 44
        implicitHeight: 44
        radius: Theme.radiusS
        color: Theme.alpha(Theme.accent, 0.18)
        border.width: 1
        border.color: Theme.alpha(Theme.accent, 0.35)

        Icon {
            anchors.centerIn: parent
            icon: root.icon
            size: 24
            color: Theme.accent
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2

        StyledText {
            Layout.fillWidth: true
            text: root.title
            font.pixelSize: 23
            font.weight: Font.DemiBold
            font.letterSpacing: -0.3
            color: Theme.text
            elide: Text.ElideRight
        }

        StyledText {
            visible: root.subtitle !== ""
            Layout.fillWidth: true
            text: root.subtitle
            font.pixelSize: 13
            color: Theme.textDim
            wrapMode: Text.WordWrap
        }
    }

    RowLayout {
        id: actionsRow
        spacing: Theme.spaceXxs
        Layout.alignment: Qt.AlignVCenter
    }
}
