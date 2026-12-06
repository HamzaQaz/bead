import QtQuick
import QtTest
import "../modules/island/toastq.js" as Q

// Toasts queueing on the island (modules/island/toastq.js)
TestCase {
    name: "ToastQueue"

    function t(icon, text, extra) { return Object.assign({ icon: icon, text: text, tone: "info", ms: 2000 }, extra || {}); }

    function test_the_first_shows_at_once() { compare(Q.push([], null, t("a", "One")).show.text, "One"); }
    function test_another_waits_its_turn() {
        const r = Q.push([], t("a", "One"), t("b", "Two"));
        compare(r.show, null);
        compare(r.queue.length, 1);
    }
    function test_they_come_in_order() {
        let q = Q.push([], t("a", "One"), t("b", "Two")).queue;
        q = Q.push(q, t("a", "One"), t("c", "Three")).queue;
        const n = Q.next(q);
        compare(n.show.text, "Two");
        compare(Q.next(n.queue).show.text, "Three");
    }
    function test_only_the_newest_three_wait() {
        let q = [];
        for (const k of ["b", "c", "d", "e", "f"]) q = Q.push(q, t("a", "One"), t(k, k)).queue;
        compare(q.map(x => x.icon).join(""), "def");
    }
    function test_an_update_of_the_same_thing_replaces_it() {
        const r = Q.push([], t("caps", "Caps Lock on"), t("caps", "Caps Lock off"));
        compare(r.show.text, "Caps Lock off");
    }
    function test_an_update_replaces_its_waiting_one_too() {
        let q = Q.push([], t("a", "One"), t("caps", "Caps Lock on")).queue;
        q = Q.push(q, t("a", "One"), t("caps", "Caps Lock off")).queue;
        compare(q.length, 1);
        compare(q[0].text, "Caps Lock off");
    }
    function test_urgent_goes_first() { compare(Q.push([], t("a", "One"), t("x", "Closing · tap to stop", { now: true })).show.icon, "x"); }
    function test_urgent_keeps_the_others_waiting() {
        const q = Q.push([], t("a", "One"), t("b", "Two")).queue;
        compare(Q.push(q, t("a", "One"), t("x", "Stop", { now: true })).queue.length, 1);
    }
    function test_nothing_waiting_is_nothing() { compare(Q.next([]).show, null); }
    function test_waiting_ones_are_hurried() {
        compare(Q.duration(t("a", "x", { ms: 6000 }), 2), 1500);
        compare(Q.duration(t("a", "x", { ms: 6000 }), 0), 6000);
        compare(Q.duration(t("a", "x", { ms: 1200 }), 2), 1200);
    }
}
