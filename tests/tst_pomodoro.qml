import QtQuick
import QtTest
import "../services/pomodoro.js" as P

// Focus sessions (services/pomodoro.js): the focus block that holds the
// second screen, its break, and coming back after a restart.
TestCase {
    name: "Pomodoro"

    readonly property real t0: 1764600000000
    function min(n) { return n * 60000; }

    // ── a focus block ──
    function test_a_focus_block_holds_the_screen() { verify(P.locked(P.start(25, 5, "HDMI-A-1", t0), t0 + min(10))); }
    function test_it_lets_go_when_time_is_up() { verify(!P.locked(P.start(25, 5, "HDMI-A-1", t0), t0 + min(25))); }
    function test_it_counts_down() { compare(P.remaining(P.start(25, 5, "x", t0), t0 + min(10)), min(15)); }
    function test_progress_runs_from_nothing_to_all() {
        const s = P.start(25, 5, "x", t0);
        compare(P.progress(s, t0), 0);
        compare(P.progress(s, t0 + min(25) + 5000), 1);
    }

    // ── then a break ──
    function test_focus_is_followed_by_a_break() {
        const b = P.next(P.start(25, 5, "x", t0), t0 + min(25));
        compare(b.phase, "break");
        compare(b.total, min(5));
    }
    function test_a_break_does_not_hold_the_screen() { verify(!P.locked(P.next(P.start(25, 5, "x", t0), t0 + min(25)), t0 + min(26))); }
    function test_every_fourth_break_is_long() {
        let s = P.start(25, 5, "x", t0);
        s = Object.assign({}, s, { round: 4 });
        compare(P.next(s, t0).total, min(15));
        compare(P.caption(P.next(s, t0)), "Long break");
    }
    function test_after_the_break_it_waits_for_you() { compare(P.next(P.next(P.start(25, 5, "x", t0), t0), t0).phase, "done"); }
    function test_again_is_the_next_round() {
        const s = P.again(P.next(P.start(50, 10, "x", t0), t0 + min(50)), t0 + min(55));
        compare(s.phase, "focus");
        compare(s.round, 2);
        compare(s.total, min(50));
    }
    function test_a_running_block_is_not_over() { verify(!P.over(P.start(25, 5, "x", t0), t0 + min(1))); }
    function test_a_finished_block_is_over() { verify(P.over(P.start(25, 5, "x", t0), t0 + min(25))); }
    function test_done_is_never_over() { verify(!P.over({ phase: "done", startedAt: t0, total: 0 }, t0 + min(99))); }

    // ── a restart keeps it ──
    function test_a_session_survives_a_restart() { compare(P.restore(P.start(25, 5, "x", t0), t0 + min(3)).phase, "focus"); }
    function test_rubbish_is_not_restored() {
        compare(P.restore({ phase: "nap" }, t0), null);
        compare(P.restore(null, t0), null);
        compare(P.restore({ phase: "focus", startedAt: t0, total: -1, focusMins: 25 }, t0), null);
    }
    function test_yesterdays_session_is_dropped() { compare(P.restore(P.start(25, 5, "x", t0), t0 + 24 * 3600000), null); }

    // ── which screen ──
    function test_the_screen_you_dont_work_on() { compare(P.focusScreen(["DP-1", "HDMI-A-1"], "DP-1"), "HDMI-A-1"); }
    function test_one_screen_is_none() { compare(P.focusScreen(["DP-1"], "DP-1"), ""); }

    // ── windows opening ──
    function test_an_opened_window_is_read() {
        const o = P.opened("55d3a1b0c2e0,11,kitty,~");
        compare(o.address, "0x55d3a1b0c2e0");
        compare(o.workspace, "11");
    }
    function test_a_title_with_commas_is_fine() { compare(P.opened("abc,3,firefox,a, b, c").workspace, "3"); }

    // ── words ──
    function test_the_clock() {
        compare(P.clock(min(25)), "25:00");
        compare(P.clock(245000), "4:05");
        compare(P.clock(min(60)), "1:00:00");
        compare(P.clock(400), "0:01");   // the last second still shows
    }
    function test_the_caption_says_the_round() { compare(P.caption(P.start(25, 5, "x", t0)), "Focus · round 1"); }
}
