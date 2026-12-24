import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.components
import qs.services

// Full-screen power menu over the dimmed, blurred desktop: five 84px tiles.
// Log out / Restart / Shut down need a second press, or press and hold.
// Keys: ←/→ (h/l, Tab) move, Enter/Space run, Esc/q close. Clicking the backdrop closes.
// Lock goes through loginctl so hypridle's lock_cmd triggers the Quickshell lock screen.
Scope {
    id: root

    property real shown: PowerMenu.open ? 1 : 0
    Behavior on shown { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

    property int selected: 0
    property string armed: ""          // id of an action waiting for its second press
    property string uptimeText: ""

    readonly property var actions: [
        { id: "lock", icon: "lock", text: "Lock", command: ["loginctl", "lock-session"], confirm: false },
        { id: "suspend", icon: "bedtime", text: "Suspend", command: ["systemctl", "suspend"], confirm: false },
        { id: "logout", icon: "logout", text: "Log out", command: [], confirm: true },
        { id: "reboot", icon: "restart_alt", text: "Restart", command: ["systemctl", "reboot"], confirm: true },
        { id: "poweroff", icon: "power_settings_new", text: "Shut down", command: ["systemctl", "poweroff"], confirm: true }
    ]

    Connections {
        target: PowerMenu
        function onOpenChanged() {
            root.armed = "";
            root.selected = 0;
            if (PowerMenu.open) uptimeFile.reload();
        }
    }

    function execute(action) {
        PowerMenu.close();
        if (action.id === "logout") Hypr.exit();
        else Quickshell.execDetached(action.command);
    }

    function press(action) {
        if (action.confirm && root.armed !== action.id) {
            root.armed = action.id;
            armReset.restart();
            return;
        }
        root.execute(action);
    }

    function move(delta: int) {
        const n = root.actions.length;
        root.selected = (root.selected + delta + n) % n;
        root.armed = "";
    }

    Timer {
        id: armReset
        interval: 4000
        onTriggered: root.armed = ""
    }

    FileView {
        id: uptimeFile
        path: "/proc/uptime"
        onLoaded: {
            const secs = Math.floor(Number(String(text()).split(" ")[0]) || 0);
            const d = Math.floor(secs / 86400), h = Math.floor(secs % 86400 / 3600), m = Math.floor(secs % 3600 / 60);
            const up = d > 0 ? `${d} d ${h} h` : h > 0 ? `${h} h ${m} min` : `${m} min`;
            const wins = Hyprland.toplevels.values.length;
            root.uptimeText = `Up ${up}` + (wins > 0 ? `, ${wins} window${wins === 1 ? "" : "s"} open` : "");
        }
    }

    LazyLoader {
        active: PowerMenu.open || root.shown > 0

        PanelWindow {
            id: win
            screen: Quickshell.screens.find(s => s.name === PowerMenu.targetScreen) ?? Quickshell.screens[0] ?? null
            visible: true
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            WlrLayershell.namespace: "hcs-power"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: PowerMenu.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Rectangle {
                id: backdrop
                anchors.fill: parent
                color: Qt.rgba(0.04, 0.045, 0.06, 0.62)
                opacity: root.shown
                focus: true
                Component.onCompleted: forceActiveFocus()

                MouseArea {
                    anchors.fill: parent
                    onClicked: PowerMenu.close()
                }

                Keys.onPressed: e => {
                    switch (e.key) {
                    case Qt.Key_Left: case Qt.Key_H: case Qt.Key_Backtab:
                        root.move(-1); break;
                    case Qt.Key_Right: case Qt.Key_L: case Qt.Key_Tab:
                        root.move(1); break;
                    case Qt.Key_Home:
                        root.selected = 0; root.armed = ""; break;
                    case Qt.Key_End:
                        root.selected = root.actions.length - 1; root.armed = ""; break;
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                        root.press(root.actions[root.selected]); break;
                    case Qt.Key_Escape: case Qt.Key_Q:
                        if (root.armed !== "") root.armed = "";
                        else PowerMenu.close();
                        break;
                    default:
                        return;
                    }
                    e.accepted = true;
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 28
                    scale: 0.97 + 0.03 * root.shown

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.uptimeText
                        font.pixelSize: 14
                        color: Theme.textFaint
                    }

                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 18

                        Repeater {
                            model: root.actions
                            delegate: Item {
                                id: tile
                                required property var modelData
                                required property int index
                                readonly property bool isSelected: root.selected === index
                                readonly property bool isArmed: root.armed === modelData.id
                                property real hold: 0
                                // Ignore the first 15 % so a normal click does not flash the ring.
                                readonly property bool showHold: hold > 0.15
                                width: 108
                                height: col.implicitHeight

                                NumberAnimation {
                                    id: holdAnim
                                    target: tile
                                    property: "hold"
                                    from: 0
                                    to: 1
                                    duration: 850
                                    onFinished: if (tile.hold >= 1) root.execute(tile.modelData)
                                }

                                Column {
                                    id: col
                                    width: parent.width
                                    spacing: 10

                                    Item {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 84
                                        height: 84

                                        // Focus ring: 2px accent outline, 3px outside the tile.
                                        Rectangle {
                                            visible: tile.isSelected && !tile.isArmed && !tile.showHold
                                            anchors.fill: parent
                                            anchors.margins: -5
                                            radius: 31
                                            color: "transparent"
                                            border.width: 2
                                            border.color: Theme.accent
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 26
                                            color: tile.isArmed || tile.showHold ? Theme.alpha(Theme.destructive, 0.16)
                                                 : tile.isSelected || tileMouse.containsMouse ? Theme.alpha(Theme.text, 0.16)
                                                 : Theme.alpha(Theme.text, 0.08)
                                            border.width: 1
                                            border.color: tile.isArmed || tile.showHold ? Theme.alpha(Theme.destructive, 0.40) : Theme.alpha(Theme.text, 0.10)
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                            Icon {
                                                anchors.centerIn: parent
                                                icon: tile.modelData.icon
                                                size: 30
                                                color: tile.isArmed || tile.showHold ? Theme.destructive : Theme.text
                                            }
                                        }

                                        // Hold progress ring around the tile.
                                        Canvas {
                                            id: ring
                                            visible: tile.showHold
                                            anchors.fill: parent
                                            anchors.margins: -5
                                            readonly property real progress: (tile.hold - 0.15) / 0.85
                                            onProgressChanged: requestPaint()
                                            onPaint: {
                                                const ctx = getContext("2d");
                                                ctx.reset();
                                                const lw = 2.5, r = 30, x = lw / 2, y = lw / 2;
                                                const w = width - lw, h = height - lw;
                                                const sx = w - 2 * r, sy = h - 2 * r, arc = Math.PI * r / 2;
                                                // Clockwise from top center: half top, arc, right, arc, bottom, arc, left, arc, half top.
                                                const segs = [
                                                    ["l", sx / 2, x + w / 2, y, x + w - r, y],
                                                    ["a", arc, x + w - r, y + r, -Math.PI / 2, 0],
                                                    ["l", sy, x + w, y + r, x + w, y + h - r],
                                                    ["a", arc, x + w - r, y + h - r, 0, Math.PI / 2],
                                                    ["l", sx, x + w - r, y + h, x + r, y + h],
                                                    ["a", arc, x + r, y + h - r, Math.PI / 2, Math.PI],
                                                    ["l", sy, x, y + h - r, x, y + r],
                                                    ["a", arc, x + r, y + r, Math.PI, 1.5 * Math.PI],
                                                    ["l", sx / 2, x + r, y, x + w / 2, y]
                                                ];
                                                const total = segs.reduce((t, s) => t + s[1], 0);
                                                let left = total * Math.max(0, Math.min(1, progress));
                                                ctx.strokeStyle = Theme.destructive;
                                                ctx.lineWidth = lw;
                                                ctx.lineCap = "round";
                                                ctx.beginPath();
                                                ctx.moveTo(x + w / 2, y);
                                                for (const s of segs) {
                                                    if (left <= 0) break;
                                                    const f = Math.min(1, left / s[1]);
                                                    if (s[0] === "l") ctx.lineTo(s[2] + (s[4] - s[2]) * f, s[3] + (s[5] - s[3]) * f);
                                                    else ctx.arc(s[2], s[3], r, s[4], s[4] + (s[5] - s[4]) * f, false);
                                                    left -= s[1];
                                                }
                                                ctx.stroke();
                                            }
                                        }

                                        MouseArea {
                                            id: tileMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onEntered: if (root.selected !== tile.index) { root.selected = tile.index; if (!tile.isArmed) root.armed = ""; }
                                            onPressed: if (tile.modelData.confirm) holdAnim.restart()
                                            onReleased: {
                                                const held = tile.hold;
                                                holdAnim.stop();
                                                tile.hold = 0;
                                                if (held < 1 && containsMouse) root.press(tile.modelData);
                                            }
                                            onCanceled: { holdAnim.stop(); tile.hold = 0; }
                                        }
                                    }

                                    StyledText {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        text: tile.showHold ? "Hold…" : tile.isArmed ? "Press again" : tile.modelData.text
                                        font.pixelSize: 14
                                        color: tile.isArmed || tile.showHold ? Theme.destructive
                                             : tile.isSelected ? Theme.text : Theme.textDim
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: "Hold Log out, Restart or Shut down, or press it twice"
                        font.pixelSize: 13
                        color: Theme.textFaint
                    }
                }
            }
        }
    }
}
