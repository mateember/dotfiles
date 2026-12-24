import QtQuick
import qs

// Single-line text input: soft fill, hairline border, accent ring while focused.
Rectangle {
    id: root

    property alias text: input.text
    property string placeholder: ""
    property alias echoMode: input.echoMode
    property alias input: input
    signal accepted()

    function focusInput() { input.forceActiveFocus(); }
    function clearFocus() { if (input.activeFocus) input.focus = false; }

    onVisibleChanged: if (!visible && input.activeFocus) input.focus = false

    implicitWidth: 200
    implicitHeight: 36
    radius: Theme.radiusS
    color: Theme.component
    border.width: 1
    border.color: input.activeFocus ? Theme.accentLine : Theme.alpha(Theme.text, 0.06)

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: Theme.spaceXs
        anchors.rightMargin: Theme.spaceXs
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.text
        selectionColor: Theme.accent
        selectedTextColor: Theme.fgOnAccent
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        clip: true
        onAccepted: root.accepted()
    }

    StyledText {
        anchors.fill: input
        visible: input.text === ""
        text: root.placeholder
        color: Theme.textFaint
    }
}
