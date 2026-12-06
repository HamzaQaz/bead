.pragma library
// Toasts waiting their turn on the island (modules/island/Island.qml). Plain
// logic, tests in tests/tst_toastq.qml.
//   toast: { icon, text, tone, ms, tap, colour, now }
// One shows at a time. Another arriving while it shows waits (the newest 3),
// unless it's an update of the same thing (the same icon: Caps Lock on, then
// off) or urgent (`now`: "tap to stop"), which take its place at once.

var WAITING = 3;
var HURRIED_MS = 1500;   // each one's time while more are waiting

// a toast arrives while `showing` (null: none) is up: what to show now (or
// null: it waits) and what's left waiting
function push(queue, showing, t) {
    var rest = queue.filter(function (q) { return q.icon !== t.icon; });
    if (!showing || t.now || t.icon === showing.icon) return { show: t, queue: rest };
    rest.push(t);
    return { show: null, queue: rest.slice(-WAITING) };
}

// the one showing is done: the next, or null
function next(queue) {
    return queue.length ? { show: queue[0], queue: queue.slice(1) } : { show: null, queue: [] };
}

// how long one stays up: shorter while others wait
function duration(t, waiting) {
    var ms = t.ms || 1600;
    return waiting > 0 ? Math.min(ms, HURRIED_MS) : ms;
}
