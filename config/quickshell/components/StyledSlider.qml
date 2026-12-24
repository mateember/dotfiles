import QtQuick
import qs

// Slider with two looks:
// - default: thin 4px track, accent fill, round handle (settings, seek bars).
// - level: 28px pill whose near-white fill grows from the left, with `icon` drawn inside
//   (volume, mic, brightness). The whole pill is draggable; with `iconClickable`, a tap on
//   the icon emits iconClicked() (e.g. mute) and a drag starting there still moves the level.
// `value` is display-only (bind it to a service); user input emits moved(newValue).
Item {
    id: root

    property real value: 0
    property real from: 0
    property real to: 1
    property real wheelStep: 0.05
    property bool enabled: true
    property bool level: false
    property string icon: ""
    property bool iconClickable: false
    property bool dimmed: false     // level look only: faded fill (e.g. muted), still interactive
    property color fillColor: Theme.accent         // default look only
    property color handleColor: Theme.accent       // default look only
    readonly property real fraction: Math.max(0, Math.min(1, (value - from) / (to - from)))
    readonly property bool dragging: mouse.pressed

    signal moved(real value)
    signal iconClicked()

    implicitWidth: 200
    implicitHeight: level ? 28 : 20
    opacity: enabled ? 1 : 0.4

    function emitAt(x: real) {
        const f = root.level
            ? (x - height) / Math.max(1, width - height)
            : (x - handle.width / 2) / (width - handle.width);
        root.moved(from + Math.max(0, Math.min(1, f)) * (to - from));
    }

    // ---- default look ----
    Rectangle {
        id: track
        visible: !root.level
        anchors.verticalCenter: parent.verticalCenter
        x: handle.width / 2
        width: parent.width - handle.width
        height: 4
        radius: 2
        color: Theme.componentHover

        Rectangle {
            width: root.fraction * parent.width
            height: parent.height
            radius: parent.radius
            color: root.fillColor
        }
    }

    Rectangle {
        id: handle
        visible: !root.level
        anchors.verticalCenter: parent.verticalCenter
        x: root.fraction * (root.width - width)
        width: 16
        height: 16
        radius: 8
        color: root.handleColor
        border.color: Theme.bg
        border.width: 2
        scale: mouse.pressed ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: Theme.animFast } }
    }

    // ---- level look ----
    Rectangle {
        visible: root.level
        anchors.fill: parent
        radius: height / 2
        color: Theme.alpha(Theme.text, mouse.containsMouse ? 0.11 : 0.08)
        Behavior on color { ColorAnimation { duration: Theme.animFast } }

        Rectangle {
            // Never narrower than the pill's height, so the icon always sits on the fill.
            width: parent.height + root.fraction * (parent.width - parent.height)
            height: parent.height
            radius: height / 2
            color: Theme.levelFill
            opacity: root.dimmed ? 0.45 : 1
            Behavior on width {
                enabled: !mouse.pressed
                NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic }
            }
        }

        // Center the glyph's em box (Material Symbols draw each icon centered in a square em
        // that ends at the baseline) inside the round end of the fill. Centering the line box
        // instead leaves the icon about 1px high.
        Icon {
            id: levelIcon
            visible: root.icon !== ""
            x: Math.round((parent.height - size) / 2)
            y: Math.round((parent.height - size) / 2 - (baselineOffset - size))
            verticalAlignment: Text.AlignTop
            horizontalAlignment: Text.AlignLeft
            icon: root.icon
            filled: true
            size: 17
            color: Theme.onLevelFill
            scale: iconMouseDown && mouse.pressed ? 0.88 : 1
            Behavior on scale { NumberAnimation { duration: Theme.animFast } }
        }
    }

    ScrollStepper {
        id: stepper
        onStepped: dir => root.moved(Math.max(root.from, Math.min(root.to, root.value + dir * root.wheelStep)))
    }

    property bool iconMouseDown: false
    property real _pressX: 0

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.level
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onPressed: e => {
            root._pressX = e.x;
            root.iconMouseDown = root.level && root.iconClickable && e.x < root.height;
            if (!root.iconMouseDown) root.emitAt(e.x);
        }
        onPositionChanged: e => {
            if (!pressed) return;
            if (root.iconMouseDown) {
                if (Math.abs(e.x - root._pressX) < 4) return;
                root.iconMouseDown = false;   // became a drag
            }
            root.emitAt(e.x);
        }
        onReleased: {
            if (root.iconMouseDown && containsMouse) root.iconClicked();
            root.iconMouseDown = false;
        }
        onCanceled: root.iconMouseDown = false
        onWheel: e => stepper.feed(e)
    }
}
