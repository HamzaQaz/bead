import QtQuick
import qs.config

// A bar panel's body. Rows that appear (a Wi-Fi network in range, a device
// connecting) settle in from a little smaller; the rows around them glide to
// their new places instead of jumping.
Column {
    add: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fade(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Motion.panel; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
        }
    }
    move: Transition {
        NumberAnimation { properties: "y"; duration: Motion.panel; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
        // a row that was mid-way through growing in finishes it
        NumberAnimation { property: "opacity"; to: 1; duration: Motion.fade(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
        NumberAnimation { property: "scale"; to: 1; duration: Motion.panel; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
    }
}
