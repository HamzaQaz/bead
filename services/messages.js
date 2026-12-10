.pragma library

// Messages (modules/messages): the kept history, its conversations, and how a
// conversation's bubbles group. Pure, so tests/tst_messages.qml checks it.
//
// A message: { uid, folder: "inbox" | "sent", name, number, text, time (epoch s),
//              read, state: "" | "sending" | "failed", detail }
// The phone only lists recent texts (and iPhones none you sent), so bead keeps
// every one it has seen, and the ones you send from here.

var GROUP = 60;      // a reply within a minute joins the bubble group above it
var STAMP = 3600;    // a gap of an hour gets a time between the bubbles
var KEEP = 5000;     // the most kept

// who a message is with, as one key: a number's last 9 digits (so +44 7700…
// and 07700… are one conversation), else the address itself (an email: iMessage)
function key(number) {
    var s = String(number || "").trim();
    var d = s.replace(/\D/g, "");
    if (d && /^[\d\s+()\-.]+$/.test(s)) return d.slice(-9);
    return s.toLowerCase();
}

// the phone's latest listing, folded into what's kept: new ones added, ones
// seen before updated (read), the copy of something you sent here replaced by
// the phone's own once it lists it
function merge(history, synced) {
    var byUid = {}, out = [];
    (history || []).forEach(function (m) { byUid[m.uid] = out.length; out.push(m); });
    (synced || []).forEach(function (s) {
        var m = {
            uid: (s.folder || "inbox") + ":" + s.id, folder: s.folder || "inbox", name: s.name || "",
            number: s.number || "", text: s.text || "", time: s.time || 0, read: !!s.read, state: "", detail: ""
        };
        if (byUid[m.uid] !== undefined) {
            var was = out[byUid[m.uid]];
            out[byUid[m.uid]] = Object.assign({}, was, { read: was.read || m.read, name: m.name || was.name });
            return;
        }
        // the same text listed under a new handle (the phone renumbered its list)
        var k = key(m.number);
        for (var i = 0; i < out.length; i++) {
            var o = out[i];
            if (o.folder === m.folder && o.text === m.text && key(o.number) === k && Math.abs(o.time - m.time) < 120 && (o.uid.indexOf("local:") !== 0 || m.folder === "sent")) {
                out[i] = Object.assign({}, m, { read: o.read || m.read });
                byUid[m.uid] = i;
                return;
            }
        }
        byUid[m.uid] = out.length;
        out.push(m);
    });
    out.sort(function (a, b) { return a.time - b.time; });
    return out.length > KEEP ? out.slice(out.length - KEEP) : out;
}

// the uids in `after` that weren't in `before` (what just arrived)
function arrived(before, after) {
    var had = {};
    (before || []).forEach(function (m) { had[m.uid] = true; });
    return (after || []).filter(function (m) { return !had[m.uid]; }).map(function (m) { return m.uid; });
}

// the conversations, newest first: { key, number, name, last, time, unread }
// nameFor(number) → a contact's name or ""; readUntil[key] → when you last looked
function threads(history, nameFor, readUntil) {
    var by = {}, list = [];
    (history || []).forEach(function (m) {
        var k = key(m.number);
        if (!k) return;
        var t = by[k];
        if (!t) { t = by[k] = { key: k, number: m.number, name: "", last: null, time: 0, unread: 0 }; list.push(t); }
        if (!t.last || m.time >= t.time) { t.last = m; t.time = m.time; }
        if (m.folder === "inbox") {
            if (!t.name && m.name && m.name !== m.number) t.name = m.name;
            t.number = m.number || t.number;
            var seen = readUntil && readUntil[k];
            if (seen ? m.time > seen : !m.read) t.unread++;
        }
    });
    list.forEach(function (t) { t.name = (nameFor && nameFor(t.number)) || t.name || t.number; });
    list.sort(function (a, b) { return b.time - a.time; });
    return list;
}

// one conversation's messages, oldest first
function conversation(history, k) {
    return (history || []).filter(function (m) { return key(m.number) === k; });
}

// a conversation as bubbles: each { m, mine, first, last, stamp, status }
//   first/last: the top and bottom of a run from one side (the last has the tail)
//   stamp: the time to show above it ("" for none)
//   status: under your newest message: Delivered / Sending… / Not Delivered
function bubbles(msgs, now, clock) {
    var out = [];
    for (var i = 0; i < msgs.length; i++) {
        var m = msgs[i], p = msgs[i - 1], n = msgs[i + 1];
        var mine = m.folder === "sent";
        var gapUp = p ? m.time - p.time : Infinity;
        var gapDown = n ? n.time - m.time : Infinity;
        var stamp = !p || gapUp > STAMP ? stampText(m.time, now, clock) : "";
        out.push({
            m: m, mine: mine, stamp: stamp,
            first: !p || (p.folder === "sent") !== mine || gapUp > GROUP || !!stamp,
            last: !n || (n.folder === "sent") !== mine || gapDown > GROUP || gapDown > STAMP,
            status: ""
        });
    }
    for (var j = out.length - 1; j >= 0; j--) {
        if (!out[j].mine) continue;
        var s = out[j].m.state;
        out[j].status = s === "sending" ? "Sending…" : s === "failed" ? "Not Delivered" : "Delivered";
        break;
    }
    // a failed one further up still says so
    out.forEach(function (b) { if (b.m.state === "failed") b.status = "Not Delivered"; });
    return out;
}

