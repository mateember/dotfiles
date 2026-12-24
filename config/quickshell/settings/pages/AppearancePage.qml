import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.components
import qs.services
import "../../bar/theme"
import "../components"

ColumnLayout {
    id: root

    spacing: Theme.spaceM

    property string tab: "style" // "style" | "profiles" | "colors" | "surfaces" | "shape" | "type" | "sync"
    property bool quickSaveOpen: false
    property bool showPreview: true

    function handleBack(): bool {
        if (root.quickSaveOpen) {
            root.quickSaveOpen = false;
            return true;
        }
        if (profilesLoader.item && profilesLoader.item.renamingId !== "") {
            profilesLoader.item.renamingId = "";
            return true;
        }
        return false;
    }

    Component.onCompleted: applySubTab(SettingsState.activeSubTab)

    Connections {
        target: SettingsState
        function onActiveSubTabChanged() {
            if (SettingsState.activePage === "appearance")
                root.applySubTab(SettingsState.activeSubTab);
        }
    }

    function applySubTab(s: string) {
        if (s === "opacity" || s === "surfaces") root.tab = "surfaces";
        else if (s === "colors") root.tab = "colors";
        else if (s === "shape" || s === "bar") root.tab = "shape";
        else if (s === "type" || s === "motion") root.tab = "type";
        else if (s === "sync") root.tab = "sync";
        else if (s === "profiles") root.tab = "profiles";
        else root.tab = "style";
    }

    SettingsPageHeader {
        icon: "palette"
        title: "Appearance"
        subtitle: "Theme, accent color, transparency and corner style. Current profile: "
            + ThemeConfig.activeProfile.name + (ThemeConfig.isDirty ? " (modified)" : "")

        SettingsActionButton {
            visible: !ThemeConfig.activeIsBuiltin && ThemeConfig.isDirty
            variant: "accent"
            icon: "save"
            text: "Save"
            onClicked: ThemeConfig.saveToActiveProfile()
        }
        SettingsActionButton {
            icon: "bookmark_add"
            text: "Save As…"
            active: root.quickSaveOpen
            onClicked: {
                root.quickSaveOpen = !root.quickSaveOpen;
                if (root.quickSaveOpen) Qt.callLater(() => quickNameField.focusInput());
            }
        }
        SettingsActionButton {
            visible: ThemeConfig.isDirty || ThemeConfig.activeProfileId !== "default"
            text: ThemeConfig.isDirty ? "Revert" : "Default"
            onClicked: ThemeConfig.isDirty ? ThemeConfig.revertToActiveProfile() : ThemeConfig.resetToDefault()
        }
        IconButton {
            visible: root.tab !== "style"
            icon: root.showPreview ? "visibility" : "visibility_off"
            highlighted: root.showPreview
            implicitWidth: 36
            implicitHeight: 36
            onClicked: root.showPreview = !root.showPreview
        }
    }

    // Inline Quick-Save New Profile bar
    SettingsCard {
        visible: root.quickSaveOpen

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXxs

            TextField {
                id: quickNameField
                Layout.fillWidth: true
                implicitHeight: 38
                placeholder: "New profile name (e.g. Late Night, Daylight)"
                onAccepted: {
                    ThemeConfig.createProfile(text.trim(), "");
                    text = "";
                    root.quickSaveOpen = false;
                }
            }
            SettingsActionButton {
                variant: "accent"
                text: "Save Profile"
                onClicked: {
                    ThemeConfig.createProfile(quickNameField.text.trim(), "");
                    quickNameField.text = "";
                    root.quickSaveOpen = false;
                }
            }
        }
    }

    // Collapsible Live Theme Preview Strip (detail tabs only)
    SettingsCard {
        visible: root.showPreview && root.tab !== "style"
        padding: Theme.spaceXxs
        ThemePreviewStrip { Layout.fillWidth: true }
    }

    // Sub-tabs
    SettingsPillGroup {
        selectedId: root.tab
        model: [
            { id: "style",    label: "Style" },
            { id: "profiles", label: "Profiles" },
            { id: "colors",   label: "Colors" },
            { id: "surfaces", label: "Surfaces" },
            { id: "shape",    label: "Shape" },
            { id: "type",     label: "Type" },
            { id: "sync",     label: "OS Sync" }
        ]
        onPicked: id => root.tab = id
    }


    // ---- Style: the everyday controls (theme cards, accent, opacity, corners, sync) ----
    ColumnLayout {
        id: styleTab
        visible: root.tab === "style"
        Layout.fillWidth: true
        spacing: 16

        readonly property string wallUrl: Wallpapers.urlForScreen(Quickshell.screens[0]?.name ?? "")
        readonly property var customProfile: ThemeConfig.userProfiles.find(p => p.id === ThemeConfig.activeProfileId)
            ?? ThemeConfig.userProfiles[0] ?? null
        readonly property var cards: [
            { id: "default", name: "Glass", p: ThemeConfig.profileById("default") },
            { id: "cosmic-dark", name: "COSMIC Dark", p: ThemeConfig.profileById("cosmic-dark") },
            { id: "cosmic-light", name: "COSMIC Light", p: ThemeConfig.profileById("cosmic-light") },
            { id: customProfile ? customProfile.id : "", name: customProfile ? customProfile.name : "Custom", p: customProfile }
        ]
        readonly property string cornerStyle: Theme.radiusM <= 7 ? "sharp" : Theme.radiusM <= 13 ? "soft" : "round"
        function setCorners(kind: string) {
            if (kind === "sharp") ThemeConfig.setSettings({ radiusXs: 2, radiusS: 4, radiusM: 6, radiusL: 10, barRadius: 8 }, false);
            else if (kind === "soft") ThemeConfig.setSettings({ radiusXs: 4, radiusS: 8, radiusM: 12, radiusL: 18, barRadius: 14 }, false);
            else ThemeConfig.setSettings({ radiusXs: 6, radiusS: 12, radiusM: 16, radiusL: 24, barRadius: 160 }, false);
        }
        function setPanelOpacity(v: real) {
            const o = Math.round(Math.max(0.3, Math.min(1, v)) * 100) / 100;
            ThemeConfig.setSettings({
                widgetsOpacity: o, notificationsOpacity: o, osdOpacity: o,
                barOpacity: Math.max(0.2, Math.round((o - 0.14) * 100) / 100)
            }, false);
        }
        readonly property bool syncAll: ThemeSync.syncHyprland && ThemeSync.syncGtk && ThemeSync.syncQt

        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 10

            Repeater {
                model: styleTab.cards
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property var st: modelData.p?.settings ?? ThemeConfig.current
                    readonly property bool isActive: modelData.id !== "" && ThemeConfig.activeProfileId === modelData.id
                    readonly property bool glassy: Number(st.widgetsOpacity ?? 1) < 0.9
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 76 + 16 + 26
                    radius: 16
                    color: isActive ? Theme.accentSoft : cardMouse.containsMouse ? Theme.componentHover : Theme.component
                    border.width: 1.5
                    border.color: isActive ? Theme.accent : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    ClippingRectangle {
                        id: prev
                        x: 8
                        y: 8
                        width: parent.width - 16
                        height: 76
                        radius: 10
                        color: card.st.bg ?? Theme.bg

                        Image {
                            anchors.fill: parent
                            visible: card.glassy && styleTab.wallUrl !== ""
                            source: visible ? styleTab.wallUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 240
                            sourceSize.height: 120
                        }
                        // mini bar
                        Rectangle {
                            x: 7; y: 7
                            width: parent.width - 14
                            height: 7
                            radius: 3.5
                            color: Theme.alpha(card.st.bg ?? Theme.bg, Number(card.st.barOpacity ?? 1) * (card.glassy ? 1.3 : 1))
                            Rectangle { x: 3; anchors.verticalCenter: parent.verticalCenter; width: 9; height: 4; radius: 2; color: card.st.accent ?? Theme.accent }
                        }
                        // mini window
                        Rectangle {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 7
                            width: parent.width * 0.62
                            height: 44
                            radius: 6
                            color: Theme.alpha(card.st.primary ?? Theme.primary, card.glassy ? 0.72 : 1)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.14)
                            Rectangle { x: 7; y: 8; width: parent.width * 0.5; height: 4; radius: 2; color: Theme.alpha(card.st.text ?? Theme.text, 0.5) }
                            Rectangle { x: 7; y: 17; width: parent.width * 0.35; height: 4; radius: 2; color: Theme.alpha(card.st.text ?? Theme.text, 0.3) }
                            Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 6; width: 16; height: 8; radius: 4; color: card.st.accent ?? Theme.accent }
                        }
                        Icon {
                            anchors.centerIn: parent
                            visible: card.modelData.p === null
                            icon: "add"
                            size: 22
                            color: Theme.textFaint
                        }
                    }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        height: 26
                        StyledText {
                            Layout.fillWidth: true
                            text: card.modelData.name
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        Icon {
                            visible: card.isActive
                            icon: "check_circle"
                            size: 16
                            color: Theme.accentInk
                        }
                    }

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (card.modelData.id === "") root.tab = "profiles";
                            else ThemeConfig.applyProfile(card.modelData.id);
                        }
                    }
                }
            }
        }

        SettingsCard {
            SettingsRow {
                title: "Accent color"
                subtitle: "Used for active tiles, switches and focus rings"
                Repeater {
                    model: ThemeConfig.curatedAccents.slice(0, 6)
                    delegate: Item {
                        required property var modelData
                        readonly property bool selected: String(ThemeConfig.current.accent || "").toUpperCase() === modelData.hex
                        width: 32
                        height: 32
                        Rectangle {
                            anchors.centerIn: parent
                            width: 30; height: 30; radius: 15
                            color: "transparent"
                            border.width: 2
                            border.color: parent.selected ? parent.modelData.hex : "transparent"
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 22; height: 22; radius: 11
                            color: parent.modelData.hex
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ThemeConfig.setSetting("accent", parent.modelData.hex)
                        }
                    }
                }
                IconButton {
                    icon: "more_horiz"
                    tooltip: "More colors"
                    onClicked: root.tab = "colors"
                }
            }
            SettingsRow {
                title: "Match wallpaper"
                subtitle: "Take the accent color from the current background"
                Toggle {
                    checked: ThemeSync.autoWallpaperAccent
                    onToggled: ThemeSync.setAutoWallpaperAccent(!ThemeSync.autoWallpaperAccent)
                }
            }
            SettingsRow {
                title: "Tint panels with accent"
                subtitle: "Give panel backgrounds a trace of the accent color"
                Toggle {
                    checked: Boolean(ThemeConfig.current.tintSurfaces)
                    onToggled: ThemeConfig.setTintSurfaces(!ThemeConfig.current.tintSurfaces)
                }
            }
            SettingsRow {
                title: "Panel opacity"
                subtitle: "Glass tint behind the bar, popups and panels"
                StyledSlider {
                    Layout.preferredWidth: 180
                    Layout.preferredHeight: 28
                    from: 0.3
                    to: 1
                    wheelStep: 0.02
                    value: Theme.widgetsOpacity
                    handleColor: Theme.textStrong
                    onMoved: v => styleTab.setPanelOpacity(v)
                }
                StyledText {
                    Layout.preferredWidth: 40
                    horizontalAlignment: Text.AlignRight
                    text: Math.round(Theme.widgetsOpacity * 100) + "%"
                    font.pixelSize: 12
                    font.features: { "tnum": 1 }
                    color: Theme.textDim
                }
            }
            SettingsRow {
                title: "Corner style"
                subtitle: "Rounding of panels, popups and cards"
                SettingsPillGroup {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 210
                    selectedId: styleTab.cornerStyle
                    model: [
                        { id: "sharp", label: "Sharp" },
                        { id: "soft", label: "Soft" },
                        { id: "round", label: "Round" }
                    ]
                    onPicked: id => styleTab.setCorners(id)
                }
            }
            SettingsRow {
                title: "Sync to apps"
                subtitle: "GTK, Qt/KDE and Hyprland borders follow this palette"
                Toggle {
                    checked: styleTab.syncAll
                    onToggled: {
                        const on = !styleTab.syncAll;
                        if (ThemeSync.syncHyprland !== on) ThemeSync.setSyncHyprland(on);
                        if (ThemeSync.syncGtk !== on) ThemeSync.setSyncGtk(on);
                        if (ThemeSync.syncQt !== on) ThemeSync.setSyncQt(on);
                    }
                }
            }
        }
    }

    // ---- Theme Pages (lazy-loaded per active tab) ----
    Loader {
        id: profilesLoader
        Layout.fillWidth: true
        active: root.tab === "profiles"
        visible: active
        sourceComponent: ThemeProfilesPage {}
    }
    Loader {
        Layout.fillWidth: true
        active: root.tab === "colors"
        visible: active
        sourceComponent: ThemeColorsPage {}
    }
    Loader {
        Layout.fillWidth: true
        active: root.tab === "surfaces"
        visible: active
        sourceComponent: ThemeSurfacePage {}
    }
    Loader {
        Layout.fillWidth: true
        active: root.tab === "shape"
        visible: active
        sourceComponent: ThemeLayoutPage {}
    }
    Loader {
        Layout.fillWidth: true
        active: root.tab === "type"
        visible: active
        sourceComponent: ThemeTypographyPage {}
    }

    // ---- Full Desktop Theme Sync & Match Wallpaper Accent ----
    ColumnLayout {
        visible: root.tab === "sync"
        Layout.fillWidth: true
        spacing: Theme.spaceM

        SettingsSection {
            title: "Wallpaper Accent Extraction"
            description: "Sample a vibrant accent color from your current wallpaper using native QML Canvas"

            SettingsRow {
                icon: "colorize"
                title: "Match Accent to Current Wallpaper"
                subtitle: ThemeSync.lastExtractedHex !== ""
                    ? ("Last extracted: " + ThemeSync.lastExtractedHex.toUpperCase())
                    : "Reads your active wallpaper image, shader palette, or solid color"

                Rectangle {
                    visible: ThemeSync.lastExtractedHex !== ""
                    width: 24; height: 24; radius: 12
                    color: ThemeSync.lastExtractedHex || "transparent"
                    border.width: 1; border.color: Theme.divider
                }

                SettingsActionButton {
                    variant: "accent"
                    icon: "auto_awesome"
                    text: ThemeSync.extractingAccent ? "Sampling…" : "Match Now"
                    buttonEnabled: !ThemeSync.extractingAccent
                    onClicked: ThemeSync.requestWallpaperAccent()
                }
            }

            SettingsRow {
                icon: "autorenew"
                title: "Auto-Match When Wallpaper Changes"
                subtitle: "Automatically update the accent color whenever the slideshow advances"

                Toggle {
                    checked: ThemeSync.autoWallpaperAccent
                    onToggled: ThemeSync.setAutoWallpaperAccent(!ThemeSync.autoWallpaperAccent)
                }
            }
        }

        SettingsSection {
            title: "Full Desktop Theme Sync"
            description: "Keep Hyprland, GTK, and Qt/KDE apps aligned when switching Theme Profiles"

            SettingsRow {
                icon: "border_style"
                title: "Sync Hyprland Borders & Rounding"
                subtitle: "Updates active/inactive window borders and corner radius live & in hypr-overrides.lua"

                Toggle {
                    checked: ThemeSync.syncHyprland
                    onToggled: ThemeSync.setSyncHyprland(!ThemeSync.syncHyprland)
                }
            }

            SettingsRow {
                icon: "contrast"
                title: "Sync GTK3 & GTK4 / Libadwaita Theme"
                subtitle: "Updates gtk.css palette, settings.ini, dark/light scheme, accent & fonts"

                Toggle {
                    checked: ThemeSync.syncGtk
                    onToggled: ThemeSync.setSyncGtk(!ThemeSync.syncGtk)
                }
            }

            SettingsRow {
                icon: "widgets"
                title: "Sync Qt6, Qt5, KDE & Kvantum Theme"
                subtitle: "Regenerates CosmicShell palettes, Kvantum SVG, fonts & icons via make-cosmic-shell-theme.py"

                Toggle {
                    checked: ThemeSync.syncQt
                    onToggled: ThemeSync.setSyncQt(!ThemeSync.syncQt)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Theme.spaceXs
                spacing: Theme.spaceXs

                SettingsActionButton {
                    variant: "accent"
                    icon: "sync"
                    text: ThemeSync.syncing ? "Syncing…" : "Sync All Now"
                    buttonEnabled: !ThemeSync.syncing
                    onClicked: ThemeSync.forceSyncAll()
                }

                StyledText {
                    Layout.fillWidth: true
                    text: ThemeSync.lastSyncStatus
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textDim
                    elide: Text.ElideRight
                }
            }
        }
    }
}
