pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Apps that stop responding. Hyprland notices (a window misses its pings) and
// opens hyprland-dialog ("An application TITLE - CLASS is not responding",
// Terminate / Wait). bead tucks that dialog away on a special workspace and
// asks on the island instead: tap to force quit. Left alone for a while, the
// dialog comes back where you are, so the choice never goes missing. When the
// app answers again (or closes), Hyprland closes its dialog, and the question
// goes too.
Singleton {
    id: root

    // { appPid, appAddr, title, cls, name, dialogPid, dialogAddr (no 0x) }
    property var app: null
    readonly property int promptMs: 15000
    signal frozen(var app)
    signal thawed()

    Connections {
        target: Hyprland
        function onRawEvent(e: HyprlandEvent): void {
            if (e.name === "openwindow") {
                const p = e.data.split(",");
                if (p[2] === "hyprland-dialog") { probe.addr = p[0]; probeSoon.restart(); }
            } else if (e.name === "closewindow" && root.app && e.data === root.app.dialogAddr) {
                // answered again, or gone: Hyprland closed its dialog
                root.app = null;
                giveBack.stop();
                root.thawed();
            }
        }
    }

    // a moment for the dialog's process to be listed
    Timer { id: probeSoon; interval: 120; onTriggered: probe.running = true }
    Process {
        id: probe
        property string addr: ""
        // which window the dialog is about: its --text names "TITLE - CLASS"
        // (either can hold " - ", so it's matched whole against every window),
        // then the dialog goes out of sight
        command: ["sh", "-c", `
            j=$(hyprctl clients -j) || exit 1
            dpid=$(printf '%s' "$j" | jq -r --arg a "0x$1" '.[] | select(.address == $a) | .pid')
            [ -n "$dpid" ] || exit 1
            what=$(tr '\\0' '\\n' < "/proc/$dpid/cmdline" | awk 'p { print; exit } $0 == "--text" { p = 1 }' | sed -n 's/^An application \\(.*\\) is not responding\\.$/\\1/p')
            [ -n "$what" ] || exit 1
            hyprctl dispatch "hl.dsp.window.move({ window = \\"address:0x$1\\", workspace = \\"special:bead-frozen\\", follow = false })" >/dev/null
            printf '%s' "$j" | jq -c --arg w "$what" --argjson d "$dpid" --arg da "$1" \\
                'first(.[] | select(.title + " - " + .class == $w)) | { appPid: .pid, appAddr: .address, title, cls: .class, dialogPid: $d, dialogAddr: $da }'`, "sh", addr]
        stdout: StdioCollector {
            onStreamFinished: {
                let a = null;
                try { a = JSON.parse(text); } catch (e) { return; }
                if (!a?.appPid) return;
                const entry = DesktopEntries.applications.values.find(d => d.id.toLowerCase().replace(/\.desktop$/, "") === a.cls.toLowerCase() || d.name.toLowerCase() === a.cls.toLowerCase());
                a.name = entry?.name || a.title || a.cls;
                root.app = a;
                giveBack.restart();
                root.frozen(a);
            }
        }
    }

    // no answer on the island: Hyprland's own dialog, where you are
    Timer {
        id: giveBack
        interval: root.promptMs + 500
        onTriggered: if (root.app) {
            const ws = Hyprland.focusedWorkspace?.id ?? 1;
            Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.window.move({ window = "address:0x${root.app.dialogAddr}", workspace = "${ws}", follow = true })`]);
        }
    }

    function forceQuit(): void {
        if (!app) return;
        giveBack.stop();
        Quickshell.execDetached(["sh", "-c", 'kill -KILL "$1" 2>/dev/null; kill "$2" 2>/dev/null', "sh", String(app.appPid), String(app.dialogPid)]);
        app = null;
    }
    function wait(): void {
        if (!app) return;
        giveBack.stop();
        Quickshell.execDetached(["kill", String(app.dialogPid)]);
        app = null;
    }

    IpcHandler {
        target: "frozen"
        function status(): string { return root.app ? root.app.name + " (pid " + root.app.appPid + ") isn't responding" : "nothing frozen"; }
        function forceQuit(): void { root.forceQuit(); }
        function wait(): void { root.wait(); }
    }
}
