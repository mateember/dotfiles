import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.services
import "components"
import "pages"

// Unified native Quickshell GUI Settings application ("HCS — Settings").
// Designed for laptop use with both keyboard shortcuts (Ctrl+F search, Alt+Left/Right history,
// Ctrl+Tab page stepping, Escape back/close) and touch ergonomics (44-52px hit targets,
// smooth Flickable scrolling, and an adaptive collapsible drawer on narrow windows).
Scope {
    id: scopeRoot

    LazyLoader {
        id: winLoader
        active: SettingsState.open

        FloatingWindow {
            id: win

            title: "HCS — Settings"
            visible: SettingsState.open && !ThemeConfig.pickingColor
            color: "transparent"
            implicitWidth: 1060
            implicitHeight: 740
            minimumSize: Qt.size(640, 480)

            readonly property bool compactMode: width < 820
            property bool drawerOpen: false
            property int searchCursor: 0

            onVisibleChanged: {
                if (!visible && SettingsState.open && !ThemeConfig.pickingColor) {
                    SettingsState.close();
                }
            }

            onCompactModeChanged: if (!compactMode) drawerOpen = false

            readonly property var filteredPages: {
                const q = SettingsState.searchQuery.trim().toLowerCase();
                if (!q) return SettingsState.pages;
                return SettingsState.pages.filter(p => {
                    if (p.title.toLowerCase().includes(q)) return true;
                    if (p.subtitle.toLowerCase().includes(q)) return true;
                    if (p.id.toLowerCase().includes(q)) return true;
                    if (Array.isArray(p.keywords) && p.keywords.some(k => k.toLowerCase().includes(q))) return true;
                    return false;
                });
            }

            function groupedSidebarItems(): var {
                const q = SettingsState.searchQuery.trim();
                const list = win.filteredPages;
                if (q !== "") {
                    return list.map(p => ({ kind: "page", page: p }));
                }
                const out = [];
                for (const cat of SettingsState.categories) {
                    const items = list.filter(p => p.category === cat.id);
                    if (items.length === 0) continue;
                    if (out.length > 0) out.push({ kind: "header", label: cat.label });
                    for (const p of items) out.push({ kind: "page", page: p });
                }
                return out;
            }

            // Muted color behind each page's sidebar icon.
            readonly property var pageColors: ({
                network: "#3F78BF", bluetooth: "#4A63B8", phone: "#3E8F5A",
                appearance: "#7461BF", background: "#B86A36", panel: "#56627A",
                displays: "#3A84B8", sound: "#B5485A", power: "#3E8F5A",
                desktop: "#5960BF", input: "#56627A", notifications: "#9356A8",
                weather: "#3A8CA6", apps: "#A9763A", lock: "#A9833A", about: "#56627A"
            })
            function pageColor(id: string): color { return win.pageColors[id] ?? "#56627A"; }

            function selectPageAndCloseDrawer(id: string) {
                SettingsState.selectPage(id, "");
                win.drawerOpen = false;
                contentFlick.contentY = 0;
            }

            function pageComponent(id: string): Component {
                switch (id) {
                    case "network":       return compNetwork;
                    case "bluetooth":     return compBluetooth;
                    case "phone":         return compPhone;
                    case "appearance":    return compAppearance;
                    case "background":    return compBackground;
                    case "panel":         return compPanel;
                    case "displays":      return compDisplays;
                    case "sound":         return compSound;
                    case "power":         return compPower;
                    case "desktop":       return compDesktop;
                    case "input":         return compInput;
                    case "notifications": return compNotifications;
                    case "weather":       return compWeather;
                    case "apps":          return compApps;
                    case "lock":          return compLock;
                    case "about":         return compAbout;
                    default:              return compNetwork;
                }
            }

            Component { id: compNetwork;       NetworkPage {} }
            Component { id: compBluetooth;     BluetoothPage {} }
            Component { id: compPhone;         PhonePage {} }
            Component { id: compAppearance;    AppearancePage {} }
            Component { id: compBackground;    BackgroundPage {} }
            Component { id: compPanel;         PanelPage {} }
            Component { id: compDisplays;      DisplaysPage {} }
            Component { id: compSound;         SoundPage {} }
            Component { id: compPower;         PowerPage {} }
            Component { id: compDesktop;       DesktopPage {} }
            Component { id: compInput;         InputKeybindsPage {} }
            Component { id: compNotifications; NotificationsPage {} }
            Component { id: compWeather;       WeatherDatePage {} }
            Component { id: compApps;          AppsServicesPage {} }
            Component { id: compLock;          LockSecurityPage {} }
            Component { id: compAbout;         AboutPage {} }

            // ---- Main Surface ----
            Rectangle {
                id: rootFrame
                anchors.fill: parent
                // Translucent like the shell panels; Hyprland blurs the window behind it.
                color: Theme.alpha(Theme.bg, Math.max(0.74, Theme.widgetsOpacity))
                focus: true

                Component.onCompleted: rootFrame.forceActiveFocus()

                Keys.onPressed: e => {
                    const ctrl = Boolean(e.modifiers & Qt.ControlModifier);
                    const alt = Boolean(e.modifiers & Qt.AltModifier);
                    const shift = Boolean(e.modifiers & Qt.ShiftModifier);

                    if (ctrl && e.key === Qt.Key_F) {
                        if (win.compactMode) win.drawerOpen = true;
                        searchBox.focusInput();
                        e.accepted = true;
                    } else if (alt && e.key === Qt.Key_Left) {
                        SettingsState.goBack();
                        e.accepted = true;
                    } else if (alt && e.key === Qt.Key_Right) {
                        SettingsState.goForward();
                        e.accepted = true;
                    } else if (ctrl && (e.key === Qt.Key_Tab || e.key === Qt.Key_PageDown)) {
                        SettingsState.stepPage(shift ? -1 : 1);
                        contentFlick.contentY = 0;
                        e.accepted = true;
                    } else if (ctrl && (e.key === Qt.Key_Backtab || e.key === Qt.Key_PageUp)) {
                        SettingsState.stepPage(-1);
                        contentFlick.contentY = 0;
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Escape) {
                        const focused = win.activeFocusItem;
                        if (focused && typeof focused.cursorPosition === "number" && typeof focused.text === "string") {
                            focused.focus = false;
                            rootFrame.forceActiveFocus();
                        } else if (win.drawerOpen) {
                            win.drawerOpen = false;
                        } else if (SettingsState.searchQuery !== "") {
                            SettingsState.searchQuery = "";
                            searchBox.text = "";
                        } else if (pageLoader.item && typeof pageLoader.item.handleBack === "function" && pageLoader.item.handleBack()) {
                            rootFrame.forceActiveFocus();
                        } else {
                            SettingsState.close();
                        }
                        e.accepted = true;
                    }
                }

                // ---- Sidebar Component (pinned on wide screens, slide-over drawer on compact) ----
                Rectangle {
                    id: sidebar
                    z: win.compactMode ? 20 : 1
                    width: win.compactMode ? Math.min(286, parent.width - 48) : 236
                    anchors {
                        top: parent.top
                        bottom: parent.bottom
                    }
                    x: win.compactMode ? (win.drawerOpen ? 0 : -width - 4) : 0
                    Behavior on x { NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic } }

                    color: win.compactMode ? Theme.alpha(Theme.bg, 0.97) : Qt.rgba(0, 0, 0, 0.18)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: 14
                        anchors.bottomMargin: 14
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        RowLayout {
                            visible: win.compactMode
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                Layout.leftMargin: 6
                                text: "Settings"
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            IconButton {
                                icon: "close"
                                onClicked: win.drawerOpen = false
                            }
                        }

                        TextField {
                            id: searchBox
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: 18
                            input.anchors.leftMargin: 36
                            input.font.pixelSize: 13
                            placeholder: "Search settings"
                            text: SettingsState.searchQuery
                            onTextChanged: {
                                SettingsState.searchQuery = text;
                                win.searchCursor = 0;
                            }
                            Icon {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "search"
                                size: 17
                                color: Theme.textFaint
                            }
                            input.Keys.onDownPressed: {
                                if (win.filteredPages.length > 0)
                                    win.searchCursor = (win.searchCursor + 1) % win.filteredPages.length;
                            }
                            input.Keys.onUpPressed: {
                                if (win.filteredPages.length > 0)
                                    win.searchCursor = (win.searchCursor - 1 + win.filteredPages.length) % win.filteredPages.length;
                            }
                            input.Keys.onReturnPressed: {
                                const target = win.filteredPages[win.searchCursor] || win.filteredPages[0];
                                if (target) win.selectPageAndCloseDrawer(target.id);
                            }
                            input.Keys.onEscapePressed: {
                                if (text !== "") {
                                    text = "";
                                    SettingsState.searchQuery = "";
                                } else {
                                    rootFrame.forceActiveFocus();
                                }
                            }
                        }

                        // Category / Page List
                        ListView {
                            id: sidebarList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 2
                            boundsBehavior: Flickable.StopAtBounds
                            pressDelay: 70
                            model: win.groupedSidebarItems()

                            delegate: Item {
                                id: navDelegate
                                required property var modelData
                                width: ListView.view.width
                                height: modelData.kind === "header" ? 11 : 38

                                // Hairline between categories
                                Rectangle {
                                    visible: navDelegate.modelData.kind === "header"
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 8
                                    width: parent.width - 16
                                    height: 1
                                    color: Theme.alpha(Theme.text, 0.07)
                                }

                                // Page row (38px)
                                Rectangle {
                                    visible: navDelegate.modelData.kind === "page"
                                    readonly property var pg: navDelegate.modelData.page ?? null
                                    readonly property bool active: pg !== null && SettingsState.activePage === pg.id
                                    readonly property bool searchSelected: SettingsState.searchQuery !== ""
                                        && pg !== null && (win.filteredPages[win.searchCursor]?.id ?? "") === pg.id

                                    anchors.fill: parent
                                    radius: 11
                                    color: active ? Theme.alpha(Theme.text, 0.12)
                                         : searchSelected ? Theme.alpha(Theme.text, 0.08)
                                         : (navMouse.pressed ? Theme.componentPressed
                                          : navMouse.containsMouse ? Theme.alpha(Theme.text, 0.06)
                                          : "transparent")
                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                    RowLayout {
                                        anchors {
                                            fill: parent
                                            leftMargin: 10
                                            rightMargin: 10
                                        }
                                        spacing: 10

                                        Rectangle {
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            radius: 7
                                            color: win.pageColor(parent.parent.pg?.id ?? "")
                                            Icon {
                                                anchors.centerIn: parent
                                                icon: parent.parent.parent.pg ? parent.parent.parent.pg.icon : ""
                                                filled: true
                                                size: 15
                                                color: "#F4F6FA"
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: parent.parent.pg ? parent.parent.pg.title : ""
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            color: parent.parent.active ? Theme.text : Theme.textDim
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: navMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (parent.pg) win.selectPageAndCloseDrawer(parent.pg.id)
                                    }
                                }
                            }
                        }

                        // Empty search state
                        StyledText {
                            visible: win.filteredPages.length === 0
                            Layout.fillWidth: true
                            Layout.margins: Theme.spaceXs
                            horizontalAlignment: Text.AlignHCenter
                            text: "No matching settings"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                        }
                    }

                    // Right divider hairline
                    Rectangle {
                        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                        width: 1
                        color: Theme.alpha(Theme.text, 0.07)
                    }
                }

                // Scrim behind slide-over drawer in compact mode
                Rectangle {
                    visible: win.compactMode && win.drawerOpen
                    z: 15
                    anchors.fill: parent
                    color: Theme.shade
                    MouseArea {
                        anchors.fill: parent
                        onClicked: win.drawerOpen = false
                    }
                }

                // ---- Right Content Area ----
                ColumnLayout {
                    anchors {
                        top: parent.top
                        bottom: parent.bottom
                        right: parent.right
                        left: parent.left
                        leftMargin: win.compactMode ? 0 : sidebar.width
                    }
                    spacing: 0

                    // Top Navigation Toolbar (touch-sized buttons)
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 60

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 18
                                rightMargin: 14
                                topMargin: 8
                            }
                            spacing: 2

                            IconButton {
                                visible: win.compactMode
                                icon: "menu"
                                implicitWidth: 38
                                implicitHeight: 38
                                onClicked: win.drawerOpen = !win.drawerOpen
                            }

                            IconButton {
                                icon: "arrow_back"
                                implicitWidth: 32
                                implicitHeight: 32
                                iconSize: 18
                                enabled: SettingsState.canGoBack
                                tooltip: "Back (Alt+←)"
                                onClicked: SettingsState.goBack()
                            }

                            IconButton {
                                icon: "arrow_forward"
                                implicitWidth: 32
                                implicitHeight: 32
                                iconSize: 18
                                enabled: SettingsState.canGoForward
                                tooltip: "Forward (Alt+→)"
                                onClicked: SettingsState.goForward()
                            }

                            // Breadcrumb: the page's category
                            StyledText {
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                text: {
                                    const pg = SettingsState.pageById(SettingsState.activePage);
                                    const cat = SettingsState.categories.find(c => c.id === pg?.category);
                                    return cat ? cat.label : "";
                                }
                                font.pixelSize: 13
                                color: Theme.textDim
                                elide: Text.ElideRight
                            }

                            // Compact quick-search trigger when sidebar is collapsed
                            IconButton {
                                visible: win.compactMode
                                icon: "search"
                                implicitWidth: 36
                                implicitHeight: 36
                                onClicked: {
                                    win.drawerOpen = true;
                                    Qt.callLater(() => searchBox.focusInput());
                                }
                            }

                            IconButton {
                                icon: "close"
                                implicitWidth: 32
                                implicitHeight: 32
                                iconSize: 18
                                tonal: true
                                tooltip: "Close (Esc)"
                                onClicked: SettingsState.close()
                            }
                        }
                    }

                    // Scrollable Page Container (touch flick + wheel)
                    Flickable {
                        id: contentFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: pageHolder.implicitHeight + 22 + 8
                        boundsBehavior: Flickable.StopAtBounds
                        pressDelay: 70

                        Connections {
                            target: SettingsState
                            function onActivePageChanged() { contentFlick.contentY = 0; }
                        }

                        Item {
                            id: pageHolder
                            readonly property int maxContentW: 760
                            width: Math.min(maxContentW, contentFlick.width - 52)
                            x: Math.round((contentFlick.width - width) / 2)
                            y: 8
                            implicitHeight: pageLoader.item ? pageLoader.item.implicitHeight : 0

                            Loader {
                                id: pageLoader
                                width: parent.width
                                sourceComponent: win.pageComponent(SettingsState.activePage)
                            }
                        }
                    }
                }
            }
        }
    }
}
