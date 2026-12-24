import QtQuick
import qs
import qs.components
import qs.services

// Opens the full-screen power menu (bar/PowerOverlay.qml).
BarButton {
    id: root

    active: PowerMenu.open
    tooltip: "Power Menu"
    tooltipSubtext: "Lock, Suspend, Log out, Restart, Shut down · SUPER+CTRL+L"
    onClicked: PowerMenu.toggle()

    Icon { icon: "power_settings_new" }
}
