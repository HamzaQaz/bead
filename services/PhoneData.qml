pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// The phone's contacts and texts over Bluetooth (bin/bead-btphone): contacts
// name the island's callers and the texts; texts are read from the phone's
// inbox and sent through it. Contacts are kept in ~/.cache/bead/contacts.json
// (only you can read it) so names work while the phone is away.
Singleton {
    id: root

    property list<var> contacts: []     // { name, numbers }
    property list<var> messages: []     // { id, folder, name, number, text, time, read }, newest first
    property string contactsError: ""   // "" | denied | unreachable | failed
    property string messagesError: ""
    property string sendNote: ""
    // the text being written in Settings → Phone: to whom (the launcher's "Text" fills it in)
    property string composeTo: ""
    property string composeName: ""
    property real synced: 0
    readonly property bool busy: syncer.running || sender.running
    readonly property string address: PhoneBt.phone?.address ?? ""

    // a number → its contact's name ("" if none): matched on the last 9 digits
    readonly property var byNumber: {
        const m = {};
        for (const c of contacts) for (const n of c.numbers) { const d = digits(n); if (d) m[d] = c.name; }
        return m;
    }
    function digits(n: string): string { const d = String(n ?? "").replace(/\D/g, ""); return d.length >= 7 ? d.slice(-9) : d; }
    function nameFor(number: string): string { return byNumber[digits(number)] ?? ""; }
    // contacts matching some words (a name or a number), at most 8
    function find(q: string): var {
        const w = q.trim().toLowerCase();
        if (!w) return [];
        const d = digits(w);
        return contacts.filter(c => c.name.toLowerCase().includes(w) || (d.length >= 3 && c.numbers.some(n => n.replace(/\D/g, "").includes(d)))).slice(0, 8);
    }

    // ── syncing: contacts, then messages ──
    function sync(): void {
        if (!address || syncer.running) return;
        step = "contacts";
        syncer.command = [Paths.cmd("bead-btphone"), address, "contacts"];
        syncer.running = true;
    }
    function syncMessages(): void {
        if (!address || syncer.running) return;
        step = "messages";
        syncer.command = [Paths.cmd("bead-btphone"), address, "messages", "40"];
        syncer.running = true;
    }
    property string step: ""
    Process {
        id: syncer
        stdout: StdioCollector {
            onStreamFinished: {
                let m; try { m = JSON.parse(text.trim().split("\n").pop()); } catch (e) { m = { error: root.step, code: "failed" }; }
                if (m.contacts) { root.contacts = m.contacts; root.contactsError = ""; cache.setText(JSON.stringify(m.contacts)); }
                else if (m.messages) { root.messages = m.messages; root.messagesError = ""; root.synced = Date.now(); }
                else if (m.error === "contacts") root.contactsError = m.code || "failed";
                else if (m.error === "messages") root.messagesError = m.code || "failed";
            }
        }
        onExited: if (root.step === "contacts") Qt.callLater(root.syncMessages)
    }
    // while the phone is near: now and then
    Timer { running: !!PhoneBt.near && root.address !== ""; interval: 5 * 60 * 1000; repeat: true; triggeredOnStart: true; onTriggered: root.sync() }

    function send(number: string, text: string): void {
        if (!address || !number || !text.trim() || sender.running) return;
        sendNote = "Sending…";
        sender.command = [Paths.cmd("bead-btphone"), address, "send", number, text.trim()];
        sender.running = true;
    }
    Process {
        id: sender
        stdout: StdioCollector {
            onStreamFinished: {
                let m; try { m = JSON.parse(text.trim().split("\n").pop()); } catch (e) { m = {}; }
                root.sendNote = m.sent ? "Sent" : m.detail || "Couldn't send it";
                if (m.sent) syncLater.restart();
            }
        }
    }
    Timer { id: syncLater; interval: 3000; onTriggered: root.syncMessages() }

    FileView {
        id: cache
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/bead/contacts.json"
        printErrors: false
        atomicWrites: true
        onLoaded: { try { if (!root.contacts.length) root.contacts = JSON.parse(text()); } catch (e) {} }
        onSaved: Quickshell.execDetached(["chmod", "600", path])
    }

    IpcHandler {
        target: "phonedata"
        function status(): string { return JSON.stringify({ contacts: root.contacts.length, messages: root.messages.length, contactsError: root.contactsError, messagesError: root.messagesError }); }
        function sync(): void { root.sync(); }
    }
}
