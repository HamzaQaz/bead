pragma Singleton

import QtQuick
import Quickshell

// bead is busy for its first second or two (every module is being made), and
// nothing can animate meanwhile: a fade started then sits still and jumps.
// ready turns true once bead has caught up, so the frame, the bar and the
// island arrive together in one clean movement instead of in fits and starts.
// Caught up: ten 16 ms ticks in a row came on time. Never later than 5 s.
Singleton {
    id: root

    property bool ready: false
    property real last: 0
    property int calm: 0

    Timer {
        interval: 16
        repeat: true
        running: !root.ready
        onTriggered: {
            const now = Date.now();
            root.calm = root.last > 0 && now - root.last < 50 ? root.calm + 1 : 0;
            root.last = now;
            if (root.calm >= 10) root.ready = true;
        }
    }
    Timer { interval: 5000; running: !root.ready; onTriggered: root.ready = true }
}
