import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// Desktop-style floating application chooser dropdown menu.
// Reparents its overlay layer to Window.contentItem while open so it floats freely
// above Flickables and cards without clipping, flips upward near the bottom edge,
// and supports full mouse + keyboard navigation (Up/Down/Enter/Escape).
Item {
    id: root

    property bool open: false
    property var role: null
    property string currentDesktop: ""
    property Item anchorItem: null

    property bool showAllApps: false
    property bool showMimeDetails: false
    property string searchText: ""
    property int cursor: 0

    // Cached anchor rectangle inside overlayRoot
    property real anchorX: 0
    property real anchorY: 0
    property real anchorW: 250
    property real anchorH: 36

    signal picked(string roleId, string desktopFile)

    readonly property var recommendedApps: {
        if (!role) return [];
        return SystemManager.roleHandlers[role.id] || [];
    }

    readonly property var filteredCatalog: {
        const q = root.searchText.trim().toLowerCase();
        const cat = SystemManager.desktopAppsCatalog || [];
        if (!q) return cat;
        return cat.filter(a =>
            (a.name && a.name.toLowerCase().includes(q))
            || (a.genericName && a.genericName.toLowerCase().includes(q))
            || (a.comment && a.comment.toLowerCase().includes(q))
            || (a.desktopFile && a.desktopFile.toLowerCase().includes(q))
        );
    }

    readonly property var activeList: showAllApps ? filteredCatalog : recommendedApps

    readonly property var roleMimeList: {
        if (!role) return [];
        return SystemManager.mimesForRole(role.id, currentDesktop);
    }

    function openFor(roleObj, curDesktop: string, anchor: Item) {
        if (root.open && root.role && roleObj && root.role.id === roleObj.id) {
            root.close();
            return;
        }
        root.role = roleObj;
        root.currentDesktop = curDesktop || "";
        root.anchorItem = anchor;
        const handlers = roleObj ? (SystemManager.roleHandlers[roleObj.id] || []) : [];
        root.showAllApps = handlers.length === 0;
        root.showMimeDetails = false;
        root.searchText = "";
        root.cursor = 0;
        root.open = true;
        Qt.callLater(() => {
            root.updateAnchorPosition();
            if (root.showAllApps) searchField.focusInput();
            else menuCard.forceActiveFocus();
        });
    }

    function close() {
        if (!root.open) return;
        searchField.clearFocus();
        root.open = false;
        const btn = root.anchorItem;
        Qt.callLater(() => {
            if (btn && btn.visible) btn.forceActiveFocus();
        });
    }

    function updateAnchorPosition() {
        if (!root.anchorItem || !overlayRoot) return;
        const pt = root.anchorItem.mapToItem(overlayRoot, 0, 0);
        root.anchorX = pt.x;
        root.anchorY = pt.y;
        root.anchorW = root.anchorItem.width;
        root.anchorH = root.anchorItem.height;
    }

    function selectApp(desktopFile: string) {
        if (!root.role || !desktopFile) return;
        const rid = root.role.id;
        root.close();
        root.picked(rid, desktopFile);
    }

    function moveCursor(delta: int) {
        const len = root.activeList.length;
        if (len <= 0) return;
        root.cursor = (root.cursor + delta + len) % len;
        if (root.showAllApps) allListView.positionViewAtIndex(root.cursor, ListView.Contain);
        else recListView.positionViewAtIndex(root.cursor, ListView.Contain);
    }

    function handleEscape() {
        if (root.showAllApps && root.searchText !== "") {
            root.searchText = "";
            searchField.text = "";
            root.cursor = 0;
        } else if (root.showAllApps && root.recommendedApps.length > 0) {
            root.showAllApps = false;
            root.cursor = 0;
            menuCard.forceActiveFocus();
        } else {
            root.close();
        }
    }

    onShowAllAppsChanged: {
        root.cursor = 0;
        if (root.open) {
            Qt.callLater(() => {
                if (root.showAllApps) searchField.focusInput();
                else menuCard.forceActiveFocus();
            });
        }
    }

    Component.onDestruction: root.open = false

    Item {
        id: overlayRoot
        parent: (root.open && root.Window.contentItem) ? root.Window.contentItem : root
        anchors.fill: parent
        visible: root.open
        z: 1000

        onWidthChanged: if (root.open) root.updateAnchorPosition()
        onHeightChanged: if (root.open) root.updateAnchorPosition()

        // Transparent click-outside backdrop to dismiss like a native desktop menu
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onPressed: root.close()
        }

        // Elevated desktop menu surface
        Rectangle {
            id: menuCard

            readonly property int menuW: Math.min(340, Math.max(280, overlayRoot.width - 24))
            readonly property int desiredH: Math.min(440, Math.ceil(menuCol.implicitHeight + 16))
            readonly property real spaceBelow: overlayRoot.height - (root.anchorY + root.anchorH + 4) - 12
            readonly property real spaceAbove: root.anchorY - 4 - 12
            readonly property bool openUpward: spaceBelow < Math.min(desiredH, 240) && spaceAbove > spaceBelow

            width: menuW
            height: Math.min(desiredH, Math.max(180, openUpward ? spaceAbove : spaceBelow))
            x: Math.max(12, Math.min(overlayRoot.width - width - 12, root.anchorX + root.anchorW - width))
            y: openUpward
                ? Math.max(12, root.anchorY - height - 4)
                : Math.min(overlayRoot.height - height - 12, root.anchorY + root.anchorH + 4)

            radius: Theme.radiusM
            color: Theme.primary
            border.width: 1
            border.color: Theme.popupBorder
            clip: true
            focus: root.open

            // Subtle outer shadow ring for desktop menu elevation
            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                z: -1
                radius: parent.radius + 1
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(0, 0, 0, 0.45)
            }

            opacity: root.open ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) {
                    root.handleEscape();
                    e.accepted = true;
                } else if (e.key === Qt.Key_Down) {
                    root.moveCursor(1);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Up) {
                    root.moveCursor(-1);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    const item = root.activeList[root.cursor];
                    if (item) root.selectApp(item.desktopFile);
                    e.accepted = true;
                }
            }

            // Swallow clicks inside the menu so they don't hit the dismiss backdrop
            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: menuCol
                anchors {
                    fill: parent
                    margins: 8
                }
                spacing: 6

                // ---- Top Header Bar ----
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 2
                    spacing: 6

                    // Back button when browsing All Applications
                    Rectangle {
                        visible: root.showAllApps && root.recommendedApps.length > 0
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: Theme.radiusXs
                        color: backMouse.pressed ? Theme.componentPressed
                             : backMouse.containsMouse ? Theme.componentHover : "transparent"

                        Icon {
                            anchors.centerIn: parent
                            icon: "arrow_back"
                            size: 16
                            color: Theme.text
                        }

                        MouseArea {
                            id: backMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.showAllApps = false;
                                root.searchText = "";
                                searchField.text = "";
                            }
                        }
                    }

                    Icon {
                        visible: !(root.showAllApps && root.recommendedApps.length > 0) && Boolean(root.role)
                        icon: root.role ? root.role.icon : ""
                        size: 16
                        color: Theme.accent
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.showAllApps
                            ? ("All Apps · " + (root.role ? root.role.label : ""))
                            : (root.role ? root.role.label : "")
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.DemiBold
                        color: Theme.textStrong
                        elide: Text.ElideRight
                    }

                    // Expandable MIME types chip
                    Rectangle {
                        implicitWidth: mimeChipRow.implicitWidth + 12
                        implicitHeight: 24
                        radius: Theme.radiusXs
                        color: root.showMimeDetails ? Theme.alpha(Theme.accent, 0.2)
                             : mimeChipMouse.containsMouse ? Theme.componentHover : Theme.surface1
                        border.width: 1
                        border.color: root.showMimeDetails ? Theme.alpha(Theme.accent, 0.5) : Theme.divider

                        RowLayout {
                            id: mimeChipRow
                            anchors.centerIn: parent
                            spacing: 2

                            StyledText {
                                text: root.roleMimeList.length + (root.roleMimeList.length === 1 ? " type" : " types")
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: root.showMimeDetails ? Theme.accent : Theme.textDim
                            }

                            Icon {
                                icon: root.showMimeDetails ? "expand_less" : "expand_more"
                                size: 14
                                color: root.showMimeDetails ? Theme.accent : Theme.textDim
                            }
                        }

                        MouseArea {
                            id: mimeChipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.showMimeDetails = !root.showMimeDetails
                        }
                    }
                }

                // ---- Expandable MIME Types Inspection Strip ----
                Rectangle {
                    visible: root.showMimeDetails
                    Layout.fillWidth: true
                    implicitHeight: Math.min(110, mimeFlow.implicitHeight + 12)
                    radius: Theme.radiusS
                    color: Theme.bg
                    border.width: 1
                    border.color: Theme.divider
                    clip: true

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 6
                        contentWidth: width
                        contentHeight: mimeFlow.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        Flow {
                            id: mimeFlow
                            width: parent.width
                            spacing: 4

                            Repeater {
                                model: root.roleMimeList
                                delegate: Rectangle {
                                    required property string modelData
                                    implicitWidth: mTxt.implicitWidth + 10
                                    implicitHeight: mTxt.implicitHeight + 4
                                    radius: Theme.radiusXs
                                    color: Theme.surface1

                                    StyledText {
                                        id: mTxt
                                        anchors.centerIn: parent
                                        text: parent.modelData
                                        font.family: Theme.monoFamily
                                        font.pixelSize: 10
                                        color: Theme.textDim
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Theme.divider
                }

                // ---- Mode A: Recommended Handlers ----
                ColumnLayout {
                    visible: !root.showAllApps
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 6
                        Layout.topMargin: 2
                        text: "RECOMMENDED"
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: Theme.textDim
                    }

                    ListView {
                        id: recListView
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(230, count * 40 + Math.max(0, count - 1) * spacing)
                        Layout.maximumHeight: 230
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.recommendedApps

                        delegate: Rectangle {
                            id: recRow
                            required property var modelData
                            required property int index
                            readonly property bool isCurrent: root.currentDesktop !== ""
                                && root.currentDesktop.replace(/\.desktop$/i, "") === modelData.desktopFile.replace(/\.desktop$/i, "")
                            readonly property bool isHighlighted: recMouse.containsMouse || root.cursor === index

                            width: ListView.view.width
                            height: 40
                            radius: Theme.radiusS
                            color: recMouse.pressed ? Theme.componentPressed
                                 : isCurrent ? Theme.alpha(Theme.accent, 0.16)
                                 : isHighlighted ? Theme.componentHover
                                 : "transparent"

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                spacing: 10

                                IconImage {
                                    id: recIcon
                                    implicitSize: 22
                                    asynchronous: true
                                    property bool failed: false
                                    property string iconName: recRow.modelData.icon || ""
                                    onIconNameChanged: failed = false
                                    onStatusChanged: if (status === Image.Error) failed = true
                                    source: {
                                        if (failed || !iconName) return Quickshell.iconPath("application-x-executable");
                                        return iconName.startsWith("/") ? ("file://" + iconName) : Quickshell.iconPath(iconName, "application-x-executable");
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: recRow.modelData.name
                                        font.pixelSize: Theme.fontSize
                                        font.weight: recRow.isCurrent ? Font.DemiBold : Font.Normal
                                        color: recRow.isCurrent ? Theme.textStrong : Theme.text
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        readonly property string sub: {
                                            const g = recRow.modelData.genericName || "";
                                            if (g && g.toLowerCase() !== recRow.modelData.name.toLowerCase()) return g;
                                            if (recRow.modelData.noDisplay) return recRow.modelData.desktopFile.replace(/\.desktop$/i, "");
                                            return "";
                                        }
                                        visible: sub !== ""
                                        Layout.fillWidth: true
                                        text: sub
                                        font.pixelSize: 11
                                        color: Theme.textDim
                                        elide: Text.ElideRight
                                    }
                                }

                                Icon {
                                    visible: recRow.isCurrent
                                    icon: "check"
                                    size: 18
                                    color: Theme.accent
                                }
                            }

                            MouseArea {
                                id: recMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.cursor = recRow.index
                                onClicked: root.selectApp(recRow.modelData.desktopFile)
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        implicitHeight: 1
                        color: Theme.divider
                    }

                    // "Other Application..." desktop action row
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: Theme.radiusS
                        color: otherMouse.pressed ? Theme.componentPressed
                             : otherMouse.containsMouse ? Theme.componentHover : "transparent"

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 8
                                rightMargin: 8
                            }
                            spacing: 10

                            Icon {
                                icon: "apps"
                                size: 18
                                color: Theme.textDim
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "Other Application…"
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.text
                            }

                            Icon {
                                icon: "chevron_right"
                                size: 16
                                color: Theme.textDim
                            }
                        }

                        MouseArea {
                            id: otherMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.showAllApps = true
                        }
                    }
                }

                // ---- Mode B: Search All Installed Applications ----
                ColumnLayout {
                    visible: root.showAllApps
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    TextField {
                        id: searchField
                        Layout.fillWidth: true
                        implicitHeight: 34
                        placeholder: "Search installed applications…"
                        text: root.searchText
                        onTextChanged: {
                            root.searchText = text;
                            root.cursor = 0;
                        }
                        input.Keys.onDownPressed: root.moveCursor(1)
                        input.Keys.onUpPressed: root.moveCursor(-1)
                        input.Keys.onReturnPressed: {
                            const item = root.filteredCatalog[root.cursor];
                            if (item) root.selectApp(item.desktopFile);
                        }
                        input.Keys.onEnterPressed: {
                            const item = root.filteredCatalog[root.cursor];
                            if (item) root.selectApp(item.desktopFile);
                        }
                        input.Keys.onEscapePressed: root.handleEscape()
                    }

                    StyledText {
                        visible: root.filteredCatalog.length === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 12
                        Layout.bottomMargin: 12
                        horizontalAlignment: Text.AlignHCenter
                        text: "No matching applications"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textDim
                    }

                    ListView {
                        id: allListView
                        visible: count > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(250, count * 40 + Math.max(0, count - 1) * spacing)
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.filteredCatalog

                        delegate: Rectangle {
                            id: allRow
                            required property var modelData
                            required property int index
                            readonly property bool isCurrent: root.currentDesktop !== ""
                                && root.currentDesktop.replace(/\.desktop$/i, "") === modelData.desktopFile.replace(/\.desktop$/i, "")
                            readonly property bool isHighlighted: allMouse.containsMouse || root.cursor === index

                            width: ListView.view.width
                            height: 40
                            radius: Theme.radiusS
                            color: allMouse.pressed ? Theme.componentPressed
                                 : isCurrent ? Theme.alpha(Theme.accent, 0.16)
                                 : isHighlighted ? Theme.componentHover
                                 : "transparent"

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                spacing: 10

                                IconImage {
                                    implicitSize: 22
                                    asynchronous: true
                                    property bool failed: false
                                    property string iconName: allRow.modelData.icon || ""
                                    onIconNameChanged: failed = false
                                    onStatusChanged: if (status === Image.Error) failed = true
                                    source: {
                                        if (failed || !iconName) return Quickshell.iconPath("application-x-executable");
                                        return iconName.startsWith("/") ? ("file://" + iconName) : Quickshell.iconPath(iconName, "application-x-executable");
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: allRow.modelData.name
                                        font.pixelSize: Theme.fontSize
                                        font.weight: allRow.isCurrent ? Font.DemiBold : Font.Normal
                                        color: allRow.isCurrent ? Theme.textStrong : Theme.text
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        readonly property string sub: allRow.modelData.genericName || allRow.modelData.comment || ""
                                        visible: sub !== "" && sub.toLowerCase() !== allRow.modelData.name.toLowerCase()
                                        Layout.fillWidth: true
                                        text: sub
                                        font.pixelSize: 11
                                        color: Theme.textDim
                                        elide: Text.ElideRight
                                    }
                                }

                                Icon {
                                    visible: allRow.isCurrent
                                    icon: "check"
                                    size: 18
                                    color: Theme.accent
                                }
                            }

                            MouseArea {
                                id: allMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.cursor = allRow.index
                                onClicked: root.selectApp(allRow.modelData.desktopFile)
                            }
                        }
                    }
                }
            }
        }
    }
}
