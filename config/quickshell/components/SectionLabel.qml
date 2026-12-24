import QtQuick
import QtQuick.Layouts
import qs

// Small dim heading inside a popup ("Output", "Available", "VPN").
StyledText {
    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.topMargin: 6
    Layout.bottomMargin: 2
    font.pixelSize: 12
    font.weight: Font.Medium
    color: Theme.textFaint
    elide: Text.ElideRight
}
