import QtQuick
import qs.config
import "../config/spring.js" as S

// Moves `value` towards `to` on a physical spring (config/spring.js). It keeps
// its velocity when `to` changes mid-flight, so an interrupted island or pill
// bends towards the new shape instead of stopping dead and starting over.
//   duration: the old knob, kept so callers needn't change; it sets the
//             response (how quickly it gets there), with Customise → Motion's
//             speed in it, and 1 ms (animations off) snaps.
//   bounce: false settles without overshoot, always; settleWhenShrinking:
//             no overshoot on the way down (only growing, which you asked for,
//             gets the bounce: Apple keeps overshoot for things with momentum)
QtObject {
    id: s

    property real to: 0
    property int duration: Motion.dur
    property bool settleWhenShrinking: false
    property bool bounce: true

    property real value: 0
    // compatibility: `target` is where it's going, `t` is 1 once it has
    // settled (Pill and the toast wait for it to finish leaving)
    readonly property real target: to
    property real t: 1
    property real velocity: 0

    property bool _bouncy: true
    property var _st: S.make(0)
    readonly property real _response: duration <= 1 ? 0 : duration * 0.55 / 1000
    readonly property real _z: _bouncy ? S.damping(Motion.bounce) : 1

    Component.onCompleted: { _st = S.make(to); value = to; }
    onToChanged: {
        _bouncy = bounce && !(settleWhenShrinking && to < value);
        if (_response === 0) { _st = S.make(to); value = to; velocity = 0; t = 1; return; }
        t = 0;
        frames.running = true;
    }

    // thrown: start from `from` moving at `v` (units a second) and spring to
    // `to`, so a released drag carries on at the speed it had
    function fling(from: real, v: real): void {
        _bouncy = bounce;
        if (_response === 0) { _st = S.make(to); value = to; velocity = 0; t = 1; return; }
        _st = { x: from, v: v };
        value = from;
        t = 0;
        frames.running = true;
    }

    property FrameAnimation frames: FrameAnimation {
        onTriggered: {
            const st = S.step(s._st, s.to, s._z, s._response, frameTime);
            if (S.resting(st, s.to, Math.max(1e-3, Math.abs(s.to) * 1e-4))) {
                st.x = s.to; st.v = 0;
                running = false;
            }
            s.value = st.x;
            s.velocity = st.v;
            if (!running) s.t = 1;
        }
    }
}
