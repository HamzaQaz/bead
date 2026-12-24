pragma Singleton

import QtQuick
import qs.config
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import "snooze.js" as Snooze
import "demo.js" as DemoData

// Notification history and Do Not Disturb.
//
// Every notification is recorded here. A popup timing out leaves it in the
// history; dismissing it (swipe, click, clear) or the app closing it removes it.
// While the app keeps the notification open its object stays attached, so its
// actions (Reply…) still work from the history. The history (without the live
// objects) is saved to $XDG_STATE_HOME/bead/notifications.json.
Singleton {
    id: root

    readonly property int limit: 100
    property list<var> entries: []      // newest first
    property bool dnd: false
    property bool panelOpen: false
    property int serial: 0

    // a new notification popped up (not held by DND or the open panel)
    signal posted(var entry)

    // ── demo mode (services/Demo.qml): the history is a made-up one; yours is
    // set aside, untouched and unsaved-over, and comes back when it ends.
    // Real notifications meanwhile go to yours, without a pop-up ──
    property list<var> realEntries: []
    signal demoPopup(var entry)
    Connections {
        target: Demo
        function onOnChanged(): void {
            if (Demo.on) { root.realEntries = root.entries; root.entries = DemoData.history(Date.now()); }
            else { root.entries = root.realEntries; root.realEntries = []; }
        }
    }
    function demoNotify(i: int): void {
        if (!Demo.on) return;
        const e = Demo.worst ? DemoData.worstPopup(i, Date.now()) : DemoData.popup(i, Date.now());
        entries = [e, ...entries];
        demoPopup(e);
    }

    // ── the digest: what came in while Do Not Disturb was on. When it ends,
    // `missed` says what arrived (the island offers it), and the history shows
    // them first, under "While you were away", until the panel's next closed ──
    property real dndSince: 0     // when DND went on (saved: a restart keeps it)
    property real awayFrom: 0     // the stretch the history shows first
    property real awayTo: 0
    signal missed(var list)
    function away(e: var): bool { return awayFrom > 0 && e.time >= awayFrom && e.time <= awayTo; }
    onDndChanged: {
        if (!loaded) return;
        saveTimer.restart();
        if (dnd) { dndSince = Date.now(); return; }
        const from = dndSince;
        dndSince = 0;
        const list = from ? entries.filter(e => e.time >= from) : [];
        if (!list.length) return;
        awayFrom = from;
        awayTo = Date.now();
        missed(list);
    }
    onPanelOpenChanged: if (!panelOpen && awayFrom) { awayFrom = 0; awayTo = 0; }

    // live notification objects by entry key (not saved)
    property var live: ({})

    // ── snoozed: gone from the screen, back later as a fresh pop-up
    // (snooze.js; saved, so a restart doesn't lose them) ──
    property var snoozed: []        // [{ key, until }]
    signal returned(var entry)      // one's time has come: pop it up again
    function snooze(key: real, choice: string): bool {
        const u = Snooze.until(choice, Date.now());
        if (!u || !entries.some(e => e.key === key)) return false;
        snoozed = Snooze.add(snoozed, key, u);
        saveTimer.restart();
        return true;
    }
    function snoozedUntil(key: real): real { return Snooze.when(snoozed, key); }
    Timer {
        interval: 5000
        repeat: true
        running: root.loaded && root.snoozed.length > 0
        onTriggered: {
            const keys = root.entries.map(e => e.key);
            const r = Snooze.split(Snooze.prune(root.snoozed, keys), Date.now());
            if (r.waiting.length === root.snoozed.length) return;
            root.snoozed = r.waiting;
            saveTimer.restart();
            for (const k of r.due) {
                const e = root.entries.find(x => x.key === k);
                if (!e) continue;
                // it comes back as new: on top of the history, with the time now
                const back = Object.assign({}, e, { time: Date.now() });
                root.entries = [back, ...root.entries.filter(x => x.key !== k)];
                root.returned(back);
            }
        }
    }

    // ── per-app rules (Customise → Pop-ups): normal | corner | island | sticky | quiet ──
    function rule(e: var): string { return Look.v.popApps[e?.appName ?? ""] ?? "normal"; }
    function showsOnIsland(e: var): bool { const r = rule(e); return r !== "corner" && r !== "quiet"; }
    function showsInCorner(e: var): bool { const r = rule(e); return Look.v.popCorner && r !== "island" && r !== "quiet"; }
    // the apps to set rules for: the ones in the history, and any with a rule already
    readonly property var apps: [...new Set([...(Demo.on ? realEntries : entries).map(e => e.appName), ...Object.keys(Look.v.popApps)].filter(Boolean))].sort((x, y) => x.localeCompare(y))
    function setRule(app: string, r: string): void {
        const m = Object.assign({}, Look.v.popApps);
        if (r === "normal") delete m[app]; else m[app] = r;
        Look.set("popApps", m);
    }

    function record(n: Notification): var {
        const e = {
            key: Date.now() * 1000 + (++serial % 1000),
            time: Date.now(),
            appName: n.appName,
            summary: n.summary,
            body: n.body,
            // no app icon: the image-path hint (notify-send -i), which outlives
            // a restart where `image` (an image:// one) doesn't
            appIcon: n.appIcon || String(n.hints?.["image-path"] ?? n.hints?.["image_path"] ?? ""),
            image: n.image,
            urgency: n.urgency,
            actions: n.actions.map(a => ({ id: a.identifier, label: a.text }))
        };
        live[e.key] = n;
        // the app closed it (read elsewhere, replaced…): drop it
        n.closed.connect(() => { if (root.live[e.key] === n) { delete root.live[e.key]; root.drop(e.key); } });
        if (Demo.on) realEntries = [e, ...realEntries].slice(0, limit);
        else entries = [e, ...entries].slice(0, limit);
        return e;
    }

    // a replaced notification (same id, new text) updates its entry
    function refresh(key: real): void {
        const n = live[key];
        if (!n) return;
        entries = entries.map(e => e.key === key ? Object.assign({}, e, { summary: n.summary, body: n.body, image: n.image, time: Date.now() }) : e);
    }

    function notif(key: real): Notification { return live[key] ?? null; }

    // run an action ("default" = clicking it) if the app still has it open
    function invoke(key: real, action: string): bool {
        const a = notif(key)?.actions.find(x => x.identifier === action);
        if (a) a.invoke();
        return !!a;
    }

    // remove from the history and tell the app it was dismissed
    function remove(key: real): void {
        const n = live[key];
        delete live[key];
        if (n) n.dismiss();
        drop(key);
    }
    function drop(key: real): void {
        entries = entries.filter(e => e.key !== key);
        realEntries = realEntries.filter(e => e.key !== key);
    }
    // every entry of one app (by name)
    function removeApp(app: string): void {
        // plain keys first: elements read from the entries list point into it
        // by position, so removing as we go would hit the wrong ones
        const keys = entries.filter(e => e.appName === app).map(e => e.key);
        for (const k of keys) remove(k);
    }
    function clear(): void {
        if (Demo.on) { entries = []; return; } // only the made-up ones
        const all = live;
        live = {};          // so the closed handlers below don't edit entries mid-way
        entries = [];
        for (const k in all) all[k]?.dismiss();
    }

    // ── persistence ──
    property bool loaded: false
    onEntriesChanged: if (loaded && !Demo.on) saveTimer.restart()
    Timer {
        id: saveTimer
        interval: 800
        onTriggered: store.setText(JSON.stringify({
            dnd: root.dnd,
            dndSince: root.dndSince,
            snoozed: root.snoozed,
            // images from image-data hints don't survive a restart
            entries: (Demo.on ? root.realEntries : root.entries).map(e => Object.assign({}, e, {
                image: /^(\/|file:)/.test(e.image ?? "") ? e.image : "",
                actions: []
            }))
        }))
    }
    FileView {
        id: store
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/bead/notifications.json"
        blockLoading: true
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.entries = d.entries ?? [];
                root.dnd = !!d.dnd;
                root.dndSince = root.dnd ? (d.dndSince || Date.now()) : 0;
                root.snoozed = Array.isArray(d.snoozed) ? d.snoozed.filter(x => x && x.key && x.until) : [];
            } catch (e) {}
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true // first run: no file yet
    }
}
