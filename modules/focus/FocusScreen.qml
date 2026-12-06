pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.config
import qs.services
import "../../services/pomodoro.js" as P

// The focus screen: services/Pomodoro.qml's session, on the second screen.
// Calm on purpose: one ring that drains as the minutes go, the time in light
// numerals, the round, and nothing that moves on its own except the ring.
// During focus it covers the whole screen above every window and the only
// control is a hold to end early (2.5 s, so it's never a slip); after,
// a break you can leave at any time.
Scope {
    id: root

    // up while there's a session, and a moment after, to fade out
    property bool up: Pomodoro.active
    property bool leaving: false
    onUpChanged: if (!up) { leaving = true; gone.restart(); }
    Timer { id: gone; interval: Motion.ms(420) + 40; onTriggered: root.leaving = false }

    LazyLoader {
        active: (root.up || root.leaving) && !!Quickshell.screens.find(x => x.name === (Pomodoro.screen || root.lastScreen))
        PanelWindow {
            id: win
            screen: Quickshell.screens.find(x => x.name === (Pomodoro.screen || root.lastScreen)) ?? null
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "bead-focus"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            FocusContent { anchors.fill: parent; shown: root.up }
        }
    }
    // the screen it was on, for the fade out after the session's gone
    property string lastScreen: ""
    Connections { target: Pomodoro; function onScreenChanged() { if (Pomodoro.screen) root.lastScreen = Pomodoro.screen; } }
    Component.onCompleted: if (Pomodoro.screen) lastScreen = Pomodoro.screen

    component FocusContent: Item {
        id: fc
        property bool shown: false
        // arriving: the backdrop fades up, then the ring, the time and the controls
        // settle in one after another (scale .97 and opacity, never from nothing)
        property bool entered: false
        Component.onCompleted: Qt.callLater(() => fc.entered = true)
        readonly property bool on: entered && shown

        readonly property bool breaking: Pomodoro.phase === "break"
        readonly property bool done: Pomodoro.phase === "done"
        readonly property color hue: breaking || done ? Theme.tone("success") : Theme.tone("action")
        // the wash follows the phase slowly: no jump at the end of a block
        property color wash: Qt.alpha(hue, 0.07)
        Behavior on wash { ColorAnimation { duration: Motion.fade(1200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }

        // the backdrop: near-black with the faintest wash of the session's colour from below
        Rectangle {
            anchors.fill: parent
            opacity: fc.on ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.fade(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.darker(Theme.frame, 1.6) }
                GradientStop { position: 1; color: Qt.tint(Qt.darker(Theme.frame, 1.6), fc.wash) }
            }
        }

        // ── the time of day it ends, quietly at the top ──
        Text {
            id: ends
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.12
            font.family: Theme.font; font.pixelSize: Theme.title; font.letterSpacing: Theme.track(Theme.title)
            color: Theme.subtext
            text: fc.done ? "Ready when you are" : "Until " + Qt.formatTime(new Date(Pomodoro.now + Pomodoro.remaining), "h:mm")
            opacity: fc.on ? 1 : 0
            scale: fc.on || !Motion.moves ? 1 : 0.97
            Behavior on opacity { Rise { at: 0 } }
            Behavior on scale { Rise { at: 0 } }
        }

        // ── the ring ──
        Item {
            id: ring
            readonly property real d: Math.min(parent.width * 0.74, 640)
            width: d; height: d
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -parent.height * 0.04
            opacity: fc.on ? 1 : 0
            scale: fc.on || !Motion.moves ? 1 : 0.97
            Behavior on opacity { Rise { at: 1 } }
            Behavior on scale { Rise { at: 1 } }

            // how much is left, drawn as an arc that drains clockwise. It
            // eases across each second (linear: constant motion), and jumps
            // back without sweeping when a new block starts
            property real rest: fc.done ? 0 : 1 - Pomodoro.progress
            property real shownLeft: rest
            onRestChanged: {
                if (rest > shownLeft + 0.01) { drain.enabled = false; shownLeft = rest; drain.enabled = true; }
                else shownLeft = rest;
            }
            Behavior on shownLeft { id: drain; NumberAnimation { duration: Motion.moves ? 1000 : 1; easing.type: Easing.Linear } }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath { // the track
                    fillColor: "transparent"
                    strokeColor: Qt.alpha(Theme.text, 0.06)
                    strokeWidth: 6
                    PathAngleArc { centerX: ring.d / 2; centerY: ring.d / 2; radiusX: ring.d / 2 - 6; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath { // what's left
                    fillColor: "transparent"
                    strokeColor: Qt.alpha(fc.hue, 0.85)
                    Behavior on strokeColor { ColorAnimation { duration: Motion.fade(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                    strokeWidth: 6
                    capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: ring.d / 2; centerY: ring.d / 2; radiusX: ring.d / 2 - 6; radiusY: radiusX; startAngle: -90; sweepAngle: 360 * ring.shownLeft }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 10
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Theme.font; font.pixelSize: Theme.title; font.letterSpacing: Theme.track(Theme.title); font.weight: Font.Medium
                    color: Theme.subtext
                    text: P.caption(Pomodoro.s)
                }
                // read every second, so it never animates: tabular figures keep it still
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Theme.font; font.pixelSize: Math.round(ring.d * 0.2); font.weight: Font.Light
                    font.letterSpacing: -Math.round(ring.d * 0.2) * 0.03
                    font.features: { "tnum": 1 }
                    color: Theme.text
                    text: fc.done ? "Done" : P.clock(Pomodoro.remaining)
                }
                // the rounds in this set of four
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    topPadding: 6
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            readonly property int round: Pomodoro.s ? (Pomodoro.s.round - 1) % 4 : 0
                            readonly property bool full: index < round || (index === round && Pomodoro.phase !== "focus")
                            width: 8; height: 8; radius: 4
                            color: full ? fc.hue : Qt.alpha(Theme.text, index === round ? 0.35 : 0.12)
                            Behavior on color { ColorAnimation { duration: Motion.fade(600); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                        }
                    }
                }
            }
        }

        // ── the controls, low on the screen ──
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.8
            width: parent.width; height: 52
            opacity: fc.on ? 1 : 0
            scale: fc.on || !Motion.moves ? 1 : 0.97
            Behavior on opacity { Rise { at: 2 } }
            Behavior on scale { Rise { at: 2 } }

            // focus: the hold to end early. The fill creeps across over 2.5 s
            // (linear: you're deciding); let go and it slides back fast
            Rectangle {
                id: hold
                visible: Pomodoro.phase === "focus"
                anchors.centerIn: parent
                width: 232; height: 48; radius: 24
                color: Qt.alpha(Theme.text, holdMa.containsMouse ? 0.08 : 0.05)
                Behavior on color { ColorAnimation { duration: Motion.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                clip: true
                scale: holdMa.pressed ? 0.97 : 1
                Behavior on scale { PressAnimation {} }
                Rectangle {
                    id: fill
                    width: parent.width; height: parent.height
                    color: Qt.alpha(Theme.tone("error"), 0.22)
                    x: -width
                }
                // always 2.5 s, motion setting or not: it's a safeguard, not decoration
                NumberAnimation {
                    id: fillIn
                    target: fill; property: "x"; to: 0
                    duration: Math.max(1, 2500 * -fill.x / fill.width)
                    easing.type: Easing.Linear
                    onFinished: if (holdMa.pressed) Pomodoro.endEarly()
                }
                NumberAnimation {
                    id: fillOut
                    target: fill; property: "x"; to: -fill.width
                    duration: Motion.ms(200)
                    easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out
                }
                Text {
                    anchors.centerIn: parent
                    font.family: Theme.font; font.pixelSize: Theme.body; font.letterSpacing: Theme.track(Theme.body); font.weight: Font.Medium
                    color: holdMa.pressed ? Theme.text : Theme.subtext
                    text: holdMa.pressed ? "Keep holding…" : "Hold to end early"
                }
                MouseArea {
                    id: holdMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onPressed: { fillOut.stop(); fillIn.restart(); }
                    onReleased: { fillIn.stop(); fillOut.restart(); }
                    onCanceled: { fillIn.stop(); fillOut.restart(); }
                }
            }

            // a break, or after it: carry on, or call it a day
            Row {
                visible: Pomodoro.phase !== "focus"
                anchors.centerIn: parent
                spacing: 12
                Pressable {
                    accent: true; glyph: "play_arrow"
                    text: fc.breaking ? "Focus again now" : "Next round"
                    onHit: Pomodoro.again()
                }
                Pressable { text: "Finish"; onHit: Pomodoro.finish() }
            }
        }
    }

    // one step of the entrance: each settles 60 ms after the one before;
    // leaving, they all go together and quicker
    component Rise: SequentialAnimation {
        id: rs
        property int at: 0
        PauseAnimation { duration: root.up ? Motion.ms(120 + rs.at * 60) : 0 }
        NumberAnimation { duration: root.up ? Motion.fade(500) : Motion.fade(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
    }

    component Pressable: Rectangle {
        id: pb
        property string text: ""
        property string glyph: ""
        property bool accent: false
        signal hit()
        width: pr.implicitWidth + 40; height: 48; radius: 24
        color: accent ? Qt.alpha(Theme.tone("success"), pma.containsMouse ? 0.3 : 0.22) : Qt.alpha(Theme.text, pma.containsMouse ? 0.08 : 0.05)
        Behavior on color { ColorAnimation { duration: Motion.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
        scale: pma.pressed ? 0.97 : 1
        Behavior on scale { PressAnimation {} }
        Row {
            id: pr; anchors.centerIn: parent; spacing: 8
            Icon { visible: pb.glyph !== ""; anchors.verticalCenter: parent.verticalCenter; name: pb.glyph; size: 20; fill: 1; color: pb.accent ? Theme.tone("success") : Theme.text }
            Text { anchors.verticalCenter: parent.verticalCenter; font.family: Theme.font; font.pixelSize: Theme.body; font.letterSpacing: Theme.track(Theme.body); font.weight: Font.Medium; color: pb.accent ? Theme.tone("success") : Theme.text; text: pb.text }
        }
        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pb.hit() }
    }
}
