.pragma library
// Focus sessions (pomodoros): a focus block that holds the second screen,
// then a break that doesn't. services/Pomodoro.qml keeps the state; this is
// the plain logic. Tests: tests/tst_pomodoro.qml.
//
// state: { phase: "focus" | "break" | "done", startedAt (ms), total (ms),
//          round (1 = the first focus block), focusMins, breakMins, screen }

var LONG_EVERY = 4;   // every 4th break is a long one

// how long a break after round `round` is, in minutes (a short one, or 3× after every 4th)
function breakMinsAfter(round, breakMins) { return round % LONG_EVERY === 0 ? breakMins * 3 : breakMins; }

function start(focusMins, breakMins, screen, now) {
    return { phase: "focus", startedAt: now, total: focusMins * 60000, round: 1,
             focusMins: focusMins, breakMins: breakMins, screen: screen };
}
function remaining(s, now) { return s ? Math.max(0, s.total - (now - s.startedAt)) : 0; }
function progress(s, now) { return s && s.total > 0 ? Math.min(1, (now - s.startedAt) / s.total) : 0; }
function over(s, now) { return !!s && (s.phase === "focus" || s.phase === "break") && remaining(s, now) <= 0; }

// a focus block ended: its break; a break ended: "done" (you start the next one)
function next(s, now) {
    if (!s) return null;
    if (s.phase === "focus") {
        var mins = breakMinsAfter(s.round, s.breakMins);
        return Object.assign({}, s, { phase: "break", startedAt: now, total: mins * 60000 });
    }
    if (s.phase === "break") return Object.assign({}, s, { phase: "done", startedAt: now, total: 0 });
    return s;
}
// the next focus block, from a break or after one
function again(s, now) {
    return Object.assign({}, s, { phase: "focus", startedAt: now, total: s.focusMins * 60000, round: s.round + 1 });
}

// only a running focus block holds the screen
function locked(s, now) { return !!s && s.phase === "focus" && remaining(s, now) > 0; }

// a saved state, read back after a restart: kept unless it's malformed or long finished
function restore(saved, now) {
    if (!saved || ["focus", "break", "done"].indexOf(saved.phase) < 0) return null;
    if (!(saved.total >= 0) || !(saved.startedAt > 0) || !(saved.focusMins > 0)) return null;
    if (now - saved.startedAt - saved.total > 6 * 3600000) return null; // stale: a day-old session
    return saved;
}

// which screen holds the session: one that isn't `main` (where you work), or "" with only one
function focusScreen(names, main) {
    for (var i = 0; i < names.length; i++) if (names[i] !== main) return names[i];
    return "";
}

// "openwindow>>ADDR,WORKSPACE,CLASS,TITLE": its address and workspace name
function opened(data) {
    var p = String(data).split(",");
    return p.length >= 2 ? { address: p[0].indexOf("0x") === 0 ? p[0] : "0x" + p[0], workspace: p[1] } : null;
}

// 25:00 / 4:05 / 1:00:00
function clock(ms) {
    var t = Math.ceil(Math.max(0, ms) / 1000), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
    return (h ? h + ":" + (m < 10 ? "0" : "") : "") + m + ":" + (s < 10 ? "0" : "") + s;
}

// the line under the clock
function caption(s) {
    if (!s) return "";
    if (s.phase === "focus") return "Focus · round " + s.round;
    if (s.phase === "break") return breakMinsAfter(s.round, s.breakMins) > s.breakMins ? "Long break" : "Break";
    return "Session complete";
}
