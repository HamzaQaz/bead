pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import "calls.js" as C

// A phone over Bluetooth: this computer as its speaker, and as its hands-free
// kit for calls.
//   Calls: PipeWire's telephony service (org.pipewire.Telephony, run by
//   WirePlumber) has each connected phone and its calls. bead watches it with
//   `gdbus monitor` and reads it with busctl; Answer and Hang up are its methods.
//   The island rings with the caller and shows the call while it's on.
//   Speaker: connecting the phone is enough when PipeWire plays its audio by
//   itself; when it only offers it as an input, bead loops it to the speakers.
Singleton {
    id: root

    property list<var> calls: []        // { path, gateway, address, state, number, name }
    property list<var> gateways: []     // phones connected for calls: { path, address }
    readonly property var ringing: C.ringing(calls)
    readonly property var current: C.current(calls)
    property real since: 0              // when the current call was answered
    property real now: Date.now()
    readonly property string elapsed: current?.state === "active" && since ? C.duration(now - since) : C.stateText(current)
    signal rang(var call)
    signal ended(var call)

    // who: the contact's name (services/PhoneData.qml), else what the phone said
    function who(call: var): string { return !call ? "" : (call.name ? "" : PhoneData.nameFor(call.number)) || C.who(call); }
    // a call from this computer, through the phone (its hands-free link)
    function dial(number: string): bool {
        const g = gateways[0];
        if (!g || !number) return false;
        Quickshell.execDetached(["busctl", "--user", "call", "org.pipewire.Telephony", g.path, C.AG, "Dial", "s", number]);
        return true;
    }
    function answer(): void { if (ringing) callMethod(ringing.path, "Answer"); }
    function hangup(): void {
        const c = ringing ?? current;
        if (c) callMethod(c.path, "Hangup");
    }
    function callMethod(path: string, method: string): void {
        Quickshell.execDetached(["busctl", "--user", "call", "org.pipewire.Telephony", path, C.CALL, method]);
    }

    // a phone's name, for "Calling from iPhone"
    function phoneName(address: string): string {
        return (Bluetooth.defaultAdapter?.devices?.values ?? []).find(d => d.address === address)?.name ?? "phone";
    }

    // ── reading the telephony service ──
    Process {
        id: watcher
        running: true
        command: ["gdbus", "monitor", "--session", "--dest", "org.pipewire.Telephony"]
        stdout: SplitParser { onRead: readSoon.restart() }
        onExited: rewatch.restart()   // WirePlumber restarted, or not up yet
    }
    Timer { id: rewatch; interval: 5000; onTriggered: { watcher.running = true; readSoon.restart(); } }
    Timer { id: readSoon; interval: 120; onTriggered: reader.running = true }
    Process {
        id: reader
        running: true
        command: ["busctl", "--user", "--json=short", "call", "org.pipewire.Telephony", "/org/pipewire/Telephony", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        stdout: StdioCollector {
            onStreamFinished: {
                const r = C.parse(text);
                const wasRinging = root.ringing, wasCurrent = root.current;
                root.gateways = r.gateways;
                root.calls = r.calls;
                if (root.ringing && root.ringing.path !== wasRinging?.path) root.rang(root.ringing);
                if (root.current?.state === "active" && (wasCurrent?.path !== root.current.path || wasCurrent?.state !== "active")) root.since = Date.now();
                if (!root.current && !root.ringing && (wasCurrent || wasRinging)) { root.since = 0; root.ended(wasCurrent ?? wasRinging); }
            }
        }
    }
    // the call's clock
    Timer { running: !!root.current; interval: 1000; repeat: true; triggeredOnStart: true; onTriggered: root.now = Date.now() }

    // ── the phone as a speaker ──
    property string speakerBusy: ""     // the address being switched
    function setSpeaker(address: string, on: bool): void {
        if (!address || speaker.running) return;
        if (!on) PhoneBt.onPurpose(address);   // not "the phone left": no proximity lock
        speakerBusy = address;
        speaker.command = ["sh", Quickshell.shellPath("services/phone-speaker.sh"), address, on ? "on" : "off"];
        speaker.running = true;
    }
    Process {
        id: speaker
        stdout: StdioCollector { onStreamFinished: root.speakerResult = text.trim() }
        onExited: root.speakerBusy = ""
    }
    property string speakerResult: ""   // playing | looped | connected (no audio yet) | failed | off

    // a phone that connects by itself (from its own Bluetooth menu) gets the same
    Instantiator {
        model: Bluetooth.defaultAdapter?.devices ?? null
        delegate: Connections {
            required property var modelData
            target: modelData
            function onConnectedChanged() {
                if (modelData.connected && C.isPhone(modelData.icon) && !root.speakerBusy) {
                    ensure.command = ["sh", "-c", 'sleep 2; exec sh "$0" "$1" ensure', Quickshell.shellPath("services/phone-speaker.sh"), modelData.address];
                    ensure.running = true;
                }
            }
        }
    }
    Process { id: ensure }

    IpcHandler {
        target: "calls"
        function status(): string { return JSON.stringify({ gateways: root.gateways, calls: root.calls, elapsed: root.elapsed }); }
        function answer(): void { root.answer(); }
        function hangup(): void { root.hangup(); }
        function speaker(address: string, on: string): string { root.setSpeaker(address, on !== "off"); return "switching"; }
        function result(): string { return root.speakerResult; }
    }
}
