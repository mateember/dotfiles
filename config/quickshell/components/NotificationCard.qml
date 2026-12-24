import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Widgets
import qs
import qs.services

// One notification: avatar, app + time, summary, body, action pills, inline reply.
// - toast: a standalone glass card (top-center pop-up) with a close button and an
//   optional countdown line;
// - grouped: a row inside an app group in the notification center (the group header
//   shows the app), with a top hairline and swipe-to-dismiss.
Rectangle {
    id: root

    required property Notification notification
    property bool toast: false
    property real progress: 1.0          // 1.0 -> 0.0 countdown bar (used when toast === true)
    property bool showProgress: false
    property bool grouped: false
    property bool firstInGroup: false
    property bool replying: false
    readonly property bool hovered: hover.hovered
    readonly property bool critical: notification.urgency === NotificationUrgency.Critical

    // Sanitize notification body to the safe Freedesktop markup subset (b, i, u, br, http(s)/mailto links).
    // Strips <img> (prevents remote tracking / local file reads) and escapes any other tags.
    function sanitizeBody(raw: string): string {
        const s = String(raw ?? "").replace(/[\uE000\uE001]/g, "");
        if (!s) return "";
        const saved = [];
        let out = s.replace(/<\/?[a-zA-Z][^>]*>/g, tag => {
            if (/^<\/?(b|i|u)\s*>$/i.test(tag)) {
                saved.push(tag.replace(/\s+/g, "").toLowerCase());
                return "\uE000" + (saved.length - 1) + "\uE001";
            }
            if (/^<br\s*\/?>$/i.test(tag)) {
                saved.push("<br/>");
                return "\uE000" + (saved.length - 1) + "\uE001";
            }
            if (/^<\/a\s*>$/i.test(tag)) {
                saved.push("</a>");
                return "\uE000" + (saved.length - 1) + "\uE001";
            }
            const am = tag.match(/^<a\s[^>]*href\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>$/i);
            if (am) {
                const href = (am[1] ?? am[2] ?? "").trim();
                if (/^(https?:\/\/|mailto:)/i.test(href) && !/[<>"'\s]/.test(href)) {
                    saved.push('<a href="' + href.replace(/&(?!amp;)/g, "&amp;") + '">');
                    return "\uE000" + (saved.length - 1) + "\uE001";
                }
                return "";
            }
            if (/^<img\b/i.test(tag)) return "";
            return tag;
        });
        out = out.replace(/</g, "&lt;").replace(/>/g, "&gt;");
        return out.replace(/\uE000(\d+)\uE001/g, (_, idx) => saved[Number(idx)] ?? "");
    }

    // In a group the header already shows the app icon, so rows only show a real image.
    readonly property string imageSource: root.grouped
        ? ((root.notification.image && !/^https?:\/\//i.test(root.notification.image)) ? root.notification.image : "")
        : Notifs.iconSource(root.notification)
    readonly property bool showAvatar: root.toast || imgProbe.status === Image.Ready

    implicitHeight: layout.implicitHeight + (root.toast ? 24 : 20) + (showProgress ? 2 : 0)
    radius: root.toast ? Theme.radiusPopup : 0
    color: root.toast ? Theme.notificationsBg
         : hover.hovered ? Theme.alpha(Theme.text, 0.04) : "transparent"
    border.width: root.toast ? Theme.popupBorderWidth : 0
    border.color: root.critical ? Theme.destructive : Theme.popupBorder
    clip: true

    HoverHandler { id: hover }

    // Hairline between rows of one group.
    Rectangle {
        visible: root.grouped && !root.firstInGroup
        anchors.top: parent.top
        width: parent.width
        height: 1
        color: Theme.alpha(Theme.text, 0.06)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: e => {
            if (e.button === Qt.MiddleButton) Notifs.dismiss(root.notification);
            else if (!root.replying) Notifs.activate(root.notification);
        }
    }

    // Swipe to dismiss inside the notification center (toasts handle this in Toasts.qml).
    transform: Translate { id: swipe; x: 0 }
    DragHandler {
        id: swipeDrag
        enabled: root.grouped
        target: null
        yAxis.enabled: false
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onTranslationChanged: if (active) {
            swipe.x = translation.x;
            root.opacity = Math.max(0.2, 1 - Math.abs(translation.x) / (root.width * 0.8));
        }
        onActiveChanged: if (!active) {
            if (Math.abs(swipe.x) > 96) {
                swipeOut.to = swipe.x >= 0 ? root.width : -root.width;
                swipeOut.start();
            } else {
                swipeBack.start();
            }
        }
    }
    ParallelAnimation {
        id: swipeBack
        NumberAnimation { target: swipe; property: "x"; to: 0; duration: 160; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "opacity"; to: 1; duration: 160 }
    }
    SequentialAnimation {
        id: swipeOut
        property alias to: outX.to
        ParallelAnimation {
            NumberAnimation { id: outX; target: swipe; property: "x"; duration: 140; easing.type: Easing.InCubic }
            NumberAnimation { target: root; property: "opacity"; to: 0; duration: 140 }
        }
        ScriptAction { script: Notifs.dismiss(root.notification) }
    }

    Image {
        id: imgProbe
        visible: false
        source: root.imageSource
        asynchronous: true
        sourceSize.width: 72
        sourceSize.height: 72
    }

    RowLayout {
        id: layout
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: root.toast ? 12 : 10
            leftMargin: root.toast ? 14 : 12
            rightMargin: root.toast ? 8 : 12
        }
        spacing: root.toast ? 12 : 10

        // Avatar: notification image or app icon in a circle.
        Item {
            visible: root.showAvatar
            Layout.alignment: Qt.AlignTop
            implicitWidth: 36
            implicitHeight: 36
            ClippingRectangle {
                anchors.fill: parent
                radius: 18
                color: Theme.componentHover
                Image {
                    id: img
                    anchors.fill: parent
                    source: root.imageSource
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 72
                    sourceSize.height: 72
                }
                Icon {
                    anchors.centerIn: parent
                    visible: img.status !== Image.Ready
                    icon: root.critical ? "warning" : "notifications"
                    filled: true
                    size: 19
                    color: root.critical ? Theme.destructive : Theme.textDim
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            // Toast: "App · time"; grouped: "Summary ... time".
            RowLayout {
                visible: root.toast
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    text: root.notification.appName || "Notification"
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Theme.textDim
                    elide: Text.ElideRight
                    Layout.maximumWidth: 220
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Notifs.timeText(root.notification)
                    font.pixelSize: 12
                    color: Theme.textFaint
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                StyledText {
                    Layout.fillWidth: true
                    text: root.notification.summary
                    font.pixelSize: 14
                    font.weight: root.toast ? Font.DemiBold : Font.Medium
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
                StyledText {
                    visible: root.grouped
                    Layout.alignment: Qt.AlignTop
                    text: Notifs.timeText(root.notification)
                    font.pixelSize: 12
                    color: Theme.textFaint
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.sanitizeBody(root.notification.body)
                font.pixelSize: 13
                color: Theme.textDim
                wrapMode: Text.Wrap
                maximumLineCount: root.toast ? 4 : 6
                elide: Text.ElideRight
                textFormat: Text.StyledText
                linkColor: Theme.accentInk
                onLinkActivated: link => {
                    if (/^(https?:\/\/|mailto:)/i.test(link)) Qt.openUrlExternally(link);
                }
            }

            // Action pills: Reply (primary) first, then the app's actions.
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 6
                visible: actions.count > 0 || (root.notification.hasInlineReply && !root.replying)

                Rectangle {
                    visible: root.notification.hasInlineReply && !root.replying
                    implicitWidth: replyRow.implicitWidth + 24
                    implicitHeight: 32
                    radius: 16
                    color: replyBtnMouse.containsMouse ? Theme.accentHover : Theme.accent

                    RowLayout {
                        id: replyRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { icon: "reply"; size: 17; color: Theme.fgOnAccent }
                        StyledText {
                            text: "Reply"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Theme.fgOnAccent
                        }
                    }

                    MouseArea {
                        id: replyBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.replying = true;
                            Qt.callLater(() => replyInput.focusInput());
                        }
                    }
                }

                Repeater {
                    id: actions
                    model: root.notification.actions.filter(a => a.identifier !== "default" && a.identifier !== "inline-reply")
                    delegate: Rectangle {
                        required property NotificationAction modelData
                        implicitWidth: label.implicitWidth + 24
                        implicitHeight: 32
                        radius: 16
                        color: actionMouse.containsMouse ? Theme.componentHover : Theme.component
                        border.width: 1
                        border.color: Theme.alpha(Theme.text, 0.06)
                        StyledText {
                            id: label
                            anchors.centerIn: parent
                            text: parent.modelData.text
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Notifs.invokeAction(root.notification, parent.modelData)
                        }
                    }
                }
            }

            // Inline reply (freedesktop `inline-reply`): 36px pill with a round send button.
            TextField {
                id: replyInput
                visible: root.notification.hasInlineReply && root.replying
                Layout.fillWidth: true
                Layout.topMargin: 8
                implicitHeight: 36
                radius: 18
                border.color: Theme.accentLine
                input.anchors.leftMargin: 14
                input.anchors.rightMargin: 40
                placeholder: root.notification.inlineReplyPlaceholder || "Type a reply…"
                onAccepted: root.sendReplyText()
                input.Keys.onEscapePressed: {
                    text = "";
                    root.replying = false;
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "arrow_upward"
                    filled: true
                    highlighted: true
                    enabled: replyInput.text.trim() !== ""
                    implicitWidth: 28
                    implicitHeight: 28
                    iconSize: 17
                    onClicked: root.sendReplyText()
                }
            }
        }

        IconButton {
            visible: root.toast
            Layout.alignment: Qt.AlignTop
            icon: "close"
            iconSize: 18
            implicitWidth: 28
            implicitHeight: 28
            tooltip: "Dismiss"
            onClicked: Notifs.dismiss(root.notification)
        }
    }

    function sendReplyText() {
        const msg = replyInput.text.trim();
        if (msg === "") return;
        replyInput.text = "";
        root.replying = false;
        Notifs.sendReply(root.notification, msg);
    }

    // Auto-dismiss countdown line along the bottom edge of toasts.
    Rectangle {
        visible: root.showProgress
        anchors {
            left: parent.left
            bottom: parent.bottom
            leftMargin: root.radius / 2
        }
        height: 2
        radius: 1
        width: (parent.width - root.radius) * Math.max(0, Math.min(1, root.progress))
        color: root.critical ? Theme.destructive : Theme.alpha(Theme.text, 0.22)
    }
}
