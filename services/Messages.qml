pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "messages.js" as MJ

// Messages (modules/messages/MessagesWindow.qml): your texts with your phone's
// contacts, over Bluetooth (services/PhoneData.qml reads and sends them). The
// phone only lists recent ones, and an iPhone none you sent, so every one seen
// and sent here is kept in ~/.local/state/bead/messages.json (only you can read it).
//   bead messages [NUMBER]   ·   qs -p ~/.local/share/bead ipc call messages open|to NUMBER|status
Singleton {
    id: root

    property bool open: false
    property string current: ""        // the conversation shown (messages.js key), "" for none
    property string currentNumber: ""  // its number, for one with nothing in it yet
    property string currentName: ""
    property bool composing: false     // New Message: picking who to
    property string tab: "messages"    // the window's: messages | contacts
    property var card: null            // the Contacts tab's person

    property var history: []           // oldest first (messages.js)
    property var readUntil: ({})       // key → when you last looked (epoch s)
    property var fresh: ({})           // uids that arrived while open: their bubbles animate in
    property bool loaded: false

    function clock(t: real): string { return Qt.formatTime(new Date(t * 1000), Look.v.clock24 ? "HH:mm" : "h:mm AP"); }
    readonly property var threads: MJ.threads(history, PhoneData.nameFor, readUntil)
    readonly property int unread: threads.reduce((n, t) => n + t.unread, 0)
    readonly property var thread: threads.find(t => t.key === current) ?? null
    readonly property string title: thread?.name ?? (currentName || PhoneData.nameFor(currentNumber) || currentNumber)
    readonly property string number: thread?.number ?? currentNumber
    readonly property var bubbles: current ? MJ.bubbles(MJ.conversation(history, current), Date.now() / 1000, clock) : []

    // the phone's state, in words, for the window
    readonly property bool canSend: PhoneData.address !== ""
    readonly property string problem: !PhoneData.address ? "No phone paired over Bluetooth"
        : PhoneData.messagesError === "denied" ? "Your iPhone isn't sharing texts. On the phone: Settings → Bluetooth → ⓘ beside this computer → Show Notifications"
        : PhoneData.messagesError === "unreachable" ? "Your phone is out of reach"
        : ""

    function show(number: string, name: string): void {
        open = true;
        if (number) pick(number, name);
    }
    function pick(number: string, name: string): void {
        composing = false;
        current = MJ.key(number);
        currentNumber = number;
        currentName = name || "";
        markRead();
    }
    function compose(): void { tab = "messages"; composing = true; current = ""; }
    function markRead(): void {
        if (!current || !open) return;
        const t = thread;
        if (!t || (readUntil[current] ?? 0) >= t.time) return;
        const r = Object.assign({}, readUntil);
        r[current] = t.time;
        readUntil = r;
        save();
    }
    onOpenChanged: if (open) { markRead(); PhoneData.syncMessages(); } else fresh = ({})

    // ── the phone's listing, folded in ──
    function fold(): void {
        if (!loaded) return;
        const next = MJ.merge(history, PhoneData.messages);
        const got = MJ.arrived(history, next);
        if (!got.length && next.length === history.length) { history = next; return; }
        if (open) { const f = Object.assign({}, fresh); got.forEach(u => f[u] = true); fresh = f; }
        history = next;
        markRead();
        save();
    }
    Connections { target: PhoneData; function onMessagesChanged() { root.fold(); } }
    // a text came in (the iPhone's notification over ANCS): read the inbox now
    Connections {
        target: PhoneNotifs
        function onPosted(app: string, title: string) { if (app === "com.apple.MobileSMS") pull.restart(); }
    }
    Timer { id: pull; interval: 1500; onTriggered: PhoneData.syncMessages() }
    // while the window's open: every minute
    Timer { running: root.open && root.canSend; interval: 60000; repeat: true; onTriggered: PhoneData.syncMessages() }

    // ── sending: one at a time, each with its own bubble ──
    property var queue: []
    function send(text: string): void {
        const body = text.trim();
        if (!body || !number) return;
        const m = { uid: "local:" + Date.now() + ":" + Math.floor(Math.random() * 1e6), folder: "sent", name: title, number: number,
                    text: body, time: Date.now() / 1000, read: true, state: "sending", detail: "" };
        const f = Object.assign({}, fresh); f[m.uid] = true; fresh = f;
        history = history.concat([m]);
        queue = queue.concat([m.uid]);
        save();
        next();
    }
    function retry(uid: string): void {
        if (!history.some(m => m.uid === uid)) return;
        setState(uid, "sending", "");
        queue = queue.concat([uid]);
        next();
    }
    function remove(uid: string): void {
        history = history.filter(m => m.uid !== uid);
        save();
    }
    function setState(uid: string, state: string, detail: string): void {
        history = history.map(m => m.uid === uid ? Object.assign({}, m, { state: state, detail: detail }) : m);
    }
    property string sendingUid: ""
    function next(): void {
        if (sender.running || !queue.length) return;
        const uid = queue[0];
        queue = queue.slice(1);
        const m = history.find(x => x.uid === uid);
        if (!m) return next();
        if (!PhoneData.address) { setState(uid, "failed", "No phone connected"); save(); return next(); }
        sendingUid = uid;
        sender.command = [Paths.cmd("bead-btphone"), PhoneData.address, "send", m.number, m.text];
        sender.running = true;
    }
    Process {
        id: sender
        stdout: StdioCollector {
            onStreamFinished: {
                let r; try { r = JSON.parse(text.trim().split("\n").pop()); } catch (e) { r = {}; }
                root.setState(root.sendingUid, r.sent ? "" : "failed", r.sent ? "" : r.detail || "The phone didn't take it");
                root.save();
                if (r.sent) pull.restart();
            }
        }
        onExited: Qt.callLater(root.next)
    }

    // ── kept ──
    FileView {
        id: store
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/bead/messages.json"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const d = JSON.parse(text());
                // one still "sending" when bead stopped didn't go
                root.history = (d.history ?? []).map(m => m.state === "sending" ? Object.assign({}, m, { state: "failed", detail: "Interrupted" }) : m);
                root.readUntil = d.readUntil ?? {};
            } catch (e) {}
            root.loaded = true;
            root.fold();
        }
        onLoadFailed: { root.loaded = true; root.fold(); }
        onSaved: Quickshell.execDetached(["chmod", "600", path])
    }
    function save(): void { if (loaded) saver.restart(); }
    Timer { id: saver; interval: 400; onTriggered: { Quickshell.execDetached(["mkdir", "-p", store.path.replace(/\/[^/]*$/, "")]); store.setText(JSON.stringify({ history: root.history, readUntil: root.readUntil })); } }

    IpcHandler {
        target: "messages"
        function open(): void { root.open = true; }
        function close(): void { root.open = false; }
        function toggle(): void { root.open = !root.open; }
        function to(number: string): void { root.tab = "messages"; root.show(number, ""); }
        function contacts(): void { root.tab = "contacts"; root.open = true; }
        function compose(): void { root.compose(); root.open = true; }
        // the Contacts tab, on the first person matching some words
        function contact(words: string): void { root.card = PhoneData.find(words)[0] ?? null; root.tab = "contacts"; root.open = true; }
        function status(): string { return JSON.stringify({ kept: root.history.length, threads: root.threads.length, unread: root.unread, sending: root.queue.length + (sender.running ? 1 : 0) }); }
    }
}
