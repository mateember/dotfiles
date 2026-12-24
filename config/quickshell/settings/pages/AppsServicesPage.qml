import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.components
import qs.services
import "../components"

ColumnLayout {
    id: root

    spacing: Theme.spaceM

    property string tab: "defaults"      // "defaults" | "autostart" | "services"
    property string svcFilter: ""

    function handleBack(): bool {
        if (appChooser.open) {
            appChooser.close();
            return true;
        }
        if (root.tab === "services" && SystemManager.serviceJournalUnit !== "") {
            SystemManager.serviceJournalUnit = "";
            return true;
        }
        return false;
    }

    readonly property var filteredServices: {
        const q = root.svcFilter.trim().toLowerCase();
        return SystemManager.userServices.filter(u => {
            if (!q) return true;
            return u.unit.toLowerCase().includes(q)
                || u.description.toLowerCase().includes(q)
                || u.active.toLowerCase().includes(q);
        });
    }

    readonly property bool anyPartialDefault: {
        for (const r of SystemManager.defaultRoles) {
            const cur = SystemManager.defaultAppMap[r.id] || "";
            if (!cur) continue;
            const cov = SystemManager.defaultAppCoverage[r.id];
            if (cov && cov.total > 1 && cov.matched > 0 && cov.matched < cov.total) return true;
        }
        return false;
    }

    function resolveAppInfo(desktopFile: string): var {
        if (!desktopFile) return { name: "Not set", icon: "", hasApp: false };
        const meta = SystemManager.desktopMeta(desktopFile);
        if (meta) return { name: meta.name, icon: meta.icon || "", hasApp: true };
        const clean = desktopFile.replace(/\.desktop$/i, "");
        const match = DesktopEntries.byId(clean) || DesktopEntries.byId(desktopFile);
        if (match) return { name: match.name, icon: match.icon || "", hasApp: true };
        return { name: clean, icon: "", hasApp: true };
    }

    function syncAllPartialRoles() {
        for (const r of SystemManager.defaultRoles) {
            const cur = SystemManager.defaultAppMap[r.id] || "";
            if (!cur) continue;
            const cov = SystemManager.defaultAppCoverage[r.id];
            if (cov && cov.total > 1 && cov.matched > 0 && cov.matched < cov.total) {
                SystemManager.syncDefaultRole(r.id);
            }
        }
    }

    Component.onCompleted: {
        if (SettingsState.activeSubTab === "autostart" || SettingsState.activeSubTab === "services" || SettingsState.activeSubTab === "defaults") {
            root.tab = SettingsState.activeSubTab;
        }
        SystemManager.refreshDefaultApps();
        SystemManager.refreshAutostart();
        SystemManager.refreshUserServices();
    }

    onTabChanged: {
        if (tab !== "defaults") appChooser.close();
    }

    SettingsPageHeader {
        icon: "apps"
        title: "Apps, Autostart & Services"
        subtitle: "Manage default applications, startup entries, and user systemd units"

        SettingsActionButton {
            icon: "refresh"
            text: "Refresh"
            onClicked: {
                SystemManager.refreshDefaultApps();
                SystemManager.refreshAutostart();
                SystemManager.refreshUserServices();
            }
        }
    }

    SettingsPillGroup {
        selectedId: root.tab
        model: [
            { id: "defaults",  label: "Default Apps",   icon: "star" },
            { id: "autostart", label: "Autostart",      icon: "rocket_launch" },
            { id: "services",  label: "User Services",  icon: "memory" }
        ]
        onPicked: id => root.tab = id
    }

    // ---- Default Applications (Desktop Form Layout) ----
    SettingsSection {
        visible: root.tab === "defaults"
        title: "Default Applications"
        description: "Choose default handlers for links and file types (~/.config/mimeapps.list)"
        cardPadding: 6
        cardSpacing: 0

        Repeater {
            model: SystemManager.defaultRoles
            delegate: ColumnLayout {
                id: roleItem
                required property var modelData
                required property int index

                readonly property string curDesktop: SystemManager.defaultAppMap[modelData.id] || ""
                readonly property var appInfo: root.resolveAppInfo(curDesktop)
                readonly property var cov: SystemManager.defaultAppCoverage[modelData.id] || null
                readonly property bool isPartial: curDesktop !== "" && cov !== null && cov.total > 1 && cov.matched > 0 && cov.matched < cov.total
                readonly property bool menuOpen: appChooser.open && appChooser.role !== null && appChooser.role.id === modelData.id

                Layout.fillWidth: true
                spacing: 0

                // Crisp desktop hairline divider between category rows
                Rectangle {
                    visible: roleItem.index > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 52
                    Layout.rightMargin: 12
                    implicitHeight: 1
                    color: Theme.divider
                    opacity: 0.55
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 58
                    radius: Theme.radiusS
                    color: roleItem.menuOpen ? Theme.alpha(Theme.accent, 0.08)
                         : rowHover.hovered ? Theme.surface0
                         : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                    // Subtle row hover feedback (does not steal clicks from controls inside)
                    HoverHandler {
                        id: rowHover
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 10
                            rightMargin: 10
                        }
                        spacing: Theme.spaceXs

                        // Category Icon Badge
                        Rectangle {
                            implicitWidth: 34
                            implicitHeight: 34
                            radius: Theme.radiusS
                            color: roleItem.menuOpen ? Theme.alpha(Theme.accent, 0.22) : Theme.surface1

                            Icon {
                                anchors.centerIn: parent
                                icon: roleItem.modelData.icon
                                size: 18
                                color: roleItem.menuOpen ? Theme.accent : Theme.text
                            }
                        }

                        // Category Label, Summary & Partial-Sync Action
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                StyledText {
                                    text: roleItem.modelData.label
                                    font.weight: Font.Medium
                                    color: roleItem.menuOpen ? Theme.textStrong : Theme.text
                                    elide: Text.ElideRight
                                }

                                // Quiet one-click sync chip when only a subset of MIME types in mimeapps.list match
                                Rectangle {
                                    visible: roleItem.isPartial
                                    implicitWidth: syncRow.implicitWidth + 10
                                    implicitHeight: 20
                                    radius: Theme.radiusXs
                                    color: syncMouse.pressed ? Theme.componentPressed
                                         : syncMouse.containsMouse ? Theme.alpha(Theme.accent, 0.18)
                                         : Theme.surface1
                                    border.width: 1
                                    border.color: syncMouse.containsMouse ? Theme.alpha(Theme.accent, 0.5) : Theme.divider
                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                    RowLayout {
                                        id: syncRow
                                        anchors.centerIn: parent
                                        spacing: 4

                                        Icon {
                                            icon: "sync"
                                            size: 12
                                            color: syncMouse.containsMouse ? Theme.accent : Theme.textDim
                                        }

                                        StyledText {
                                            text: roleItem.cov
                                                ? (roleItem.cov.matched + "/" + roleItem.cov.total + " · Apply all")
                                                : "Apply all"
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            color: syncMouse.containsMouse ? Theme.accent : Theme.textDim
                                        }
                                    }

                                    MouseArea {
                                        id: syncMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: SystemManager.syncDefaultRole(roleItem.modelData.id)
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: roleItem.modelData.summary || roleItem.modelData.mime
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textDim
                                elide: Text.ElideRight
                            }
                        }

                        // Desktop ComboBox-style Application Selector Button
                        Rectangle {
                            id: comboBtn
                            Layout.preferredWidth: root.width < 580 ? 196 : 244
                            implicitHeight: 36
                            radius: Theme.radiusS
                            activeFocusOnTab: true

                            color: roleItem.menuOpen ? Theme.primaryHover
                                 : comboMouse.pressed ? Theme.primaryPressed
                                 : comboMouse.containsMouse ? Theme.primaryHover
                                 : Theme.primaryComponent
                            border.width: (roleItem.menuOpen || comboBtn.activeFocus) ? 1.5 : 1
                            border.color: (roleItem.menuOpen || comboBtn.activeFocus) ? Theme.accent
                                        : comboMouse.containsMouse ? Theme.componentBorder
                                        : Theme.divider
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                            Keys.onReturnPressed: appChooser.openFor(roleItem.modelData, roleItem.curDesktop, comboBtn)
                            Keys.onEnterPressed: appChooser.openFor(roleItem.modelData, roleItem.curDesktop, comboBtn)
                            Keys.onSpacePressed: appChooser.openFor(roleItem.modelData, roleItem.curDesktop, comboBtn)

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: 10
                                    rightMargin: 8
                                }
                                spacing: 8

                                IconImage {
                                    visible: roleItem.appInfo.hasApp
                                    implicitSize: 20
                                    asynchronous: true
                                    property bool failed: false
                                    property string iconName: roleItem.appInfo.icon || ""
                                    onIconNameChanged: failed = false
                                    onStatusChanged: if (status === Image.Error) failed = true
                                    source: {
                                        if (!roleItem.appInfo.hasApp) return "";
                                        if (failed || !iconName) return Quickshell.iconPath("application-x-executable");
                                        return iconName.startsWith("/") ? ("file://" + iconName) : Quickshell.iconPath(iconName, "application-x-executable");
                                    }
                                }

                                Icon {
                                    visible: !roleItem.appInfo.hasApp
                                    icon: "apps"
                                    size: 18
                                    color: Theme.textDim
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: roleItem.appInfo.name
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: roleItem.appInfo.hasApp ? Font.Medium : Font.Normal
                                    color: roleItem.appInfo.hasApp ? Theme.textStrong : Theme.textDim
                                    elide: Text.ElideRight
                                }

                                Icon {
                                    icon: roleItem.menuOpen ? "expand_less" : "unfold_more"
                                    size: 16
                                    color: roleItem.menuOpen ? Theme.accent : Theme.textDim
                                }
                            }

                            MouseArea {
                                id: comboMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appChooser.openFor(roleItem.modelData, roleItem.curDesktop, comboBtn)
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Default Apps Footer Bar (Feedback & Bulk Sync) ----
    RowLayout {
        visible: root.tab === "defaults"
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        Layout.topMargin: -Theme.spaceXs
        spacing: Theme.spaceXs

        Icon {
            icon: SystemManager.defaultAppsStatus !== "" ? "check_circle" : "info"
            size: 15
            color: SystemManager.defaultAppsStatus !== "" ? Theme.success : Theme.textDim
        }

        StyledText {
            Layout.fillWidth: true
            text: SystemManager.defaultAppsStatus !== ""
                ? SystemManager.defaultAppsStatus
                : "Choosing an app updates all related file types and links in ~/.config/mimeapps.list"
            font.pixelSize: Theme.fontSizeSmall
            color: SystemManager.defaultAppsStatus !== "" ? Theme.text : Theme.textDim
            elide: Text.ElideRight
        }

        SettingsActionButton {
            visible: root.anyPartialDefault
            icon: "done_all"
            text: "Sync All Types"
            onClicked: root.syncAllPartialRoles()
        }
    }

    // Floating desktop application chooser dropdown
    AppChooserMenu {
        id: appChooser
        onPicked: (roleId, desktopFile) => SystemManager.setDefaultApp(roleId, desktopFile)
    }

    // ---- XDG Autostart ----
    SettingsSection {
        visible: root.tab === "autostart"
        title: "XDG Autostart Entries"
        description: "Toggle startup applications in ~/.config/autostart and /etc/xdg/autostart"

        StyledText {
            visible: SystemManager.autostartApps.length === 0
            Layout.fillWidth: true
            Layout.margins: Theme.spaceS
            horizontalAlignment: Text.AlignHCenter
            color: Theme.textDim
            text: SystemManager.autostartLoading ? "Scanning autostart directories…" : "No XDG autostart entries found"
        }

        Repeater {
            model: SystemManager.autostartApps
            delegate: SettingsRow {
                required property var modelData
                icon: modelData.enabled ? "play_circle" : "pause_circle"
                highlighted: modelData.enabled
                title: modelData.name
                subtitle: (modelData.system ? "System · " : "User · ") + modelData.file

                Toggle {
                    checked: modelData.enabled
                    onToggled: SystemManager.setAutostartEnabled(modelData.file, modelData.name, modelData.exec, !modelData.enabled)
                }
            }
        }
    }

    // ---- User Systemd Services ----
    SettingsSection {
        visible: root.tab === "services"
        title: "User Systemd Services (" + root.filteredServices.length + ")"
        description: "Inspect and control systemctl --user services"

        TextField {
            Layout.fillWidth: true
            Layout.margins: Theme.spaceXs
            implicitHeight: 38
            placeholder: "Filter user units (e.g. hypridle, pipewire, portal, kwallet)…"
            text: root.svcFilter
            onTextChanged: root.svcFilter = text
        }

        Repeater {
            model: root.filteredServices.slice(0, 40)
            delegate: SettingsRow {
                required property var modelData
                readonly property bool isActive: modelData.active === "active"
                readonly property bool isFailed: modelData.active === "failed"

                icon: isFailed ? "error" : isActive ? "check_circle" : "radio_button_unchecked"
                iconColor: isFailed ? Theme.destructive : isActive ? Theme.success : Theme.textDim
                title: modelData.unit
                subtitle: modelData.active + " (" + modelData.sub + ")" + (modelData.description ? (" · " + modelData.description) : "")

                SettingsActionButton {
                    icon: "article"
                    text: "Logs"
                    onClicked: SystemManager.loadServiceJournal(modelData.unit)
                }
                SettingsActionButton {
                    icon: "restart_alt"
                    text: "Restart"
                    onClicked: SystemManager.controlUserService(modelData.unit, "restart")
                }
                SettingsActionButton {
                    variant: isActive ? "danger" : "accent"
                    text: isActive ? "Stop" : "Start"
                    onClicked: SystemManager.controlUserService(modelData.unit, isActive ? "stop" : "start")
                }
            }
        }
    }

    // Live Journal Tail Preview
    SettingsSection {
        visible: root.tab === "services" && SystemManager.serviceJournalUnit !== ""
        title: "Journal: " + SystemManager.serviceJournalUnit

        Rectangle {
            Layout.fillWidth: true
            Layout.margins: Theme.spaceXs
            implicitHeight: Math.min(240, jTxt.implicitHeight + 16)
            radius: Theme.radiusS
            color: Theme.bg
            border.width: 1
            border.color: Theme.divider
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 8
                contentWidth: width
                contentHeight: jTxt.implicitHeight
                clip: true

                StyledText {
                    id: jTxt
                    width: parent.width
                    text: SystemManager.serviceJournalText
                    font.family: Theme.monoFamily
                    font.pixelSize: 11
                    color: Theme.textDim
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
