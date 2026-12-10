import QtQuick
import QtTest
import "../services/messages.js" as M

// Messages (services/messages.js): the kept history, conversations, and how
// a conversation's bubbles group, are stamped and say whether they were sent.
TestCase {
    name: "Messages"

    readonly property real now: new Date(2026, 11, 9, 20, 0, 0).getTime() / 1000
    function at(h, m, daysBack) { return new Date(2026, 11, 9 - (daysBack || 0), h, m, 0).getTime() / 1000; }
    function inbox(id, number, text, t, read) { return { id: id, folder: "inbox", name: "", number: number, text: text, time: t, read: !!read }; }

    function test_one_conversation_however_the_number_is_written() {
        compare(M.key("+44 7700 900123"), M.key("07700900123"));
        compare(M.key("Ada@Example.com"), "ada@example.com");
        verify(M.key("+1 555 0100") !== M.key("+1 555 0199"));
    }

    function test_merge_adds_new_and_keeps_old() {
        const a = M.merge([], [inbox("1", "+1555", "hi", 100)]);
        compare(a.length, 1);
        compare(a[0].uid, "inbox:1");
        // the phone stops listing it: kept; listed again read: updated, not doubled
        const b = M.merge(a, [inbox("2", "+1555", "again", 200)]);
        compare(b.length, 2);
        const c = M.merge(b, [inbox("1", "+1555", "hi", 100, true)]);
        compare(c.length, 2);
        verify(c[0].read);
        compare(M.arrived(a, b), ["inbox:2"]);
    }

    function test_a_renumbered_listing_isnt_doubled() {
        const a = M.merge([], [inbox("7", "+1555", "hi", 100)]);
        compare(M.merge(a, [inbox("42", "+1 555", "hi", 100)]).length, 1);
    }

    function test_what_you_sent_is_replaced_by_the_phones_copy() {
        const mine = { uid: "local:1", folder: "sent", name: "", number: "+1555", text: "yo", time: 300, read: true, state: "", detail: "" };
        const after = M.merge([mine], [{ id: "9", folder: "sent", name: "", number: "+1555", text: "yo", time: 310, read: true }]);
        compare(after.length, 1);
        compare(after[0].uid, "sent:9");
    }

    function test_threads_newest_first_named_and_counted() {
        const h = M.merge([], [inbox("1", "+1555", "a", 100), inbox("2", "+1666", "b", 200), inbox("3", "1555", "c", 300)]);
        const t = M.threads(h, n => M.key(n) === M.key("+1555") ? "Mum" : "", {});
        compare(t.length, 2);
        compare(t[0].name, "Mum");
        compare(t[0].last.text, "c");
        compare(t[0].unread, 2);
        compare(t[1].name, "+1666");
        // looked at after the first: one unread
        compare(M.threads(h, () => "", { [M.key("+1555")]: 150 })[0].unread, 1);
    }

    function test_bubbles_group_runs_and_put_the_tail_last() {
        const msgs = [
            { folder: "inbox", time: at(19, 0), text: "a", state: "" },
            { folder: "inbox", time: at(19, 0) + 20, text: "b", state: "" },
            { folder: "sent", time: at(19, 1), text: "c", state: "" },
            { folder: "sent", time: at(19, 1) + 10, text: "d", state: "sending" }
        ];
        const b = M.bubbles(msgs, now);
        compare(b.map(x => x.first), [true, false, true, false]);
        compare(b.map(x => x.last), [false, true, false, true]);
        compare(b.map(x => x.mine), [false, false, true, true]);
        compare(b[0].stamp, "Today 19:00");
        compare(b[1].stamp, "");
        compare(b[3].status, "Sending…");
        compare(b[2].status, "");
    }

    function test_an_hour_apart_gets_a_stamp_and_a_new_group() {
        const b = M.bubbles([{ folder: "inbox", time: at(9, 0), text: "a" }, { folder: "inbox", time: at(11, 0), text: "b" }], now);
        verify(b[0].last && b[1].first);
        compare(b[1].stamp, "Today 11:00");
    }

    function test_stamps_and_list_times() {
        compare(M.stampText(at(8, 2, 1), now), "Yesterday 08:02");
        compare(M.listTime(at(19, 35), now), "19:35");
        compare(M.listTime(at(8, 0, 1), now), "Yesterday");
        compare(M.listTime(at(8, 0, 30), now), "09/11/2026");
        verify(M.stampText(at(9, 0, 30), now).endsWith(" at 09:00"));
    }

    function test_initials() {
        compare(M.initials("Ada Lovelace"), "AL");
        compare(M.initials("cher"), "C");
        compare(M.initials("Mary Jane Watson"), "MW");
        compare(M.initials("+44 7700 900123"), "");
    }

    function test_only_a_few_emoji_are_big() {
        verify(M.bigEmoji("😂"));
        verify(M.bigEmoji("👍🏽 🎉"));
        verify(M.bigEmoji("👨‍👩‍👧"));
        verify(!M.bigEmoji("lol 😂"));
        verify(!M.bigEmoji("😂😂😂😂"));
        verify(!M.bigEmoji("123"));
        verify(!M.bigEmoji(""));
    }

    function test_contacts_sorted_into_letters() {
        const s = M.sections([{ name: "bob", numbers: [] }, { name: "+1 555", numbers: ["+1555"] }, { name: "Émile", numbers: [] }, { name: "Ada", numbers: [] }], "");
        compare(s.map(x => x.letter), ["A", "B", "E", "#"]);
        compare(M.sections([{ name: "Ada", numbers: ["+44 7700"] }, { name: "Bob", numbers: [] }], "7700").length, 1);
    }

    function test_search_finds_names_and_words_in_texts() {
        const h = M.merge([], [inbox("1", "+1555", "dinner at 8?", 100), inbox("2", "+1666", "hey", 200)]);
        const t = M.threads(h, n => M.key(n) === M.key("+1666") ? "Ada" : "", {});
        compare(M.search(t, h, "dinner").map(x => x.number), ["+1555"]);
        compare(M.search(t, h, "ada").map(x => x.name), ["Ada"]);
        compare(M.search(t, h, "").length, 2);
    }
}
