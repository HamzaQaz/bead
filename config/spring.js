.pragma library
// A physical spring, in Apple's two knobs (Designing Fluid Interfaces, WWDC 2018):
//   damping ratio: 1 settles without overshoot, below 1 overshoots a little
//   response: how quickly it gets there, in seconds (not a duration: a spring
//             has none, its settling time comes out of the two knobs)
// The state keeps its velocity, so a new target mid-flight bends the motion
// instead of stopping it dead and starting again. Plain logic: tests/tst_spring.qml.

function make(x) { return { x: x, v: 0 }; }

// Customise → Motion's bounce (0 to 2) as a damping ratio: 0 is critically
// damped, 1 a light bounce (Apple's sheets), 2 springy
function damping(bounce) { return Math.max(0.55, Math.min(1, 1 - 0.2 * (bounce || 0))); }

// advance `st` by `dt` seconds towards `to`
function step(st, to, z, response, dt) {
    if (!(response > 0)) { st.x = to; st.v = 0; return st; }
    const w = 2 * Math.PI / response;
    const k = w * w, c = 2 * z * w;
    // a stalled frame runs at most 1/15 s of physics: no leaping or blowing up
    let left = Math.min(dt, 1 / 15);
    while (left > 0) {
        const h = Math.min(left, 1 / 480);
        st.v += (-k * (st.x - to) - c * st.v) * h;
        st.x += st.v * h;
        left -= h;
    }
    return st;
}

function resting(st, to, eps) {
    const e = eps || 1e-3;
    return Math.abs(st.x - to) < e && Math.abs(st.v) < e * 10;
}
