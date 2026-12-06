import QtQuick
import qs.config

// The press: scale down the moment it's pressed, back when released.
// Quick and without overshoot (a press has no momentum to carry):
//   scale: ma.pressed ? 0.96 : 1
//   Behavior on scale { PressAnimation {} }
NumberAnimation {
    duration: Motion.press
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Motion.out
}
