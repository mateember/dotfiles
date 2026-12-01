import QtQuick
import QtQuick.Layouts
import qs
import qs.services

// Inline Bluetooth pairing confirmation, passkey/PIN entry, and display-code card
// shared between the bar Bluetooth popup and HCS Settings → Bluetooth.
Rectangle {
    id: root

    readonly property var prompt: Bt.pairingPrompt
    readonly property string kind: prompt ? (prompt.kind || "") : ""
    readonly property bool needsInput: kind === "passkey" || kind === "pin"
    readonly property bool isDisplayOnly: kind === "display_passkey" || kind === "display_pin"

    visible: prompt !== null
    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.spaceXs
    radius: Theme.radiusS
    color: Theme.alpha(Theme.accent, 0.14)
    border.width: 1
    border.color: Theme.alpha(Theme.accent, 0.45)

    function formattedCode(code: string): string {
        const s = (code || "").trim();
        return s.length === 6 ? (s.slice(0, 3) + " " + s.slice(3)) : s;
    }

    function submitInput() {
        const val = codeInput.text.trim();
        if (val === "") return;
        codeInput.text = "";
        Bt.respondPrompt(true, val);
    }

    onVisibleChanged: {
        if (visible && needsInput) {
            codeInput.text = "";
            Qt.callLater(() => codeInput.focusInput());
        } else if (!visible) {
            codeInput.clearFocus();
            codeInput.text = "";
        }
    }

    ColumnLayout {
        id: col
        anchors {
            fill: parent
            margins: Theme.spaceXs
        }
        spacing: Theme.spaceXxs

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXxs

            Icon {
                icon: root.kind === "service" ? "verified_user" : "bluetooth_searching"
                size: 18
                color: Theme.accent
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    const dev = root.prompt ? (root.prompt.deviceName || "Bluetooth device") : "";
                    switch (root.kind) {
                        case "confirm":         return `Pair with ${dev}?`;
                        case "authorize":       return `Allow ${dev} to pair?`;
                        case "service":         return `Authorize ${dev}?`;
                        case "passkey":         return `Enter passkey for ${dev}`;
                        case "pin":             return `Enter PIN for ${dev}`;
                        case "display_passkey": return `Type passkey on ${dev}`;
                        case "display_pin":     return `Type PIN on ${dev}`;
                        default:                return `Pairing ${dev}`;
                    }
                }
                font.weight: Font.DemiBold
                color: Theme.textStrong
                wrapMode: Text.WordWrap
            }
        }

        StyledText {
            visible: root.kind === "confirm" || root.isDisplayOnly || root.kind === "service"
            Layout.fillWidth: true
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.textDim
            wrapMode: Text.WordWrap
            text: {
                if (root.kind === "confirm") return "Check that this code matches the other device:";
                if (root.isDisplayOnly) return "Enter this code on the device and press Enter:";
                if (root.kind === "service") return "Service UUID: " + (root.prompt?.service ?? "");
                return "";
            }
        }

        // Large monospace passkey / PIN display
        Rectangle {
            visible: (root.prompt?.passkey ?? "") !== ""
            Layout.fillWidth: true
            implicitHeight: 40
            radius: Theme.radiusXs
            color: Theme.component

            StyledText {
                anchors.centerIn: parent
                text: root.formattedCode(root.prompt?.passkey ?? "")
                font.family: Theme.monoFamily
                font.pixelSize: Theme.fontSizeTitle
                font.weight: Font.Bold
                color: Theme.textStrong
            }
        }

        // Passkey / PIN entry field
        TextField {
            id: codeInput
            visible: root.needsInput
            Layout.fillWidth: true
            placeholder: root.kind === "passkey" ? "6-digit passkey" : "PIN code"
            onAccepted: root.submitInput()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXxs

            Item { Layout.fillWidth: true }

            // Reject / Cancel button
            Rectangle {
                implicitHeight: 32
                implicitWidth: rejectLbl.implicitWidth + 24
                radius: Theme.radiusS
                color: rejectMouse.pressed ? Theme.componentPressed
                     : rejectMouse.containsMouse ? Theme.componentHover
                     : Theme.component
                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                StyledText {
                    id: rejectLbl
                    anchors.centerIn: parent
                    text: root.isDisplayOnly || root.needsInput ? "Cancel" : "Reject"
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.text
                }

                MouseArea {
                    id: rejectMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Bt.respondPrompt(false, "")
                }
            }

            // Confirm / Pair button (hidden on display-only keyboard prompts)
            Rectangle {
                visible: !root.isDisplayOnly
                readonly property bool canConfirm: !root.needsInput || codeInput.text.trim() !== ""
                implicitHeight: 32
                implicitWidth: confirmLbl.implicitWidth + 24
                radius: Theme.radiusS
                opacity: canConfirm ? 1.0 : 0.45
                color: confirmMouse.pressed && canConfirm ? Theme.accentPressed
                     : confirmMouse.containsMouse && canConfirm ? Theme.accentHover
                     : Theme.accent
                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                StyledText {
                    id: confirmLbl
                    anchors.centerIn: parent
                    text: root.kind === "service" ? "Allow"
                        : root.kind === "confirm" ? "Confirm"
                        : "Pair"
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: Theme.fgOnAccent
                }

                MouseArea {
                    id: confirmMouse
                    anchors.fill: parent
                    enabled: parent.canConfirm
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.needsInput ? root.submitInput() : Bt.respondPrompt(true, "")
                }
            }
        }
    }
}
