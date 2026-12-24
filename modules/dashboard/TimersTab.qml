pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.components
import qs.config
import qs.services

// Timers and the stopwatch. On the left a dial to set one (drag round it or
// scroll; past an hour in 5-minute steps), an optional name, presets and the
// stopwatch. On the right a focus session (Pomodoro), then everything running, each with pause / resume (a
// morphing play/pause), +1 min or lap, and stop; laps under the stopwatch.
Row {
    id: root
    spacing: 16

    // ── quick start: a dial you turn (drag round it, or scroll), presets ──
    Card {
        id: quick
        width: 420
        height: parent.height

        // minutes on the dial: 1–60 in single minutes, then 5-minute steps to 2 h
        property int mins: 5
        function nudge(d: int): void {
            const step = mins >= 60 && d > 0 || mins > 60 ? 5 : 1;
            mins = Math.max(1, Math.min(120, mins + d * step));
        }
        function start(): void { Countdown.startTimer(mins * 60000, nameField.text.trim()); nameField.text = ""; startPop.restart(); }

        Item {
            id: dial
            // a keyboard stop: Left/Right turn it, Return starts
            readonly property bool focusStop: true
            function focusAdjust(dir: int): void { quick.nudge(dir); }
            function focusPress(): void { quick.start(); }
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            width: 172; height: 172
            // what the ring shows: the minutes within the hour, eased
            property real shown: quick.mins > 60 ? 1 : quick.mins / 60
            Behavior on shown { enabled: Motion.moves; SpringAnimation { spring: 4; damping: 0.4; epsilon: 0.001 } }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Qt.alpha(Theme.text, 0.08)
                    strokeWidth: 12
                    fillColor: "transparent"
                    PathAngleArc { centerX: 86; centerY: 86; radiusX: 74; radiusY: 74; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath {
                    strokeColor: Theme.tone("action")
                    strokeWidth: 12
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 86; centerY: 86; radiusX: 74; radiusY: 74; startAngle: -90; sweepAngle: Math.max(0.5, 360 * dial.shown) }
                }
                // past an hour: a second, inner lap
                ShapePath {
                    strokeColor: Qt.alpha(Theme.tone("action"), 0.55)
                    strokeWidth: 5
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 86; centerY: 86; radiusX: 60; radiusY: 60; startAngle: -90; sweepAngle: quick.mins > 60 ? 360 * (quick.mins - 60) / 60 : 0 }
                }
            }
            // twelve ticks inside the ring, like a clock
            Repeater {
                model: 12
                Item {
                    required property int index
                    x: 86; y: 86
                    rotation: index * 30
                    Rectangle {
                        x: -1
                        y: -50
                        width: 2; height: parent.index % 3 === 0 ? 7 : 4; radius: 1
                        color: Qt.alpha(Theme.text, parent.index % 3 === 0 ? 0.35 : 0.16)
                    }
                }
            }
            // the knob at the end of the arc
            Rectangle {
                readonly property real a: (dial.shown * 360 - 90) * Math.PI / 180
                x: 86 + Math.cos(a) * 74 - width / 2
                y: 86 + Math.sin(a) * 74 - height / 2
                width: turn.pressed ? 24 : 20; height: width; radius: width / 2
                color: Theme.text
                border.width: 4
                border.color: Theme.tone("action")
                Behavior on width { PressAnimation {} }
            }
            Column {
                anchors.centerIn: parent
                Text {
                    id: minsText
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.family: Theme.font
                    font.pixelSize: 34
                    font.letterSpacing: Theme.track(34)
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                    color: Theme.text
                    text: quick.mins >= 60 ? Math.floor(quick.mins / 60) + ":" + String(quick.mins % 60).padStart(2, "0") : quick.mins
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.pixelSize: Theme.caption
                    font.letterSpacing: Theme.track(Theme.caption)
                    text: quick.mins >= 60 ? "hours" : quick.mins === 1 ? "minute" : "minutes"
                }
            }
            MouseArea {
                id: turn
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                property real last: -1
                // angle from 12 o'clock, 0–60 "minutes"; past the top keeps going
                function at(x: real, y: real): real {
                    let a = Math.atan2(x - 86, -(y - 86)) * 180 / Math.PI;
                    if (a < 0) a += 360;
                    return a / 6;
                }
                onPressed: e => last = at(e.x, e.y)
                // one turn is 60 minutes; whole minutes apply as you go
                onPositionChanged: e => {
                    if (!pressed) return;
                    const now = at(e.x, e.y);
                    let d = now - last;
                    if (d > 30) d -= 60; else if (d < -30) d += 60; // across 12 o'clock
                    last = now;
                    acc += d;
                    const whole = acc > 0 ? Math.floor(acc) : Math.ceil(acc);
                    if (whole !== 0) {
                        acc -= whole;
                        quick.mins = Math.max(1, Math.min(120, quick.mins + whole));
                    }
                }
                property real acc: 0
                onReleased: { acc = 0; if (quick.mins > 60) quick.mins = Math.round(quick.mins / 5) * 5; }
                onDoubleClicked: quick.start()
            }
            WheelHandler { onWheel: e => quick.nudge(e.angleDelta.y > 0 ? 1 : -1) }
        }

        // the right side: name, presets, go
        Column {
            x: dial.x + dial.width + 20
            width: parent.width - x - 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Rectangle { // an optional name
                width: parent.width
                height: 32
                radius: 10
                color: Qt.alpha(Theme.text, 0.06)
                border.width: nameField.activeFocus ? 1.5 : 0
                border.color: Theme.tone("action")
                TextInput {
                    TextMenu {}   // right-click: cut, copy, paste
                    id: nameField
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Theme.font
                    font.pixelSize: Theme.small
                    font.letterSpacing: Theme.track(Theme.small)
                    color: Theme.text
                    clip: true
                    maximumLength: 40
                    onAccepted: quick.start()
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !nameField.text && !nameField.activeFocus
                        font.pixelSize: Theme.small
                        font.letterSpacing: Theme.track(Theme.small)
                        text: "Name (optional)"
                    }
                }
            }
            Grid {
                columns: 4
                spacing: 6
                Repeater {
                    model: [1, 3, 5, 10, 15, 25, 45, 60]
                    Rectangle {
                        id: chip
                        required property int modelData
                        readonly property bool on: quick.mins === modelData
                        readonly property bool focusStop: true
                        function focusPress(): void { quick.mins = chip.modelData; }
                        width: (190 - 18) / 4; height: 28; radius: 14
                        color: on ? Theme.tone("action") : Qt.alpha(Theme.text, chipMa.pressed ? 0.16 : chipMa.containsMouse ? 0.11 : 0.06)
                        scale: chipMa.pressed ? 0.92 : 1
                        Behavior on scale { PressAnimation {} }
                        Behavior on color { ColorAnimation { duration: Motion.fade(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                        Text {
                            anchors.centerIn: parent
                            font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); font.weight: Font.Medium
                            color: chip.on ? Theme.frame : Theme.text
                            text: chip.modelData === 60 ? "1h" : chip.modelData + "m"
                        }
                        MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: quick.mins = chip.modelData }
                    }
                }
            }
            Row {
                spacing: 8
                Rectangle { // start
                    id: go
                    readonly property bool focusStop: true
                    function focusPress(): void { quick.start(); }
                    width: 118; height: 36; radius: 18
                    color: Theme.tone("action")
                    scale: goMa.pressed ? 0.94 : 1
                    Behavior on scale { PressAnimation {} }
                    SequentialAnimation {
                        id: startPop
                        NumberAnimation { target: go; property: "scale"; to: 1.08; duration: Motion.ms(110); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
                        NumberAnimation { target: go; property: "scale"; to: 1; duration: Motion.ms(320); easing.type: Easing.OutBack; easing.overshoot: 2 }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "play_arrow"; size: 18; fill: 1; color: Theme.frame }
                        Text { anchors.verticalCenter: parent.verticalCenter; font.family: Theme.font; font.pixelSize: Theme.small; font.letterSpacing: Theme.track(Theme.small); font.weight: Font.Medium; color: Theme.frame; text: "Start" }
                    }
                    MouseArea { id: goMa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: quick.start() }
                }
                Rectangle { // stopwatch
                    readonly property bool focusStop: true
                    function focusPress(): void { Countdown.startStopwatch(); }
                    width: 64; height: 36; radius: 18
                    color: Qt.alpha(Theme.text, swMa.pressed ? 0.16 : swMa.containsMouse ? 0.11 : 0.06)
                    scale: swMa.pressed ? 0.94 : 1
                    Behavior on scale { PressAnimation {} }
                    Icon { anchors.centerIn: parent; name: "avg_pace"; size: 18; fill: 1; color: Theme.text }
                    MouseArea { id: swMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Countdown.startStopwatch() }
                }
            }
            Label { font.pixelSize: Theme.tiny; font.letterSpacing: Theme.track(Theme.tiny); text: "Turn the dial or scroll · double-click starts" }
        }
    }

    // cards are kept per timer id (a ListModel synced from Countdown.items),
    // so pausing or stopping one doesn't rebuild the others
    ListModel { id: ids }
    function sync(): void {
        const want = Countdown.items.map(i => i.id);
        for (let k = ids.count - 1; k >= 0; k--)
            if (!want.includes(ids.get(k).tid)) ids.remove(k);
        for (const id of want) {
            let found = false;
            for (let k = 0; k < ids.count; k++) if (ids.get(k).tid === id) { found = true; break; }
            if (!found) ids.append({ tid: id });
        }
    }
    Component.onCompleted: sync()
    Connections { target: Countdown; function onItemsChanged() { root.sync(); } }

    // ── what's running ──
    Item {
        width: parent.width - quick.width - root.spacing
        height: parent.height

        // a focus session (services/Pomodoro.qml): it takes the second screen until it's done
        Card {
            id: focusCard
            width: parent.width
            height: 72
            property int mins: 25
            Rectangle {
                x: 14
                anchors.verticalCenter: parent.verticalCenter
                width: 40; height: 40; radius: 20
                color: Qt.alpha(Pomodoro.phase === "break" ? Theme.tone("success") : Theme.tone("action"), 0.16)
                Icon { anchors.centerIn: parent; name: Pomodoro.phase === "break" ? "local_cafe" : "self_improvement"; size: 21; fill: 1; color: Pomodoro.phase === "break" ? Theme.tone("success") : Theme.tone("action") }
            }
            Column {
                x: 66
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - focusCtl.width - 28
                spacing: 2
                Text { width: parent.width; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: Theme.title; font.letterSpacing: Theme.track(Theme.title); font.weight: Font.Medium; color: Theme.text; text: "Pomodoro" }
                Label {
                    // two lines before it elides: one cut "Holds your second sc…"
                    width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2
                    font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); font.features: { "tnum": 1 }
                    text: !Pomodoro.possible && !Pomodoro.active ? "Needs a second screen"
                        : Pomodoro.phase === "focus" ? "Focusing · " + Countdown.clock(Pomodoro.remaining, true) + " left on your second screen"
                        : Pomodoro.phase === "break" ? "On a break · " + Countdown.clock(Pomodoro.remaining, true)
                        : Pomodoro.phase === "done" ? "Break's over · carry on from your second screen"
                        : "Holds your second screen until it's done"
                }
            }
            Row {
                id: focusCtl
                visible: !Pomodoro.active
                anchors.right: parent.right; anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Choice {
                    anchors.verticalCenter: parent.verticalCenter
                    options: [{ v: "25", t: "25 min" }, { v: "50", t: "50 min" }]
                    value: String(focusCard.mins)
                    onChose: v => focusCard.mins = parseInt(v)
                }
                Rectangle {
                    readonly property bool focusStop: true
                    function focusPress(): void { Pomodoro.start(focusCard.mins, focusCard.mins >= 50 ? 10 : 5); }
                    enabled: Pomodoro.possible
                    opacity: enabled ? 1 : 0.4
                    width: fr.implicitWidth + 28; height: 34; radius: 17
                    color: Theme.tone("action")
                    scale: fma.pressed ? 0.96 : 1
                    Behavior on scale { PressAnimation {} }
                    Row {
                        id: fr; anchors.centerIn: parent; spacing: 6
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "play_arrow"; size: 18; fill: 1; color: Theme.frame }
                        Text { anchors.verticalCenter: parent.verticalCenter; font.family: Theme.font; font.pixelSize: Theme.small; font.letterSpacing: Theme.track(Theme.small); font.weight: Font.Medium; color: Theme.frame; text: "Focus" }
                    }
                    MouseArea { id: fma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Pomodoro.start(focusCard.mins, focusCard.mins >= 50 ? 10 : 5) }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: (focusCard.height + 10) / 2
            visible: Countdown.items.length === 0
            spacing: 6
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: "timer"; size: 34; color: Theme.subtext }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: "No timers running" }
        }

        Flickable {
            anchors.fill: parent
            anchors.topMargin: focusCard.height + 10
            contentHeight: list.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: list
                width: parent.width
                spacing: 10
                Repeater {
                    model: ids
                    Card {
                        id: card
                        required property int tid
                        readonly property var it: Countdown.items.find(i => i.id === tid) ?? ({ id: tid, kind: "timer", name: "", total: 0, accumulated: 0, startedAt: 0, running: false, laps: [] })
                        readonly property bool sw: it.kind === "stopwatch"
                        width: list.width
                        height: 76 + (sw && it.laps.length ? lapsCol.height + 8 : 0)
                        opacity: 0
                        Component.onCompleted: opacity = 1
                        Behavior on opacity { NumberAnimation { duration: Motion.fade(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                        Behavior on height { NumberAnimation { duration: Motion.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }

                        // ring (timer) or glyph (stopwatch)
                        Item {
                            id: dial
                            x: 16; y: 14
                            width: 48; height: 48
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: Qt.alpha(Theme.text, 0.1)
                                    strokeWidth: 4
                                    PathAngleArc { centerX: 24; centerY: 24; radiusX: 21; radiusY: 21; startAngle: 0; sweepAngle: 360 }
                                }
                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: card.it.running ? Theme.tone("action") : Theme.subtext
                                    strokeWidth: 4
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: 24; centerY: 24; radiusX: 21; radiusY: 21; startAngle: -90
                                        sweepAngle: card.sw ? 360 * ((Countdown.elapsedOf(card.it) % 60000) / 60000)
                                            : 360 * (1 - Countdown.progressOf(card.it))
                                    }
                                }
                            }
                            Icon {
                                anchors.fill: parent
                                name: card.sw ? "avg_pace" : "timer"
                                size: 18
                                fill: card.it.running ? 1 : 0
                                color: card.it.running ? Theme.tone("action") : Theme.subtext
                            }
                        }

                        Column {
                            x: 78
                            y: 14
                            Text {
                                font.family: Theme.font
                                font.pixelSize: Theme.display
                                font.letterSpacing: Theme.track(Theme.display)
                                font.weight: Font.DemiBold
                                font.features: { "tnum": 1 }
                                color: card.it.running ? Theme.text : Theme.subtext
                                text: Countdown.labelOf(card.it)
                            }
                            Label {
                                font.pixelSize: Theme.caption
                                font.letterSpacing: Theme.track(Theme.caption)
                                text: (card.sw ? "Stopwatch" : card.it.name + (card.it.name !== Countdown.fmtTotal(card.it.total) ? " · " + Countdown.fmtTotal(card.it.total) : ""))
                                    + (card.it.running ? "" : " · paused")
                            }
                        }

                        // controls
                        component Ctl: Rectangle {
                            id: ctl
                            property string glyph: ""
                            property bool main: false
                            property string tip: ""
                            signal hit()
                            readonly property bool focusStop: true
                            function focusPress(): void { ctl.hit(); }
                            width: 38; height: 38; radius: 19
                            color: main ? Theme.tone("action") : Qt.alpha(Theme.text, cma.pressed ? 0.16 : cma.containsMouse ? 0.11 : 0.06)
                            scale: cma.pressed ? 0.92 : 1
                            Behavior on scale { PressAnimation {} }
                            Behavior on color { ColorAnimation { duration: Motion.fade(140); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            property bool morph: false   // play/pause as a morphing shape
                            property bool playing: false
                            Icon { visible: !ctl.morph; anchors.fill: parent; name: ctl.glyph; size: 19; fill: 1; color: ctl.main ? Theme.frame : Theme.text }
                            PlayPause { visible: ctl.morph; anchors.centerIn: parent; size: 18; playing: ctl.playing; color: ctl.main ? Theme.frame : Theme.text }
                            MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ctl.hit() }
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            y: 19
                            spacing: 8
                            Ctl {
                                glyph: card.sw ? "flag" : "more_time"
                                visible: !card.sw || card.it.running
                                onHit: card.sw ? Countdown.lap(card.it.id) : Countdown.addTime(card.it.id, 60000)
                            }
                            Ctl { morph: true; playing: card.it.running; main: true; onHit: Countdown.toggle(card.it.id) }
                            Ctl { glyph: "stop"; onHit: Countdown.stop(card.it.id) }
                        }

                        // laps, newest first
                        Column {
                            id: lapsCol
                            x: 78
                            y: 72
                            width: parent.width - 78 - 16
                            visible: card.sw && card.it.laps.length > 0
                            Repeater {
                                model: card.sw ? card.it.laps.map((t, i, a) => ({ n: i + 1, t: t, d: t - (a[i - 1] ?? 0) })).reverse().slice(0, 4) : []
                                Row {
                                    required property var modelData
                                    spacing: 14
                                    Label { width: 46; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); text: "Lap " + modelData.n }
                                    Label { width: 64; font.pixelSize: Theme.caption; font.features: { "tnum": 1 }; color: Theme.text; text: "+" + Countdown.clock(modelData.d, false) }
                                    Label { font.pixelSize: Theme.caption; font.features: { "tnum": 1 }; text: Countdown.clock(modelData.t, false) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
