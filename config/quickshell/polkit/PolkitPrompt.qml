import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs
import qs.components

// Polkit authentication agent (password prompts for pkexec, mounting, system settings, ...).
// Registers for this Hyprland session only, so it doesn't fight agents of other sessions.
Scope {
    id: root

    PolkitAgent {
        id: agent
    }

    LazyLoader {
        active: agent.isActive && agent.flow !== null

        PanelWindow {
            id: win

            readonly property AuthFlow flow: agent.flow
            property bool busy: false

            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: Qt.rgba(0.024, 0.027, 0.04, 0.45)

            WlrLayershell.namespace: "hcs-polkit"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            function cancel() {
                password.clearFocus();
                if (flow) flow.cancelAuthenticationRequest();
            }

            Shortcut {
                sequences: ["Escape"]
                onActivated: win.cancel()
            }

            function submit() {
                if (!flow || !flow.isResponseRequired) return;
                busy = true;
                flow.submit(password.text);
                password.text = "";
            }

            Connections {
                target: win.flow
                function onAuthenticationFailed() { win.busy = false; shake.restart(); password.focusInput(); }
                function onIsResponseRequiredChanged() { if (win.flow?.isResponseRequired) { win.busy = false; password.focusInput(); } }
            }

            property bool reveal: false
            property bool detailsOpen: false
            readonly property string userName: {
                const id = win.flow?.selectedIdentity;
                return String(id?.displayName || id?.name || "");
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: 400
                height: col.implicitHeight + 44
                radius: Theme.radiusL
                color: Theme.popupBg
                border.color: Theme.popupBorder
                border.width: Theme.popupBorderWidth

                SequentialAnimation {
                    id: shake
                    loops: 2
                    NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: -10; duration: 50 }
                    NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: 10; duration: 100 }
                    NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: 0; duration: 50 }
                }

                ColumnLayout {
                    id: col
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 14

                    Rectangle {
                        implicitWidth: 40
                        implicitHeight: 40
                        radius: 12
                        color: Theme.accentSoft
                        Icon { anchors.centerIn: parent; icon: "shield_lock"; size: 22; filled: true; color: Theme.accentInk }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: "Authentication required"
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.topMargin: -6
                        text: win.flow?.message ?? ""
                        wrapMode: Text.Wrap
                        font.pixelSize: 13
                        color: Theme.textDim
                    }

                    // The account being authenticated.
                    RowLayout {
                        visible: win.userName !== ""
                        spacing: 10
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 28
                            radius: 14
                            color: Theme.accentSoft
                            StyledText {
                                anchors.centerIn: parent
                                text: win.userName.charAt(0).toUpperCase()
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.accentInk
                            }
                        }
                        StyledText { text: win.userName; font.pixelSize: 13 }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: win.flow?.supplementaryMessage ?? ""
                        wrapMode: Text.Wrap
                        font.pixelSize: 12
                        color: (win.flow?.supplementaryIsError ?? false) ? Theme.destructive : Theme.textFaint
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: win.flow?.failed ?? false
                        text: "Wrong password, try again."
                        color: Theme.destructive
                        font.pixelSize: 12
                    }

                    TextField {
                        id: password
                        Layout.fillWidth: true
                        implicitHeight: 44
                        radius: 22
                        border.color: Theme.accentLine
                        input.anchors.leftMargin: 16
                        input.anchors.rightMargin: 44
                        enabled: !win.busy
                        placeholder: (win.flow?.inputPrompt || "Password").replace(/:\s*$/, "")
                        echoMode: (win.reveal || (win.flow?.responseVisible ?? false)) ? TextInput.Normal : TextInput.Password
                        onAccepted: win.submit()
                        input.Keys.onEscapePressed: win.cancel()
                        Component.onCompleted: focusInput()

                        IconButton {
                            visible: !(win.flow?.responseVisible ?? false)
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            icon: win.reveal ? "visibility_off" : "visibility"
                            iconSize: 18
                            tooltip: win.reveal ? "Hide password" : "Show password"
                            onClicked: { win.reveal = !win.reveal; password.focusInput(); }
                        }
                    }

                    // Details: the polkit action id.
                    ColumnLayout {
                        visible: (win.flow?.actionId ?? "") !== ""
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            spacing: 4
                            Icon { icon: win.detailsOpen ? "expand_more" : "chevron_right"; size: 18; color: Theme.textFaint }
                            StyledText { text: "Details"; font.pixelSize: 13; color: Theme.textFaint }
                            TapHandler { onTapped: win.detailsOpen = !win.detailsOpen }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                        StyledText {
                            visible: win.detailsOpen
                            Layout.fillWidth: true
                            Layout.leftMargin: 22
                            text: win.flow?.actionId ?? ""
                            font.family: Theme.monoFamily
                            font.pixelSize: 12
                            color: Theme.textDim
                            wrapMode: Text.WrapAnywhere
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 20
                            color: cancelMouse.containsMouse ? Theme.componentHover : Theme.component
                            border.width: 1
                            border.color: Theme.alpha(Theme.text, 0.06)
                            StyledText { anchors.centerIn: parent; text: "Cancel"; font.weight: Font.Medium }
                            MouseArea {
                                id: cancelMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.cancel()
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 20
                            color: okMouse.containsMouse ? Theme.accentHover : Theme.accent
                            opacity: win.busy ? 0.6 : 1
                            StyledText { anchors.centerIn: parent; text: win.busy ? "Checking…" : "Authenticate"; color: Theme.fgOnAccent; font.weight: Font.Medium }
                            MouseArea {
                                id: okMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.submit()
                            }
                        }
                    }
                }
            }
        }
    }
}
