import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs
import qs.components
import qs.services

// MPRIS media. Click opens the player popup, right or middle click toggles play/pause.
BarButton {
    id: root

    active: pop.open
    opacity: Media.active ? 1 : 0.5
    tooltip: Media.active && Media.active.trackTitle ? ((Media.active.trackArtist ? (Media.active.trackArtist + " – ") : "") + Media.active.trackTitle) : "Media Player"
    tooltipSubtext: Media.active ? "Right-click to play/pause" : "Nothing playing"
    onClicked: button => button === Qt.LeftButton ? pop.toggle() : Media.togglePlaying()

    Icon { icon: Media.playing ? "pause" : "play_arrow"; filled: true }

    Popup {
        id: pop
        name: "media"
        anchorItem: root
        contentWidth: 340

        contentComponent: Component {
            ColumnLayout {
                id: mediaContent
                spacing: Theme.spaceXs
                readonly property MprisPlayer player: Media.active

                // MPRIS position isn't pushed; poll only while popup is instantiated and playing.
                Timer {
                    interval: 1000
                    repeat: true
                    running: pop.open && Media.playing
                    onTriggered: mediaContent.player?.positionChanged()
                }

                StyledText {
                    visible: !mediaContent.player
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Nothing is playing"
                    color: Theme.textDim
                }

                RowLayout {
                    visible: !!mediaContent.player
                    Layout.fillWidth: true
                    spacing: Theme.spaceS

                    ClippingRectangle {
                        implicitWidth: 72
                        implicitHeight: 72
                        radius: Theme.radiusS
                        color: Theme.component
                        Image {
                            anchors.fill: parent
                            source: mediaContent.player?.trackArtUrl ?? ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 144
                            sourceSize.height: 144
                        }
                        Icon {
                            anchors.centerIn: parent
                            visible: !(mediaContent.player?.trackArtUrl)
                            icon: "music_note"
                            size: 32
                            color: Theme.textDim
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            text: mediaContent.player?.trackTitle || mediaContent.player?.identity || "Nothing is playing"
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: mediaContent.player?.trackArtist || ""
                            color: Theme.textDim
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: mediaContent.player?.identity ?? ""
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textDim
                            elide: Text.ElideRight
                        }
                    }
                }

                ColumnLayout {
                    visible: !!mediaContent.player && (mediaContent.player?.lengthSupported ?? false) && mediaContent.player.length > 0
                    Layout.fillWidth: true
                    spacing: 0
                    StyledSlider {
                        Layout.fillWidth: true
                        to: Math.max(1, mediaContent.player?.length ?? 1)
                        value: mediaContent.player?.position ?? 0
                        enabled: mediaContent.player?.canSeek ?? false
                        onMoved: v => { if (mediaContent.player) mediaContent.player.position = v; }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        StyledText { text: Media.formatTime(mediaContent.player?.position ?? 0); font.pixelSize: Theme.fontSizeSmall; color: Theme.textDim }
                        Item { Layout.fillWidth: true }
                        StyledText { text: Media.formatTime(mediaContent.player?.length ?? 0); font.pixelSize: Theme.fontSizeSmall; color: Theme.textDim }
                    }
                }

                RowLayout {
                    visible: !!mediaContent.player
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Theme.spaceS
                    IconButton { icon: "skip_previous"; filled: true; enabled: mediaContent.player?.canGoPrevious ?? false; onClicked: Media.previous() }
                    IconButton {
                        icon: Media.playing ? "pause" : "play_arrow"
                        filled: true
                        highlighted: true
                        implicitWidth: 44
                        implicitHeight: 44
                        iconSize: 26
                        onClicked: Media.togglePlaying()
                    }
                    IconButton { icon: "skip_next"; filled: true; enabled: mediaContent.player?.canGoNext ?? false; onClicked: Media.next() }
                }

                ListItem {
                    visible: mediaContent.player?.canRaise ?? false
                    icon: "open_in_new"
                    text: "Open " + (mediaContent.player?.identity ?? "player")
                    onClicked: { mediaContent.player?.raise(); pop.close(); }
                }

                Separator { visible: Media.players.length > 1 }

                Repeater {
                    model: Media.players.length > 1 ? Media.players : []
                    delegate: ListItem {
                        required property MprisPlayer modelData
                        icon: modelData.isPlaying ? "graphic_eq" : "music_note"
                        text: modelData.identity
                        subtext: modelData.trackTitle
                        highlighted: modelData === Media.active
                        onClicked: Media.selected = modelData
                    }
                }
            }
        }
    }
}
