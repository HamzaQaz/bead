pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.Mpris
import qs.components
import qs.config
import qs.services

// Now playing, big: the cover over a blurred copy of itself filling the card, title,
// artist and album, a seekable progress bar, controls with shuffle/loop, and
// chips to switch between players when several are running.
Item {
    id: root
    property var player   // an MprisPlayer, or demo mode's made-up one
    signal pick(MprisPlayer p)

    // a track change: the words slide out to the left, swap, and come in from
    // the right (the cover crossfades on its own)
    readonly property string trackKey: (player?.trackTitle ?? "") + "\u0001" + (player?.trackArtist ?? "")
    property string title: player?.trackTitle || "Nothing playing"
    property string artist: player?.trackArtist ?? ""
    property string album: player?.trackAlbum ?? ""
    property real textX: 0
    property real textOp: 1
    onTrackKeyChanged: trackSwap.restart()
    SequentialAnimation {
        id: trackSwap
        ParallelAnimation {
            NumberAnimation { target: root; property: "textX"; to: -10; duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
            NumberAnimation { target: root; property: "textOp"; to: 0; duration: Motion.ms(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
        }
        ScriptAction { script: { root.title = root.player?.trackTitle || "Nothing playing"; root.artist = root.player?.trackArtist ?? ""; root.album = root.player?.trackAlbum ?? ""; root.textX = 12; } }
        ParallelAnimation {
            NumberAnimation { target: root; property: "textX"; to: 0; duration: Motion.panel; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
            NumberAnimation { target: root; property: "textOp"; to: 1; duration: Motion.panel; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
        }
    }

    Card {
        id: card
        anchors.fill: parent
        clip: true

        // the cover, as the whole background
        CoverBackdrop { anchors.fill: parent; radius: card.radius; source: root.player?.trackArtUrl ?? ""; blur: 0.55; veil: 0.4 }

        Row {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 26

            Art {
                id: art
                width: parent.height
                height: parent.height
                radius: 20
                source: root.player?.trackArtUrl ?? ""
                // breathes in a little while paused
                scale: root.player?.isPlaying ? 1 : 0.93
                Behavior on scale { enabled: Motion.moves; SpringAnimation { spring: 3.5; damping: 0.28; epsilon: 0.002 } }
            }

            Column {
                width: parent.width - art.width - 26
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                Row {
                    spacing: 6
                    visible: !Demo.on && Mpris.players.values.length > 1
                    Repeater {
                        model: Mpris.players.values
                        Rectangle {
                            id: chip
                            required property MprisPlayer modelData
                            readonly property bool current: modelData === root.player
                            readonly property bool focusStop: true
                            function focusPress(): void { root.pick(chip.modelData); }
                            width: chipText.implicitWidth + 20
                            height: 24
                            radius: 12
                            color: Qt.alpha(Theme.text, current ? 0.16 : chipMa.containsMouse ? 0.1 : 0.05)
                            Behavior on color { ColorAnimation { duration: Motion.fade(150); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            Label {
                                id: chipText
                                anchors.centerIn: parent
                                font.pixelSize: Theme.caption
                                font.letterSpacing: Theme.track(Theme.caption)
                                font.weight: Font.Medium
                                color: chip.current ? Theme.text : Theme.subtext
                                text: chip.modelData.identity
                            }
                            MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(chip.modelData) }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 6
                    transform: Translate { x: root.textX }
                    opacity: root.textOp
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        font.family: Theme.font
                        font.pixelSize: Theme.heading
                        font.letterSpacing: Theme.track(Theme.heading)
                        font.weight: Font.DemiBold
                        color: Theme.text
                        text: root.title
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        font.family: Theme.font
                        font.pixelSize: Theme.body
                        color: Theme.text
                        opacity: 0.85
                        text: root.artist
                    }
                    Label {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.album
                    }
                }
                Item { width: 1; height: 8 }
                Progress { width: parent.width; player: root.player; barHeight: 5; visible: (root.player?.length ?? 0) > 0 }
                Item { width: 1; height: 4 }
                Controls { anchors.horizontalCenter: parent.horizontalCenter; player: root.player; size: 50; extras: true; visible: root.player !== null }
                Item { width: 1; height: 6 }
                // the player's own volume (MPRIS), when it has one
                Row {
                    visible: root.player?.volumeSupported ?? false
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 280)
                    spacing: 10
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property real v: root.player?.volume ?? 0
                        name: v <= 0.001 ? "volume_off" : v < 0.5 ? "volume_down" : "volume_up"
                        ref: "volume_up"
                        size: 16
                        fill: 1
                        color: Theme.subtext
                    }
                    Slider {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 26 - 40
                        value: root.player?.volume ?? 0
                        onMoved: v => { if (root.player) root.player.volume = v; }
                        onNudged: d => { if (root.player) root.player.volume = Math.max(0, Math.min(1, root.player.volume + d * 0.05)); }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30
                        horizontalAlignment: Text.AlignRight
                        font.pixelSize: Theme.caption
                        font.letterSpacing: Theme.track(Theme.caption)
                        font.features: { "tnum": 1 }
                        text: Math.round((root.player?.volume ?? 0) * 100) + "%"
                    }
                }
            }
        }
    }
}
