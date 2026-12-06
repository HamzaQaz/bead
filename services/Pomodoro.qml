pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.config
import "pomodoro.js" as P

// Focus sessions. Starting one gives your second screen to a calm focus
// screen (modules/focus/FocusScreen.qml) until the focus block ends:
//   - nothing can go over it (a layer above every window, fullscreen ones too)
//   - an app opening on that screen is moved to the one you work on
//   - the windows already there are hidden under it (the mouse can't reach them)
//   - a bead restart keeps it (the state is saved in $XDG_RUNTIME_DIR)
// Ending early takes a deliberate hold on the focus screen. Then a break,
// which holds nothing, and you start the next round when you're ready.
// IPC "pomodoro": start <minutes>, end, status. Plain logic: pomodoro.js.
Singleton {
    id: root

    property var s: null                 // see pomodoro.js
    property real now: Date.now()
    readonly property string phase: s?.phase ?? ""
    readonly property bool active: s !== null
    readonly property bool locked: P.locked(s, now)
    readonly property real remaining: P.remaining(s, now)
    readonly property real progress: P.progress(s, now)
    readonly property string screen: s?.screen ?? ""
    property string main: ""             // the screen you work on

    // a second screen to hold, else focus sessions can't start
    readonly property string spare: P.focusScreen(Quickshell.screens.map(x => x.name), Settings.home || Hyprland.focusedMonitor?.name || "")
    readonly property bool possible: spare !== ""

    function start(focusMins: int, breakMins: int): void {
        if (!possible || locked) return;
        main = Settings.home || Hyprland.focusedMonitor?.name || "";
        set(P.start(focusMins, breakMins, spare, Date.now()));
        keepFocusOffIt();
    }
    function again(): void { if (s && !locked) { set(P.again(s, Date.now())); keepFocusOffIt(); } }
    function finish(): void { if (!locked) set(null); }
    function endEarly(): void { set(null); }        // the hold on the focus screen

    function set(v: var): void {
        s = v;
        now = Date.now();
        save.setText(JSON.stringify({ s: v, main: main }));
    }

    // ── the clock: once a second while a block runs ──
    Timer {
        running: root.phase === "focus" || root.phase === "break"
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now();
            if (!P.over(root.s, root.now)) return;
            const was = root.phase;
            root.set(P.next(root.s, root.now));
            Quickshell.execDetached(["pw-play", Paths.share + "/data/sounds/" + (was === "focus" ? "focus-done.wav" : "break-done.wav")]);
        }
    }

    // ── holding the screen ──
    function wsMonitor(name: string): string {
        const w = Hyprland.workspaces.values.find(x => x.name === name || String(x.id) === name);
        return w?.monitor?.name ?? "";
    }
    function mainWorkspace(): string {
        const m = Hyprland.monitors.values.find(x => x.name === main) ?? Hyprland.monitors.values.find(x => x.name !== screen);
        return m?.activeWorkspace ? String(m.activeWorkspace.id) : "";
    }
    // once, as a block starts: keyboard focus back to the screen you work on. Not
    // again while it runs: following the mouse onto the focus screen to hold
    // "end early" moves the monitor focus, and pulling it back warps the cursor
    function keepFocusOffIt(): void {
        if (Hyprland.focusedMonitor?.name === screen && main) Hyprland.dispatch(`hl.dsp.focus({ monitor = ${JSON.stringify(main)} })`);
    }
    Connections {
        target: Hyprland
        function onRawEvent(e: HyprlandEvent): void {
            if (!root.locked) return;
            if (e.name === "openwindow") {
                const o = P.opened(e.data);
                const to = root.mainWorkspace();
                if (o && to && root.wsMonitor(o.workspace) === root.screen)
                    Hyprland.dispatch(`hl.dsp.window.move({ window = ${JSON.stringify("address:" + o.address)}, workspace = ${JSON.stringify(to)}, follow = false })`);
            }
        }
    }

    // ── kept across a bead restart ──
    FileView {
        id: save
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/bead/focus.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.s = P.restore(d.s, Date.now());
                root.main = d.main ?? "";
                root.now = Date.now();
            } catch (e) { root.s = null; }
        }
    }

    IpcHandler {
        target: "pomodoro"
        function start(minutes: int): void { root.start(minutes > 0 ? minutes : 25, minutes >= 50 ? 10 : 5); }
        // no hold needed: for a script, or if the focus screen ever won't respond
        function end(): void { root.endEarly(); }
        function status(): string { return root.s ? root.phase + " " + P.clock(root.remaining) : "idle"; }
    }
}
