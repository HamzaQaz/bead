import QtQuick
import QtQuick.Effects
import qs.components
import qs.config

// Rounded album art with a music-note placeholder. A new cover loads behind
// the old one and fades in over it (with a small settle) once it's ready, so
// a track change never flashes empty.
Item {
    id: root
    property url source: ""
    property real radius: 12
    // the cover in front is loaded (the other layer may still hold the last track's)
    readonly property bool ready: String(source) !== "" && (frontA ? a : b).status === Image.Ready

    // which layer is in front; the other loads the next cover
    property bool frontA: true
    Component.onCompleted: a.source = source // the first cover, straight in
    onSourceChanged: {
        const back = frontA ? b : a;
        if (String((frontA ? a : b).source) === String(source)) return;
        // no cover: the last one fades away and the note shows, not a stale cover
        if (String(source) === "") { back.source = ""; frontA = !frontA; return; }
        // the back one may hold this cover already (going back to the one
        // before): its status won't change, so bring it forward now
        if (String(back.source) === String(source) && back.status === Image.Ready) { frontA = !frontA; return; }
        back.source = source;
    }

    Rectangle { anchors.fill: parent; radius: root.radius; color: Qt.alpha(Theme.text, 0.08) }
    Rectangle { id: mask; anchors.fill: parent; radius: root.radius; visible: false; layer.enabled: true }

    component Layer: Item {
        id: layerItem
        property alias source: img.source
        property alias status: img.status
        property bool front: false
        anchors.fill: parent
        z: front ? 1 : 0
        opacity: front ? 1 : 0
        scale: front ? 1 : 1.04
        Behavior on opacity { NumberAnimation { duration: Motion.fade(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
        Behavior on scale { NumberAnimation { duration: Motion.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
        Image {
            id: img
            anchors.fill: parent
            sourceSize: Qt.size(400, 400)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        MultiEffect { anchors.fill: parent; source: img; maskEnabled: true; maskSource: mask; visible: img.status === Image.Ready }
    }
    Layer {
        id: a
        front: root.frontA
        onStatusChanged: if (status === Image.Ready && !front && String(source) === String(root.source)) root.frontA = true
    }
    Layer {
        id: b
        front: !root.frontA
        onStatusChanged: if (status === Image.Ready && !front && String(source) === String(root.source)) root.frontA = false
    }

    Icon { anchors.centerIn: parent; visible: !root.ready; name: "music_note"; size: Math.min(root.width, root.height) * 0.38; color: Theme.subtext }
}
