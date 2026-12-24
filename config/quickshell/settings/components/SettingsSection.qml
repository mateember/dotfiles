import QtQuick
import QtQuick.Layouts
import qs
import qs.components

// Titled settings section wrapping a SettingsCard.
ColumnLayout {
    id: root

    property string title: ""
    property string description: ""
    default property alias content: card.content
    property int cardPadding: 4
    property int cardSpacing: 0
    property bool cardVisible: true

    Layout.fillWidth: true
    spacing: 8

    ColumnLayout {
        visible: root.title !== "" || root.description !== ""
        Layout.fillWidth: true
        Layout.leftMargin: 4
        spacing: 2

        StyledText {
            visible: root.title !== ""
            Layout.fillWidth: true
            text: root.title
            font.pixelSize: 14
            font.weight: Font.DemiBold
            color: Theme.text
        }

        StyledText {
            visible: root.description !== ""
            Layout.fillWidth: true
            text: root.description
            font.pixelSize: 12
            color: Theme.textDim
            wrapMode: Text.WordWrap
        }
    }

    SettingsCard {
        id: card
        visible: root.cardVisible
        padding: root.cardPadding
        spacing: root.cardSpacing
    }
}
