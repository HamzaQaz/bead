.pragma library
// Tracking by size (Apple: never one letter-spacing for every size). Inter's
// own dynamic metrics (rsms.me/inter/dynmetrics): tiny text opens up a touch,
// body stays put, big text tightens. In pixels, for Text's font.letterSpacing.
// Plain logic: tests/tst_type.qml.
function track(px) {
    if (!(px > 0)) return 0;
    var em = -0.0223 + 0.185 * Math.exp(-0.1745 * px);
    return Math.round(px * em * 100) / 100;
}
