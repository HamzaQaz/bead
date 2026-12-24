pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "look.js" as L

// Motion for the whole shell: the speed and bounce from Customise → Motion,
// the house curves and durations. Springs are components/Spring.qml.
Singleton {
    id: root
    // Customise → Motion: speed, bounce, reduced, or none at all
    readonly property bool on: Look.v.motionOn
    // reduced (the setting, or the system's "less animation"): nothing moves,
    // slides or bounces; fades and colour changes stay, so nothing jumps
    readonly property bool reduced: on && (Look.v.reduceMotion === true || systemReduced)
    // things may move (springs, slides, loops)
    readonly property bool moves: on && !reduced
    readonly property int dur: moves ? L.duration(600, Look.v) : 1
    readonly property real bounce: Look.v.bounce
    // an animation's length at the chosen speed: 1 ms (at once) when reduced or off
    function ms(base: real): int { return moves ? L.duration(base, Look.v) : 1; }
    // a fade or colour change: kept when reduced, at once only with animations off
    function fade(base: real): int { return L.duration(base, Look.v); }

    // the desktop's own setting (GNOME's, which GTK and Qt apps follow too)
    property bool systemReduced: false
    Process {
        running: true
        command: ["gsettings", "get", "org.gnome.desktop.interface", "enable-animations"]
        stdout: SplitParser { onRead: line => root.systemReduced = line.trim() === "false" }
    }
    Process {
        running: true
        command: ["setpriv", "--pdeathsig", "TERM", "gsettings", "monitor", "org.gnome.desktop.interface", "enable-animations"]
        stdout: SplitParser { onRead: line => root.systemReduced = /false\s*$/.test(line) }
    }

    // the house curves (Easing.BezierSpline). Strong ones: the built-in
    // OutCubic/InOutSine are too weak to feel intentional.
    //   out:    things arriving or answering you (starts fast: feels instant)
    //   inOut:  something already on screen moving or morphing
    //   drawer: panels and sheets (iOS's)
    // Never ease-in for UI: it waits at the start, the moment you're watching.
    readonly property var out: [0.23, 1, 0.32, 1, 1, 1]
    readonly property var inOut: [0.77, 0, 0.175, 1, 1, 1]
    readonly property var drawer: [0.32, 0.72, 0, 1, 1, 1]
    //   ease:   a colour or tint changing in place (CSS's ease)
    readonly property var ease: [0.25, 0.1, 0.25, 1, 1, 1]
    // how long, at the chosen speed: leaving is quicker than arriving
    readonly property int press: ms(140)     // pressed / released
    readonly property int quick: ms(180)     // hover, colour, a small change
    readonly property int panel: ms(260)     // a popout or panel arriving
    readonly property int leave: ms(200)     // and leaving
}
