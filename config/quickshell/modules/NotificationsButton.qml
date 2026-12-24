import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Notifications
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// Notification center: grouped by application (expandable stacks), Do Not Disturb
// & Smart Auto-DND indicator, inline reply support, clear all, and media card.
// Middle click on the bar icon toggles Do Not Disturb.
BarButton {
    id: root

    active: pop.open
    tooltip: Notifs.dnd ? "Notifications · Do Not Disturb"
           : Notifs.smartDndActive ? (`Notifications · Auto-DND (${Notifs.smartDndReason})`)
           : (Notifs.history.length > 0 ? `Notifications (${Notifs.history.length})` : "Notifications")
    tooltipSubtext: "Middle-click to toggle DND · SUPER+N"
    onClicked: button => button === Qt.MiddleButton ? Notifs.toggleDnd() : pop.toggle()

    Icon {
        icon: Notifs.effectiveDnd ? "notifications_off" : (Notifs.history.length > 0 ? "notifications_unread" : "notifications")
        color: Notifs.effectiveDnd ? Theme.textDim : Theme.text
    }

    Popup {
        id: pop
        name: "notifications"
        anchorItem: root
        contentWidth: 372

        contentComponent: Component {
            ColumnLayout {
                id: notifContent
                spacing: 10

                // Map of appKey -> bool for expanded notification stacks
                property var expandedGroups: ({})

                function isExpanded(key: string): bool {
                    return Boolean(expandedGroups[key]);
                }
                function toggleGroup(key: string) {
                    const next = Object.assign({}, expandedGroups);
                    next[key] = !next[key];
                    expandedGroups = next;
                }

                // Group history by appName while preserving newest-first group ordering
                readonly property var groupedHistory: {
                    const map = {};
                    const order = [];
                    for (const n of Notifs.history) {
                        const app = (n.appName || "Notification").trim() || "Notification";
                        const key = app.toLowerCase();
                        if (!map[key]) {
                            map[key] = { key: key, appName: app, items: [] };
                            order.push(key);
                        }
                        map[key].items.push(n);
                    }
                    return order.map(k => map[k]);
                }

                // Toasts would duplicate what the center shows.
                Component.onCompleted: Notifs.toasts = []

                // ---- header: title, count, clear all ----
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumHeight: 36
                    spacing: 8
                    StyledText {
                        Layout.leftMargin: 6
                        text: "Notifications"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    StyledText {
                        visible: Notifs.history.length > 0
                        text: String(Notifs.history.length)
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: Theme.textFaint
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: Notifs.history.length > 0
                        implicitWidth: clearTxt.implicitWidth + 24
                        implicitHeight: 32
                        radius: 16
                        color: clearMouse.containsMouse ? Theme.componentHover : "transparent"
                        StyledText {
                            id: clearTxt
                            anchors.centerIn: parent
                            text: "Clear all"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Theme.textDim
                        }
                        MouseArea {
                            id: clearMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Notifs.clearAll()
                        }
                    }
                    IconButton {
                        icon: "settings"
                        iconSize: 18
                        tooltip: "Notification settings"
                        onClicked: { Popups.close(); SettingsState.openPage("notifications", ""); }
                    }
                }

                // ---- Do not disturb ----
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: Theme.radiusS
                    color: dndMouse.containsMouse ? Theme.componentHover : Theme.component
                    MouseArea {
                        id: dndMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Notifs.toggleDnd()
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10
                        Icon {
                            icon: "do_not_disturb_on"
                            filled: Notifs.effectiveDnd
                            size: 19
                            color: Notifs.effectiveDnd ? Theme.accentInk : Theme.textDim
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText { Layout.fillWidth: true; text: "Do not disturb" }
                            StyledText {
                                visible: Notifs.smartDndActive && !Notifs.dnd
                                Layout.fillWidth: true
                                text: "Auto: " + Notifs.smartDndReason
                                font.pixelSize: 12
                                color: Theme.textFaint
                                elide: Text.ElideRight
                            }
                        }
                        Toggle { checked: Notifs.dnd; onToggled: Notifs.toggleDnd() }
                    }
                }

                StyledText {
                    visible: !Notifs.running
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Theme.warning
                    text: "The notification server is off (HCS_NO_NOTIFY=1)."
                }

                StyledText {
                    visible: Notifs.history.length === 0
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    Layout.bottomMargin: 14
                    horizontalAlignment: Text.AlignHCenter
                    text: "No notifications"
                    font.pixelSize: 13
                    color: Theme.textFaint
                }

                // ---- app groups ----
                Flickable {
                    visible: Notifs.history.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(groupsCol.implicitHeight, 560)
                    clip: true
                    contentWidth: width
                    contentHeight: groupsCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: groupsCol
                        width: parent.width
                        spacing: 8

                        Repeater {
                            model: notifContent.groupedHistory

                            delegate: Rectangle {
                                id: grp
                                required property var modelData
                                readonly property bool isStack: modelData.items.length > 1
                                readonly property bool expanded: !isStack || notifContent.isExpanded(modelData.key)
                                readonly property Notification latest: modelData.items[0]
                                readonly property string appIcon: Notifs.appIconSource(latest)

                                Layout.fillWidth: true
                                implicitHeight: grpCol.implicitHeight
                                radius: Theme.radiusM
                                color: Theme.component
                                clip: true

                                ColumnLayout {
                                    id: grpCol
                                    width: parent.width
                                    spacing: 0

                                    // Group header: app icon, name, count, collapse / clear.
                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        MouseArea {
                                            id: hdrMouse
                                            anchors.fill: parent
                                            enabled: grp.isStack
                                            hoverEnabled: true
                                            cursorShape: grp.isStack ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: notifContent.toggleGroup(grp.modelData.key)
                                        }
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 6
                                            spacing: 8
                                            Item {
                                                implicitWidth: 20
                                                implicitHeight: 20
                                                Image {
                                                    id: grpIcon
                                                    anchors.fill: parent
                                                    visible: grp.appIcon !== "" && status === Image.Ready
                                                    source: grp.appIcon
                                                    sourceSize.width: 40
                                                    sourceSize.height: 40
                                                    asynchronous: true
                                                }
                                                Rectangle {
                                                    anchors.fill: parent
                                                    visible: !grpIcon.visible
                                                    radius: 6
                                                    color: Theme.componentHover
                                                    Icon { anchors.centerIn: parent; icon: "notifications"; filled: true; size: 14; color: Theme.textDim }
                                                }
                                            }
                                            StyledText {
                                                text: grp.modelData.appName
                                                font.pixelSize: 13
                                                font.weight: Font.Medium
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: 220
                                            }
                                            StyledText {
                                                visible: grp.isStack
                                                text: String(grp.modelData.items.length)
                                                font.pixelSize: 12
                                                font.features: { "tnum": 1 }
                                                color: Theme.textFaint
                                            }
                                            Item { Layout.fillWidth: true }
                                            Icon {
                                                visible: grp.isStack
                                                icon: grp.expanded ? "expand_less" : "expand_more"
                                                size: 18
                                                color: Theme.textFaint
                                            }
                                            IconButton {
                                                icon: "close"
                                                iconSize: 16
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                tooltip: grp.isStack ? "Clear group" : "Dismiss"
                                                onClicked: Notifs.dismissGroup(grp.modelData.key)
                                            }
                                        }
                                    }

                                    Repeater {
                                        model: grp.expanded ? grp.modelData.items : [grp.latest]
                                        delegate: NotificationCard {
                                            required property Notification modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            grouped: true
                                            firstInGroup: index === 0
                                            notification: modelData
                                        }
                                    }

                                    StyledText {
                                        visible: grp.isStack && !grp.expanded
                                        Layout.leftMargin: 12
                                        Layout.bottomMargin: 10
                                        text: "+" + (grp.modelData.items.length - 1) + " more"
                                        font.pixelSize: 12
                                        color: Theme.textFaint
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
