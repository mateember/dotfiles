import QtQuick
import QtQuick.Layouts
import qs
import qs.components

// Touch- and keyboard-friendly settings row (min height 50px), with a hairline above it
// when another visible row precedes it in the same card.
Rectangle {
    id: root

    property string icon: ""
    property color iconColor: highlighted ? Theme.accentInk : Theme.textDim
    property bool iconFilled: false
    property string title: ""
    property string subtitle: ""
    property color subtitleColor: Theme.textDim
    property bool clickable: false
    property bool highlighted: false
    property bool rowEnabled: true
    default property alias trailing: trailingRow.data

    signal clicked(int button)

    Layout.fillWidth: true
    implicitHeight: Math.max(50, mainRow.implicitHeight + 20)
    radius: 12
    opacity: rowEnabled ? 1.0 : 0.45
    color: {
        if (clickable && rowEnabled && mouse.pressed) return Theme.componentPressed;
        if (highlighted) return Theme.accentSoft;
        if (clickable && rowEnabled && (mouse.containsMouse || activeFocus)) return Theme.alpha(Theme.text, 0.05);
        return "transparent";
    }
    border.width: activeFocus ? 1.5 : 0
    border.color: Theme.accentLine

    function hasVisibleRowBefore(): bool {
        const p = root.parent;
        if (!p) return false;
        const kids = p.children;
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i];
            if (c === root) return false;
            if (c.visible && c.height > 0) return true;
        }
        return false;
    }
    Rectangle {
        visible: !root.highlighted && root.hasVisibleRowBefore()
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        height: 1
        color: Theme.alpha(Theme.text, 0.06)
    }

    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    activeFocusOnTab: clickable && rowEnabled
    Keys.onReturnPressed: if (clickable && rowEnabled) root.clicked(Qt.LeftButton)
    Keys.onEnterPressed: if (clickable && rowEnabled) root.clicked(Qt.LeftButton)
    Keys.onSpacePressed: if (clickable && rowEnabled) root.clicked(Qt.LeftButton)

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.clickable && root.rowEnabled
        hoverEnabled: root.clickable && root.rowEnabled
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: e => root.clicked(e.button)
    }

    RowLayout {
        id: mainRow
        anchors {
            fill: parent
            leftMargin: 12
            rightMargin: 12
            topMargin: 10
            bottomMargin: 10
        }
        spacing: 12

        Rectangle {
            visible: root.icon !== ""
            implicitWidth: 32
            implicitHeight: 32
            radius: 9
            color: root.highlighted ? Theme.accentSoftHover : Theme.component

            Icon {
                anchors.centerIn: parent
                icon: root.icon
                filled: root.iconFilled
                size: 18
                color: root.iconColor
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font.pixelSize: 14
                font.weight: Font.Medium
                color: Theme.text
                wrapMode: Text.WordWrap
            }

            StyledText {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                text: root.subtitle
                font.pixelSize: 12
                color: root.subtitleColor
                wrapMode: Text.WordWrap
            }
        }

        RowLayout {
            id: trailingRow
            spacing: Theme.spaceXxs
            Layout.alignment: Qt.AlignVCenter
        }
    }
}
