import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import qs
import qs.components
import qs.services
import qs.wallpaper

// Visual UI for one monitor's lock surface (used inside WlSessionLockSurface in LockScreen.qml).
Item {
    id: stage

    required property var controller
    property string screenName: ""

    focus: true

    readonly property bool isPrimaryScreen: {
        const focused = Hyprland.focusedMonitor?.name ?? "";
        if (focused !== "") return screenName === focused;
        return screenName === (Quickshell.screens[0]?.name ?? "");
    }
    // Same backdrop as the desktop (from the bar instance); random folder image if the bar didn't answer.
    readonly property var wallpaperInfo: controller.wallpaperInfo ?? ({})
    readonly property string wallpaperMode: String(wallpaperInfo.mode ?? "folder")
    readonly property bool useSceneBackdrop: controller.wallpaperReady && (
        wallpaperMode === "solid"
        || wallpaperMode === "animated"
        || String(wallpaperInfo.overlayEffect ?? "none") !== "none"
        || (wallpaperMode === "image" && (Boolean(wallpaperInfo.singleImageIsApng) || Wallpapers.isApngPath(wallpaperUrl)) && Wallpapers.hasVideoBackend)
    )
    readonly property string wallpaperUrl: !controller.wallpaperReady ? ""
        : (controller.wallpaperFor(screenName) || Wallpapers.urlForScreen(screenName))
    readonly property bool wallpaperSettled: stage.useSceneBackdrop
        || (controller.wallpaperReady && (stage.wallpaperUrl === "" || wallImage.status === Image.Ready || wallImage.status === Image.Error))
    property bool showPassword: false

    // Light text for elements drawn directly over the darkened blurred wallpaper.
    readonly property color backdropText: "#EEEEEE"
    readonly property color backdropTextDim: Qt.rgba(1, 1, 1, 0.72)
    readonly property color backdropTextFaint: Qt.rgba(1, 1, 1, 0.55)

    // Power action waiting for its second press ("reboot" / "poweroff").
    property string armedPower: ""
    Timer {
        id: disarmTimer
        interval: 5000
        onTriggered: stage.armedPower = ""
    }

    // One plain sentence under the date: weather, next event time (never its title) and
    // the unread count, each only when enabled in Settings → Lock Screen.
    readonly property string glanceText: {
        const parts = [];
        if (LockConfig.showWeather && Weather.ready) {
            const desc = String(Weather.description || "");
            const t = Weather.formatTemp(Weather.tempC, true);
            parts.push(desc ? desc.charAt(0).toUpperCase() + desc.slice(1) + ", " + t : t);
        }
        const ev = CalendarEvents.nextUp;
        if (LockConfig.showNextEvent && ev) {
            const now = Time.date;
            const hm = d => Time.locale.toString(d, "HH:mm");
            const sameDay = (x, y) => x.getFullYear() === y.getFullYear() && x.getMonth() === y.getMonth() && x.getDate() === y.getDate();
            const tom = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            if (ev.allday && ev.start <= now) {}
            else if (ev.start <= now && ev.kind !== "task") parts.push("Event until " + hm(ev.end));
            else if (Math.round((ev.start - now) / 60000) < 60) parts.push("Next event in " + Math.max(1, Math.round((ev.start - now) / 60000)) + " min");
            else if (sameDay(ev.start, now)) parts.push("Next event at " + hm(ev.start));
            else if (sameDay(ev.start, tom)) parts.push("Next event tomorrow at " + hm(ev.start));
        }
        const n = stage.controller.unreadNotifCount;
        if (LockConfig.showNotifCount && n > 0) parts.push(n + (n === 1 ? " notification" : " notifications"));
        return parts.length ? parts.join(". ") + "." : "";
    }

    opacity: 0
    Component.onCompleted: {
        fadeIn.start();
        if (stage.isPrimaryScreen) passwordInput.forceActiveFocus();
    }

    Keys.onPressed: event => {
        if (!passwordInput.activeFocus) {
            passwordInput.forceActiveFocus();
            const hasMod = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) !== 0;
            if (!hasMod && event.text && event.text.length > 0
                && !/[\x00-\x1f\x7f]/.test(event.text)
                && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Escape) {
                passwordInput.insert(passwordInput.cursorPosition, event.text);
                stage.controller.clearError();
                stage.controller.notifyUserActivity();
                event.accepted = true;
            }
        }
    }

    NumberAnimation on opacity {
        id: fadeIn
        from: 0
        to: 1
        duration: Theme.animNormal
        easing.type: Easing.OutCubic
    }

    Connections {
        target: stage.controller
        function onClearInputs(): void {
            passwordInput.text = "";
            stage.showPassword = false;
        }
        function onAuthFailed(): void {
            shake.restart();
            passwordInput.forceActiveFocus();
        }
    }

    // ---- Background Wallpaper ----
    Rectangle {
        anchors.fill: parent
        color: Theme.bg
    }

    Item {
        id: wallSource
        anchors.fill: parent
        visible: false
        readonly property bool readyForEffect: stage.useSceneBackdrop ? true : (wallImage.status === Image.Ready)

        Image {
            id: wallImage
            anchors.fill: parent
            visible: !stage.useSceneBackdrop
            source: stage.useSceneBackdrop ? "" : stage.wallpaperUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            cache: false
            // Fixed decode resolution avoids a 1x1->full re-decode on initial Wayland surface configure
            // and decodes much faster since MultiEffect blurs it heavily anyway.
            sourceSize: Qt.size(1280, 800)
        }

        Loader {
            anchors.fill: parent
            active: stage.useSceneBackdrop
            sourceComponent: WallpaperScene {
                readonly property var info: stage.wallpaperInfo
                mode: String(info.mode ?? "solid")
                imageUrl: stage.wallpaperUrl
                fitMode: String(info.fitMode ?? "crop")
                animatedKind: String(info.animatedKind ?? "scene")
                isApngMedia: (mode === "animated" && Boolean(info.animatedFileIsApng))
                          || (mode === "image" && Boolean(info.singleImageIsApng))
                sceneId: String(info.sceneId ?? "aurora")
                paletteBg: info.paletteBg ?? "#111114"
                paletteC1: info.paletteC1 ?? "#FFAD00"
                paletteC2: info.paletteC2 ?? "#E06D1F"
                paletteC3: info.paletteC3 ?? "#4A588A"
                animSpeed: Number(info.animSpeed ?? 1.0)
                animIntensity: Number(info.animIntensity ?? 1.0)
                solidColor: String(info.solidColor ?? "#1B1B1B")
                solidVignette: info.solidVignette !== undefined ? Boolean(info.solidVignette) : true
                overlayEffect: String(info.overlayEffect ?? "none")
                overlayIntensity: Number(info.overlayIntensity ?? 0.85)
                overlaySpeed: Number(info.overlaySpeed ?? 1.0)
                blurAmount: 0
                dimAmount: 0
                paused: stage.controller.sleeping
            }
        }
    }

    MultiEffect {
        anchors.fill: wallSource
        source: wallSource
        visible: wallSource.readyForEffect
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 48
        blur: 1.0
        brightness: -0.15
        saturation: -0.05
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.shade, 0.22)
    }

    MouseArea {
        anchors.fill: parent
        onPressed: mouse => {
            passwordInput.forceActiveFocus();
            stage.controller.notifyUserActivity();
            mouse.accepted = false;
        }
    }

    // ---- Clock, date and glance line ----
    ColumnLayout {
        id: clockGroup
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(Theme.spaceXl, parent.height * 0.13)
        spacing: 0

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Time.format("HH:mm")
            font.pixelSize: 132
            font.weight: Font.ExtraLight
            font.letterSpacing: -3
            font.features: { "tnum": 1 }
            color: stage.backdropText
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            text: Time.format("dddd, MMMM d")
            font.pixelSize: 20
            color: stage.backdropText
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            Layout.maximumWidth: Math.min(640, stage.width - 64)
            visible: text !== ""
            text: stage.glanceText
            font.pixelSize: 15
            color: Qt.rgba(1, 1, 1, 0.78)
            elide: Text.ElideRight
        }

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Qt.rgba(0, 0, 0, 0.35)
            shadowBlur: 0.6
            shadowVerticalOffset: 2
        }
    }

    // ---- Status, top right: Caps Lock, keyboard layout, battery ----
    RowLayout {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 24
        anchors.rightMargin: 32
        spacing: 14

        RowLayout {
            visible: LockConfig.showCapsAndLayout && HyprSettings.capsLockOn
            spacing: 4
            Icon { icon: "keyboard_capslock"; size: 17; color: Theme.warning }
            StyledText { text: "Caps Lock"; font.pixelSize: 13; color: Theme.warning }
        }
        RowLayout {
            visible: LockConfig.showCapsAndLayout && HyprSettings.activeKeymap !== ""
            spacing: 4
            Icon { icon: "language"; size: 17; color: stage.backdropTextDim }
            StyledText { text: HyprSettings.activeKeymap; font.pixelSize: 13; color: stage.backdropTextDim }
            TapHandler { onTapped: HyprSettings.switchNextKeyboardLayout() }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
        RowLayout {
            visible: Battery.available
            spacing: 4
            Icon {
                icon: Battery.icon
                filled: true
                size: 17
                color: Battery.charging ? Theme.success
                     : Battery.percent < 0.20 ? Theme.warning
                     : stage.backdropTextDim
            }
            StyledText {
                text: Math.round(Battery.percent * 100) + "%"
                font.pixelSize: 13
                font.features: { "tnum": 1 }
                color: stage.backdropTextDim
            }
        }
    }

    // ---- Avatar, name, password pill, status line ----
    ColumnLayout {
        id: authCol
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(clockGroup.y + clockGroup.height + Theme.spaceL, parent.height - 150 - implicitHeight)
        spacing: 12

        Rectangle {
            id: avatarBadge
            property bool useFallback: false
            readonly property string targetSource: {
                if (!stage.wallpaperSettled || !LockConfig.avatarPath) return "";
                return useFallback ? LockConfig.avatarFallbackUrl : LockConfig.avatarThumbUrl;
            }
            Connections {
                target: LockConfig
                function onAvatarPathChanged() { avatarBadge.useFallback = false; }
                function onAvatarThumbUrlChanged() { avatarBadge.useFallback = false; }
            }

            Layout.alignment: Qt.AlignHCenter
            width: 64
            height: 64
            radius: 32
            color: Theme.mix(Theme.accent, "#FFFFFF", 0.1)

            ClippingRectangle {
                anchors.fill: parent
                radius: 32
                color: "transparent"
                visible: avatarImg.status === Image.Ready
                Image {
                    id: avatarImg
                    anchors.fill: parent
                    source: avatarBadge.targetSource
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    cache: false
                    sourceSize: Qt.size(128, 128)
                    onStatusChanged: {
                        if (status === Image.Error && !avatarBadge.useFallback && LockConfig.avatarFallbackUrl !== "") {
                            avatarBadge.useFallback = true;
                        }
                    }
                }
            }

            StyledText {
                visible: avatarImg.status !== Image.Ready
                anchors.centerIn: parent
                text: stage.controller.userInitial
                font.pixelSize: 26
                font.weight: Font.DemiBold
                color: Theme.fgOnAccent
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: (LockConfig.customGreeting && LockConfig.customGreeting.trim() !== "")
                ? LockConfig.customGreeting.trim()
                : (stage.controller.displayName ?? "")
            font.pixelSize: 16
            font.weight: Font.Medium
            color: stage.backdropText
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.4)
                shadowBlur: 0.5
            }
        }

        Item {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            width: 300
            height: 44

            Rectangle {
                id: inputPill
                anchors.centerIn: parent
                width: 300
                height: 44
                radius: 22
                color: Theme.alpha(Theme.bg, 0.62)
                border.width: 1
                border.color: stage.controller.errorText !== "" ? Theme.destructive
                            : (passwordInput.activeFocus && passwordInput.text.length > 0) || stage.controller.submittingPassword ? Theme.accentLine
                            : Theme.alpha("#FFFFFF", 0.12)

                Behavior on border.color { ColorAnimation { duration: Theme.animNormal } }

                SequentialAnimation {
                    id: shake
                    loops: 2
                    NumberAnimation { target: inputPill; property: "anchors.horizontalCenterOffset"; to: -10; duration: 45 }
                    NumberAnimation { target: inputPill; property: "anchors.horizontalCenterOffset"; to: 10; duration: 90 }
                    NumberAnimation { target: inputPill; property: "anchors.horizontalCenterOffset"; to: 0; duration: 45 }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 4
                    spacing: 6

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        TextInput {
                            id: passwordInput
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.text
                            selectionColor: Theme.accent
                            selectedTextColor: Theme.fgOnAccent
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.letterSpacing: stage.showPassword ? 0 : 2
                            echoMode: stage.showPassword ? TextInput.Normal : TextInput.Password
                            passwordCharacter: "•"
                            clip: true
                            selectByMouse: false
                            readOnly: stage.controller.submittingPassword

                            onActiveFocusChanged: if (!activeFocus) stage.showPassword = false

                            onTextEdited: {
                                stage.controller.clearError();
                                stage.controller.notifyUserActivity();
                            }

                            Keys.onPressed: event => {
                                // Block clipboard paste/copy/cut on the lock screen to prevent
                                // clipboard exfiltration while locked or leaking the password to cliphist.
                                const isCtrlShiftV = (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_V;
                                const isShiftIns = (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert;
                                if (event.matches(StandardKey.Paste)
                                    || event.matches(StandardKey.Copy)
                                    || event.matches(StandardKey.Cut)
                                    || isCtrlShiftV
                                    || isShiftIns) {
                                    event.accepted = true;
                                    return;
                                }
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    event.accepted = true;
                                    if (!event.isAutoRepeat && !stage.controller.submittingPassword) {
                                        stage.controller.submitPassword(passwordInput.text);
                                    }
                                } else if (event.key === Qt.Key_Escape) {
                                    event.accepted = true;
                                    if (stage.controller.submittingPassword) {
                                        stage.controller.cancelSubmit();
                                    } else {
                                        stage.controller.clearInputs();
                                    }
                                    stage.controller.clearError();
                                    stage.armedPower = "";
                                }
                            }

                            // Swallow middle-click primary-selection paste without blocking left clicks.
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.MiddleButton
                                onPressed: mouse => mouse.accepted = true
                            }
                        }

                        Timer {
                            id: showPasswordTimer
                            interval: 5000
                            repeat: false
                            running: stage.showPassword
                            onTriggered: stage.showPassword = false
                        }

                        StyledText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: passwordInput.text.length === 0
                            text: stage.controller.sleeping ? "Locked"
                                : stage.controller.submittingPassword ? "Unlocking…"
                                : "Password"
                            color: Theme.textFaint
                            font.pixelSize: 15
                            elide: Text.ElideRight
                        }
                    }

                    IconButton {
                        visible: passwordInput.text.length > 0 && !stage.controller.submittingPassword
                        icon: stage.showPassword ? "visibility_off" : "visibility"
                        iconSize: 18
                        onClicked: {
                            stage.showPassword = !stage.showPassword;
                            passwordInput.forceActiveFocus();
                        }
                    }

                    // Submit, or retry the face scan while the field is empty.
                    IconButton {
                        visible: passwordInput.text.length > 0 || stage.controller.submittingPassword
                                 || (stage.controller.effectiveHowdy && !stage.controller.faceScanning)
                        enabled: !stage.controller.submittingPassword
                        implicitWidth: 36
                        implicitHeight: 36
                        highlighted: passwordInput.text.length > 0 || stage.controller.submittingPassword
                        icon: stage.controller.submittingPassword ? "hourglass_top"
                            : passwordInput.text.length > 0 ? "arrow_forward" : "face"
                        iconSize: 19
                        onClicked: {
                            if (passwordInput.text.length > 0) {
                                stage.controller.submitPassword(passwordInput.text);
                            } else {
                                stage.controller.retryFaceScan();
                                passwordInput.forceActiveFocus();
                            }
                        }
                    }
                }
            }
        }

        // Status line: errors, face scan, power confirmation.
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredHeight: 20
            spacing: 6
            readonly property string msg: stage.armedPower === "reboot" ? "Press restart again to confirm"
                : stage.armedPower === "poweroff" ? "Press shut down again to confirm"
                : stage.controller.errorText !== "" ? stage.controller.errorText
                : (stage.controller.faceScanning && passwordInput.text.length === 0) ? "Looking for your face, or type your password"
                : ""
            readonly property bool bad: stage.armedPower !== "" || stage.controller.errorText !== ""
            opacity: msg !== "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }

            Icon {
                id: statusIcon
                visible: parent.msg !== ""
                icon: stage.armedPower !== "" ? "warning" : stage.controller.errorText !== "" ? "error" : "face"
                size: 16
                color: parent.bad ? Theme.destructive : stage.backdropTextDim
                SequentialAnimation on opacity {
                    running: stage.controller.faceScanning && stage.armedPower === ""
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.4; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.4; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) statusIcon.opacity = 1.0
                }
            }
            StyledText {
                text: parent.msg
                font.pixelSize: 13
                color: parent.bad ? Theme.destructive : stage.backdropTextDim
            }
        }
    }

    // ---- Bottom left: now playing (pause only while locked) ----
    RowLayout {
        id: mediaRow
        readonly property var player: Media.active
        readonly property string trackTitle: player?.trackTitle ?? ""
        readonly property bool canStopMedia: Media.playing && Boolean(player?.canPause || player?.canControl)
        visible: player !== null && trackTitle !== ""
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: 32
        anchors.bottomMargin: 26
        spacing: 12

        ColumnLayout {
            spacing: 0
            StyledText {
                Layout.maximumWidth: 320
                text: mediaRow.trackTitle
                font.pixelSize: 14
                font.weight: Font.Medium
                color: stage.backdropText
                elide: Text.ElideRight
            }
            StyledText {
                Layout.maximumWidth: 320
                visible: text !== ""
                text: mediaRow.player?.trackArtist ?? ""
                font.pixelSize: 12
                color: stage.backdropTextDim
                elide: Text.ElideRight
            }
        }
        LockIconButton {
            visible: mediaRow.canStopMedia
            icon: "pause"
            filled: true
            onClicked: Media.pause()
        }
    }

    // ---- Bottom right: suspend, restart, shut down (restart/shut down press twice) ----
    RowLayout {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 24
        anchors.bottomMargin: 26
        spacing: 4

        LockIconButton {
            icon: "bedtime"
            onClicked: { stage.armedPower = ""; stage.controller.suspendSystem(); }
        }
        LockIconButton {
            visible: LockConfig.showPowerActions
            icon: "restart_alt"
            armed: stage.armedPower === "reboot"
            onClicked: {
                if (armed) Quickshell.execDetached(["systemctl", "reboot"]);
                else { stage.armedPower = "reboot"; disarmTimer.restart(); }
            }
        }
        LockIconButton {
            visible: LockConfig.showPowerActions
            icon: "power_settings_new"
            armed: stage.armedPower === "poweroff"
            onClicked: {
                if (armed) Quickshell.execDetached(["systemctl", "poweroff"]);
                else { stage.armedPower = "poweroff"; disarmTimer.restart(); }
            }
        }
    }
}
