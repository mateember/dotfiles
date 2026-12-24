import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import qs
import qs.modules
import qs.services

// Top panel for one screen: a floating translucent pill over Hyprland's layer blur,
// with three zones (left / center / right) and hairlines between module groups.
// Modules, their visibility and their order come from services/BarConfig.qml.
PanelWindow {
    id: root

    required property ShellScreen modelData
    screen: modelData

    anchors {
        top: true
        left: true
        right: true
    }
    margins {
        top: Theme.panelMargin
        left: Theme.panelMargin
        right: Theme.panelMargin
    }
    implicitHeight: Theme.barHeight
    color: "transparent"

    WlrLayershell.namespace: "hcs-bar"
    WlrLayershell.layer: WlrLayer.Top

    // Caffeine: the inhibitor needs a visible surface, so every bar carries one.
    IdleInhibitor {
        window: root
        enabled: Idle.caffeine
    }

    Rectangle {
        id: background
        anchors.fill: parent
        radius: Math.min(Theme.barRadius, height / 2)
        color: Theme.barBg
        border.width: Theme.barBorderWidth
        border.color: Theme.panelBorder
    }

    Component { id: compWorkspaces; Workspaces { screen: root.screen } }
    Component { id: compClipboard; ClipboardModule {} }
    Component { id: compNightLight; NightLightModule {} }
    Component { id: compCaffeine; Caffeine {} }
    Component { id: compStats; Stats {} }
    Component { id: compWeather; WeatherModule {} }
    Component { id: compClock; Clock {} }
    Component { id: compRecorder; RecorderIndicator {} }
    Component { id: compPrivacy; PrivacyIndicator {} }
    Component { id: compStorage; StorageModule {} }
    Component { id: compBackground; BackgroundModule {} }
    Component { id: compTray; Tray {} }
    Component { id: compDisplay; Display {} }
    Component { id: compLayout; TilingLayout {} }
    Component { id: compMedia; MediaModule {} }
    Component { id: compVolume; Volume {} }
    Component { id: compPods; PodsModule {} }
    Component { id: compBluetooth; BluetoothModule {} }
    Component { id: compNetwork; NetworkModule {} }
    Component { id: compBattery; BatteryModule {} }
    Component { id: compNotifications; NotificationsButton {} }
    Component { id: compQuickSettings; QuickSettingsButton {} }
    Component { id: compPower; PowerButton {} }

    function moduleComponent(id: string): Component {
        switch (id) {
            case "workspaces": return compWorkspaces;
            case "clipboard": return compClipboard;
            case "nightlight": return compNightLight;
            case "caffeine": return compCaffeine;
            case "stats": return compStats;
            case "weather": return compWeather;
            case "clock": return compClock;
            case "recorder": return compRecorder;
            case "privacy": return compPrivacy;
            case "storage": return compStorage;
            case "background": return compBackground;
            case "tray": return compTray;
            case "display": return compDisplay;
            case "layout": return compLayout;
            case "media": return compMedia;
            case "volume": return compVolume;
            case "pods": return compPods;
            case "bluetooth": return compBluetooth;
            case "network": return compNetwork;
            case "battery": return compBattery;
            case "notifications": return compNotifications;
            case "quicksettings": return compQuickSettings;
            case "power": return compPower;
            default: return null;
        }
    }

    function moduleAvailable(id: string): bool {
        if (id === "nightlight") return NightLight.available;
        if (id === "tray") return SystemTray.items.values.some(item => (item?.id ?? "") !== "superwhisper-pods");
        if (id === "pods") return Pods.connected;
        if (id === "bluetooth") return Bt.available;
        if (id === "battery") return Battery.available;
        return true;
    }

    function moduleHasPopup(id: string): bool {
        return id !== "workspaces" && id !== "tray" && id !== "recorder"
            && id !== "quicksettings" && id !== "power";
    }

    // Modules of one group sit together; a hairline separates neighbouring groups.
    function moduleGroup(id: string): int {
        if (id === "workspaces") return 0;
        if (id === "stats") return 2;
        return 1;
    }

    component BarSection: Repeater {
        id: section
        delegate: Loader {
            id: slot
            required property string modelData
            required property int index
            readonly property bool sepBefore: index > 0
                && root.moduleGroup(section.model[index - 1]) !== root.moduleGroup(modelData)
            Layout.leftMargin: sepBefore ? 13 : 0
            readonly property bool barIcons: true
            readonly property bool barShown: (BarConfig.enabledMap[modelData] ?? true) && root.moduleAvailable(modelData)
            readonly property bool popupTargeted: Popups.current !== ""
                && Popups.barIdFor(Popups.current) === modelData
                && Popups.current.endsWith("@" + (root.screen?.name ?? ""))
            visible: barShown
            active: barShown || (root.moduleHasPopup(modelData) && popupTargeted)
            sourceComponent: root.moduleComponent(modelData)

            Rectangle {
                visible: slot.sepBefore
                x: -7
                y: Math.round((slot.height - height) / 2)
                width: 1
                height: 16
                color: Theme.panelBorder
            }
        }
    }

    // ---- left ----
    RowLayout {
        id: left
        readonly property bool barIcons: true   // icons inside use Theme.barIconSize
        anchors {
            left: parent.left
            leftMargin: 6
            verticalCenter: parent.verticalCenter
        }
        spacing: 2

        BarSection { model: BarConfig.leftIds }
    }

    // ---- center ----
    RowLayout {
        id: center
        readonly property bool barIcons: true   // icons inside use Theme.barIconSize
        anchors.centerIn: parent
        spacing: 2

        BarSection { model: BarConfig.centerIds }
    }

    // ---- right ----
    RowLayout {
        id: right
        readonly property bool barIcons: true   // icons inside use Theme.barIconSize
        anchors {
            right: parent.right
            rightMargin: 6
            verticalCenter: parent.verticalCenter
        }
        spacing: 2

        BarSection { model: BarConfig.rightIds }
    }
}
