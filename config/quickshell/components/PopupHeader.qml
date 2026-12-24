import QtQuick
import QtQuick.Layouts
import qs
import qs.services

// Popup section header: optional back button on the left, title, optional controls on the right.
RowLayout {
    id: root

    function findPopupRoot() {
        let p = root.parent;
        while (p) {
            if (p.popupRoot) return p.popupRoot;
            p = p.parent;
        }
        return null;
    }

    readonly property var _popupRoot: findPopupRoot()
    property string title: ""
    property bool showBack: _popupRoot
        ? Boolean(_popupRoot.canGoBack)
        : (Popups.current !== "" && WidgetHistory.canGoBack)
    property var backAction: null
    default property alias trailing: trail.data

    Layout.fillWidth: true
    Layout.minimumHeight: 36
    spacing: Theme.spaceXxs

    IconButton {
        visible: root.showBack
        icon: "arrow_back"
        implicitWidth: 28
        implicitHeight: 28
        iconSize: 18
        onClicked: {
            if (root.backAction) root.backAction();
            else if (root._popupRoot) root._popupRoot.back();
            else WidgetHistory.backFromPopup();
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: root.showBack ? 0 : 8
        text: root.title
        font.pixelSize: 15
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }
    Row {
        id: trail
        spacing: Theme.spaceXxs
        Layout.alignment: Qt.AlignVCenter
    }
}