// clock(epoch s) → "19:35" (the shell's own format); a plain 24-hour one otherwise
function hm(t, clock) {
    if (clock) return clock(t);
    var d = new Date(t * 1000);
    return ("0" + d.getHours()).slice(-2) + ":" + ("0" + d.getMinutes()).slice(-2);
}
var DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
function dayStart(t) { var d = new Date(t * 1000); d.setHours(0, 0, 0, 0); return d.getTime() / 1000; }
function daysAgo(t, now) { return Math.round((dayStart(now) - dayStart(t)) / 86400); }

// between bubbles: "Today 19:35", "Yesterday 08:02", "Tuesday 13:10", "3 Dec at 09:00"
function stampText(t, now, clock) {
    var ago = daysAgo(t, now), d = new Date(t * 1000);
    var day = ago <= 0 ? "Today" : ago === 1 ? "Yesterday" : ago < 7 ? DAYS[d.getDay()]
        : d.getDate() + " " + MONTHS[d.getMonth()] + (new Date(now * 1000).getFullYear() !== d.getFullYear() ? " " + d.getFullYear() : "") + " at";
    return day + " " + hm(t, clock);
}

// in the list: "19:35", "Yesterday", "Tuesday", "03/12/2026"
function listTime(t, now, clock) {
    if (!t) return "";
    var ago = daysAgo(t, now), d = new Date(t * 1000);
    if (ago <= 0) return hm(t, clock);
    if (ago === 1) return "Yesterday";
    if (ago < 7) return DAYS[d.getDay()];
    return ("0" + d.getDate()).slice(-2) + "/" + ("0" + (d.getMonth() + 1)).slice(-2) + "/" + d.getFullYear();
}

// an avatar's letters: "Ada Lovelace" → "AL"; a number has none (a person glyph instead)
function initials(name) {
    var words = String(name || "").trim().split(/\s+/).filter(function (w) { return isLetter(chars(w)[0]); });
    if (!words.length) return "";
    var first = chars(words[0])[0], last = words.length > 1 ? chars(words[words.length - 1])[0] : "";
    return (first + last).toUpperCase();
}

// a string's characters by code point (V4's Array.from splits surrogate pairs)
function chars(str) {
    var out = [], s = String(str || "");
    for (var i = 0; i < s.length; i++) {
        var c = s.charCodeAt(i);
        if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.length) { out.push(s.substr(i, 2)); i++; }
        else out.push(s[i]);
    }
    return out;
}

// a letter (has a case, or is past Latin: 日, ا): not a digit, sign or emoji
function isLetter(ch) {
    if (!ch) return false;
    if (ch.toUpperCase() !== ch.toLowerCase()) return true;
    var c = ch.codePointAt(0);
    return c >= 0x0590 && c < 0x2000 || c >= 0x3040 && c < 0xA000 || c >= 0xAC00 && c < 0xD7B0;
}
function pictographic(c) {
    return c >= 0x1F000 && c <= 0x1FAFF || c >= 0x2600 && c <= 0x27BF || c >= 0x2B00 && c <= 0x2BFF
        || c >= 0x2190 && c <= 0x21FF || c >= 0x2300 && c <= 0x23FF || c === 0x00A9 || c === 0x00AE
        || c === 0x203C || c === 0x2049 || c === 0x2122 || c === 0x2139 || c === 0x3030 || c === 0x303D;
}

// a text that's only a few emoji (1–3) is shown big, without a bubble
function bigEmoji(text) {
    var cps = chars(String(text || "").replace(/\s/g, ""));
    if (!cps.length || cps.length > 24) return false;
    var n = 0, joined = false, flag = false;
    for (var i = 0; i < cps.length; i++) {
        var c = cps[i].codePointAt(0);
        if (c === 0x200D) { joined = true; continue; }         // ZWJ: the next joins this one
        if (c === 0xFE0F || c === 0x20E3) continue;             // emoji style, keycap
        if (c >= 0x1F3FB && c <= 0x1F3FF) continue;             // skin tone
        if (c >= 0x1F1E6 && c <= 0x1F1FF) { if (!flag) n++; flag = !flag; continue; }   // a flag is two
        if (!pictographic(c)) return false;
        if (!joined) n++;
        joined = false;
    }
    return n >= 1 && n <= 3;
}

// contacts under their first letter, A–Z then #: [{ letter, c }], matching some words
function sections(contacts, q) {
    var w = String(q || "").trim().toLowerCase(), d = w.replace(/\D/g, "");
    var list = (contacts || []).filter(function (c) {
        return !w || c.name.toLowerCase().indexOf(w) >= 0 || (d.length >= 3 && c.numbers.some(function (n) { return n.replace(/\D/g, "").indexOf(d) >= 0; }));
    }).map(function (c) {
        var f = chars(c.name.trim())[0] || "#";
        var letter = isLetter(f) ? f.normalize("NFD")[0].toUpperCase() : "#";
        return { letter: letter, c: c };
    });
    list.sort(function (a, b) {
        if ((a.letter === "#") !== (b.letter === "#")) return a.letter === "#" ? 1 : -1;
        return a.c.name.localeCompare(b.c.name, undefined, { sensitivity: "base" });
    });
    return list;
}

// conversations matching some words: by name, number or any text in them
function search(list, history, q) {
    var w = String(q || "").trim().toLowerCase();
    if (!w) return list;
    var hits = {};
    (history || []).forEach(function (m) { if (m.text.toLowerCase().indexOf(w) >= 0) hits[key(m.number)] = true; });
    var d = w.replace(/\D/g, "");
    return list.filter(function (t) {
        return t.name.toLowerCase().indexOf(w) >= 0 || hits[t.key] || (d.length >= 3 && String(t.number).replace(/\D/g, "").indexOf(d) >= 0);
    });
}
