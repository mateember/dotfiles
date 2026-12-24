import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs
import qs.services

// Compact now-playing row: cover, title, artist, a thin progress line, previous / play-pause / next.
// Used in the quick settings panel and the notification center. Hidden without a player.
Rectangle {
    id: root

    readonly property MprisPlayer player: Media.active
    readonly property bool hasProgress: !!player && (player.lengthSupported ?? false) && player.length > 0

    visible: !!player
    Layout.fillWidth: true
    implicitHeight: 44 + 2 * 10
    radius: Theme.radiusM
    color: Theme.component

    // MPRIS does not push position updates; poll while visible and playing.
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && root.hasProgress && Media.playing
        onTriggered: root.player?.positionChanged()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 8
        spacing: 10

        ClippingRectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 44
            implicitHeight: 44
            radius: 10
            color: Theme.componentHover
            Image {
                id: artImg
                anchors.fill: parent
                source: Media.artUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 88
                sourceSize.height: 88
            }
            Icon {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                icon: "music_note"
                size: 22
                color: Theme.textDim
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            StyledText {
                Layout.fillWidth: true
                text: root.player?.trackTitle || root.player?.identity || ""
                font.pixelSize: 14
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                // Artist, or the player's name when the track has a title but no artist.
                text: {
                    const artist = root.player?.trackArtist || "";
                    const app = root.player?.identity || "";
                    if (artist && app) return artist + " · " + app;
                    return artist || (root.player?.trackTitle ? app : "");
                }
                color: Theme.textFaint
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Rectangle {
                visible: root.hasProgress
                Layout.fillWidth: true
                Layout.topMargin: 7
                implicitHeight: 3
                radius: 1.5
                color: Theme.alpha(Theme.text, 0.14)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (root.player?.position ?? 0) / Math.max(1, root.player?.length ?? 1)))
                    height: parent.height
                    radius: parent.radius
                    color: Theme.textDim
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignVCenter
            spacing: 2
            IconButton { icon: "skip_previous"; filled: true; iconSize: 20; enabled: root.player?.canGoPrevious ?? false; onClicked: Media.previous() }
            IconButton {
                icon: Media.playing ? "pause" : "play_arrow"
                filled: true
                tonal: true
                iconSize: 20
                enabled: root.player?.canTogglePlaying ?? false
                onClicked: Media.togglePlaying()
            }
            IconButton { icon: "skip_next"; filled: true; iconSize: 20; enabled: root.player?.canGoNext ?? false; onClicked: Media.next() }
        }
    }
}
