pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// An iPhone's notifications over Bluetooth LE (bin/bead-ancs, Apple's ANCS):
// they arrive as ordinary notifications (per-app rules, Do Not Disturb and the
// history all apply), with the phone's own buttons. On with Settings.iphoneNotifs
// (Settings → Phone). The helper advertises so a paired iPhone in range
// connects by itself; pair() lets a new one pair for a minute.
Singleton {
    id: root

    readonly property bool on: Settings.iphoneNotifs
    property string state: "off"      // off | waiting | connected | ready | error
    property string device: ""
    property string detail: ""
    property bool pairing: false
    property string passkey: ""       // the code the iPhone shows while pairing
    property int count: 0             // shown since bead started
    property string name: ""          // what this computer is called on the iPhone

    // one arrived from the phone: its app (com.apple.MobileSMS for a text) and title
    signal posted(app: string, title: string)
    function pair(): void { if (helper.running) helper.write("pair\n"); }

    Process {
        id: helper
        running: root.on
        command: [Paths.cmd("bead-ancs")]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                let m; try { m = JSON.parse(line); } catch (e) { return; }
                if (m.state !== undefined) { root.state = m.state; root.device = m.device ?? root.device; root.detail = m.detail ?? ""; }
                if (m.pairing !== undefined) { root.pairing = m.pairing; root.passkey = m.passkey ?? ""; }
                if (m.posted) { root.count++; root.posted(m.posted.id ?? "", m.posted.title ?? ""); }
                if (m.name) root.name = m.name;
            }
        }
        onRunningChanged: if (!running) { root.pairing = false; root.passkey = ""; if (!root.on) root.state = "off"; }
        onExited: code => { if (root.on) { if (root.state !== "error") root.state = "error"; if (!root.detail) root.detail = "Stopped (" + code + ")"; again.restart(); } }
    }
    // it stopped by itself (Bluetooth restarted): try again in a bit
    Timer { id: again; interval: 15000; onTriggered: if (root.on && !helper.running) helper.running = true }

    IpcHandler {
        target: "iphone"
        function status(): string { return JSON.stringify({ on: root.on, state: root.state, device: root.device, detail: root.detail, pairing: root.pairing, count: root.count }); }
        function pair(): void { root.pair(); }
        function enable(): void { Settings.iphoneNotifs = true; }
        function disable(): void { Settings.iphoneNotifs = false; }
    }
}
