pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "demo.js" as DemoData

// Demo mode, for screenshots and the demo reel (tools/screenshots.sh,
// tools/clip.sh): while it's on, bead shows made-up things instead of yours
// (services/demo.js): notifications, Wi-Fi, Bluetooth, the clipboard, the
// overview's windows, what's playing, your name, and no Discord. Nothing it
// shows is saved, and a restart turns it off.
//   qs ipc call demo on | off | notify N   (N: which made-up pop-up)
// Dev only: `demo pop KIND` shows one of the island's pop-ups; `demo worst` swaps in the worst realistic data (demo.js `worst`)
// and `demo toast N` / `demo notify N` step through it; `demo kind` goes back.
Singleton {
    id: root
    property bool on: false
    property string data: "demo"            // "demo" | "worst"
    readonly property bool worst: on && data === "worst"
    readonly property var w: DemoData.worst.player
    signal toastWanted(string icon, string text, string tone)
    signal popWanted(string kind)

    // what's playing, made up: shaped like an MprisPlayer, so the media views
    // take it as one. Its buttons work on it alone; your player is untouched.
    readonly property QtObject player: QtObject {
        property string identity: root.worst ? root.w.identity : "Spotify"
        property string desktopEntry: root.worst ? root.w.desktopEntry : "spotify"
        property string trackTitle: root.worst ? root.w.trackTitle : "Slow Light"
        property string trackArtist: root.worst ? root.w.trackArtist : "Coastal Hours"
        property string trackAlbum: root.worst ? root.w.trackAlbum : "Long Weekend"
        property string trackArtUrl: root.worst ? root.w.trackArtUrl : Qt.resolvedUrl("../data/demo-cover.jpg")
        property real length: root.worst ? root.w.length : 228
        property real position: 71
        property bool isPlaying: true
        property real volume: 0.6
        property bool shuffle: false
        property var loopState: MprisLoopState.None
        readonly property bool canControl: true
        readonly property bool canTogglePlaying: true
        readonly property bool canGoNext: true
        readonly property bool canGoPrevious: true
        readonly property bool canSeek: true
        readonly property bool volumeSupported: true
        readonly property bool shuffleSupported: true
        readonly property bool loopSupported: true
        function togglePlaying(): void { isPlaying = !isPlaying; }
        function next(): void { position = 0; }
        function previous(): void { position = 0; }
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.on && root.player.isPlaying
        onTriggered: root.player.position = (root.player.position + 1) % root.player.length
    }

    // the island's update view while it runs and after it fails (nothing runs);
    // "off" puts back what was there. `updates previewReview/previewDone` show the rest
    property var updatesWas: null
    function updatePreview(state: string): void {
        if (state === "off") {
            if (updatesWas) { Updates.phase = ""; Updates.shown = false; Updates.needsRestart = updatesWas.needsRestart; Updates.updated = updatesWas.updated; Updates.error = ""; Updates.failedStage = ""; }
            updatesWas = null;
            return;
        }
        if (Updates.running && !updatesWas) return; // a real one
        if (!updatesWas) updatesWas = { needsRestart: Updates.needsRestart, updated: [...Updates.updated] };
        Updates.counts = { repo: 212, aur: 4, flatpak: 3 };
        if (state === "running") {
            Updates.stage = root.worst ? "aur" : "repo";
            Updates.current = root.worst ? "visual-studio-code-insiders-bin" : "linux-cachyos";
            Updates.doing = root.worst ? "building" : "upgrading";
            Updates.stepI = root.worst ? 3 : 87; Updates.stepN = root.worst ? 4 : 212;
            Updates.phase = "running";
        } else if (state === "failed") {
            Updates.error = root.worst ? "error: failed to commit transaction (conflicting files) python-pip: /usr/lib/python3.13/site-packages/pip/__init__.py exists in filesystem" : "error: failed to commit transaction";
            Updates.failedStage = "repo";
            Updates.phase = "failed";
        }
        Updates.shown = true;
    }

    IpcHandler {
        target: "demo"
        function on(): void { root.on = true; }
        function off(): void { kind(); root.updatePreview("off"); if (Passkey.req?.demo) Passkey.preview("cancelled"); root.on = false; }   // and the worst case's live chips go too
        function notify(i: int): void { Notifs.demoNotify(i); }
        function worst(): void {
            root.on = true; root.data = "worst"; root.player.position = root.w.position;
            for (const a of DemoData.worst.activities) Activities.set(a.id, a.icon, a.label, a.progress);
        }
        function kind(): void {
            root.data = "demo"; root.player.position = 71;
            Activities.items = Activities.items.filter(i => !DemoData.worst.activities.some(a => a.id === i.id));
        }
        // the island's pop-up KIND, as its real trigger shows it, without
        // changing anything: volume mic brightness workspace notif call timerdone recstart
        function pop(kind: string): void {
            if (!root.on) return;
            if (kind.startsWith("passkey-")) return Passkey.preview(kind.slice(8));
            if (kind.startsWith("update-")) return root.updatePreview(kind.slice(7));
            root.popWanted(kind);
        }
        function toast(i: int): void {
            const t = DemoData.worst.toasts[((i % DemoData.worst.toasts.length) + DemoData.worst.toasts.length) % DemoData.worst.toasts.length];
            if (root.on) root.toastWanted(t.icon, t.text, t.tone);
        }
    }
}
