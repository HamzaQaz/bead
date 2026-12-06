import QtQuick
import qs.config

// Apple's scroll edge effect: where a list runs on past its edge, the content
// fades into the surface instead of being cut off by a hard line. Only on the
// side where there's more to scroll to, and it follows the scroll 1:1 (no
// animation). Put it next to the list (it attaches itself on top):
//   EdgeFade { target: list }                      // on the frame / island
//   EdgeFade { target: scroller; color: Theme.frame } // on a window
Item {
    id: f
    required property Flickable target
    property color color: Theme.frameFill
    property real size: 22

    parent: target
    anchors.fill: parent
    z: 100
    enabled: false   // never takes a click or a scroll

    // a ListView only estimates the rows it hasn't built, so trust its own
    // "at the top / bottom" first: no fade there, however the sums come out
    readonly property real above: !target || target.atYBeginning ? 0 : Math.max(0, target.contentY - target.originY)
    readonly property real below: !target || target.atYEnd ? 0 : Math.max(0, target.contentHeight - target.height - (target.contentY - target.originY))

    Rectangle {
        width: parent.width
        height: Math.min(f.size, f.height / 3)
        opacity: Math.min(1, f.above / f.size)
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 0; color: f.color }
            GradientStop { position: 1; color: Qt.alpha(f.color, 0) }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: Math.min(f.size, f.height / 3)
        opacity: Math.min(1, f.below / f.size)
        visible: opacity > 0
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.alpha(f.color, 0) }
            GradientStop { position: 1; color: f.color }
        }
    }
}
