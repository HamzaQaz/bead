import QtQuick
import QtTest
import "../config/spring.js" as S

// The physical spring behind components/Spring.qml (config/spring.js): Apple's
// two knobs, damping ratio and response, and a state that keeps its velocity
// when the target moves.
TestCase {
    name: "Spring"

    // run a spring from `x` to `to` for `secs`, in 60 Hz frames; returns the path
    function run(st, to, z, resp, secs) {
        const path = [];
        for (let i = 0; i < Math.round(secs * 60); i++) {
            S.step(st, to, z, resp, 1 / 60);
            path.push(st.x);
        }
        return path;
    }

    function test_it_gets_there() {
        const st = S.make(0);
        run(st, 100, 1, 0.3, 2);
        fuzzyCompare(st.x, 100, 0.01);
        verify(S.resting(st, 100));
    }

    function test_critically_damped_never_overshoots() {
        const st = S.make(0);
        verify(Math.max(...run(st, 100, 1, 0.3, 2)) <= 100.0001);
    }

    function test_under_damped_overshoots_a_little() {
        const st = S.make(0);
        const top = Math.max(...run(st, 100, 0.8, 0.3, 2));
        verify(top > 100.5 && top < 105, "overshoot " + top);
    }

    function test_response_is_how_quick_not_a_duration() {
        const quick = S.make(0), slow = S.make(0);
        run(quick, 100, 1, 0.2, 0.15);
        run(slow, 100, 1, 0.5, 0.15);
        verify(quick.x > slow.x);
    }

    // the whole point: a new target mid-flight keeps the speed it had
    function test_retargeting_keeps_its_velocity() {
        const st = S.make(0);
        run(st, 100, 1, 0.3, 0.1);
        const v = st.v, x = st.x;
        verify(v > 0);
        S.step(st, 0, 1, 0.3, 1 / 600);   // reverse
        verify(st.v > v * 0.5, "velocity carried, not reset: " + st.v);
        verify(st.x >= x, "still moving the way it was going");
    }

    function test_no_response_snaps() {
        const st = S.make(0);
        S.step(st, 50, 1, 0, 1 / 60);
        compare(st.x, 50);
        compare(st.v, 0);
    }

    function test_a_long_frame_stays_stable() {
        const st = S.make(0);
        S.step(st, 100, 0.8, 0.2, 0.5);   // a stall: half a second in one frame
        verify(isFinite(st.x) && Math.abs(st.x) < 200);
    }

    function test_bounce_setting_maps_to_damping() {
        compare(S.damping(0), 1);
        verify(S.damping(1) < 1 && S.damping(1) >= 0.75);
        verify(S.damping(2) < S.damping(1) && S.damping(2) >= 0.55);
    }
}
