pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Quickshell.Widgets
import "../../config/sizecheck.js" as SizeCheck
import "hover.js" as Hover
import "toastq.js" as ToastQ
import "../../services/demo.js" as DemoData
import "../../services/messages.js" as MJ
import qs.components
import qs.config
import qs.modules.dashboard
import "artglow.js" as Glow
import qs.services

// The island: one shape hanging from the top-center of the screen frame (clean
// rounded joints) that morphs between three states:
//   rest      a slim pill: the time and weather, or what is playing
//   activity  volume / mute / mic / brightness changed: icon, level, value
//             (scroll on it or drag the bar to adjust); workspace switched:
//             a dot per workspace, the current one long; a new notification;
//             a timer finishing; a screen recording starting
//   live      a running timer / stopwatch or screen recording rides on the pill
//             (click: pause / stop)
//   passkey   a password prompt: keyhold's passkeys (services/Passkey.qml) or
//             admin rights through polkit (services/Polkit.qml)
//   launcher  tap Super (global shortcut bead:launcher) or IPC "launcher":
//             apps, maths, > actions (LauncherView.qml); click outside closes
//   open      hover it (or the top edge) a moment: it grows into the dashboard
// It lives on one monitor ($BEAD_ISLAND_SCREEN or Settings, default the first screen). Hidden (IPC
// "island", saved across restarts), when a window on that monitor reaches up
// under it (so it never covers a URL bar), or under a fullscreen window, the
// resting pill tucks into the frame; activities still show (but not the
// workspace bar under fullscreen), and hovering the top edge
// still opens the dashboard (not under fullscreen).
// IPC targets: "island" (toggle | show | hide), "dashboard" (toggle | open |
// close | tab N), "osd" (brightnessUp/Down).
Scope {
    id: root

    // the island's monitor
    readonly property string homeName: Settings.home
    readonly property ShellScreen home: Quickshell.screens.find(s => s.name === homeName) ?? Quickshell.screens[0]

    // ── hidden (keybind), saved in $XDG_STATE_HOME/bead/island.json ──
    property bool hidden: false
    IpcHandler {
        target: "island"
        function toggle(): void { root.hidden = !root.hidden; }
        function show(): void { root.hidden = false; }
        function hide(): void { root.hidden = true; }
        // the media card without hovering (a keybind, or checking how it looks);
        // paused too: asked for, it shows the play button rather than nothing
        function media(): void { root.mediaPinned = !root.mediaPinned; }
        // keep the size just applied (the same as tapping the island's question)
        function keepSize(): string { if (!root.sizePending) return "nothing to confirm"; root.sizeKeep(); return "kept"; }
    }
    property bool mediaPinned: false
    property bool hiddenLoaded: false
    onHiddenChanged: if (hiddenLoaded) hiddenStore.setText(JSON.stringify({ hidden: hidden }))
    FileView {
        id: hiddenStore
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/bead/island.json"
        blockLoading: true
        printErrors: false
        atomicWrites: true
        onLoaded: { try { root.hidden = !!JSON.parse(text()).hidden; } catch (e) {} root.hiddenLoaded = true; }
        onLoadFailed: root.hiddenLoaded = true
    }

    // ── window manager ──
    readonly property HyprlandMonitor homeMonitor: Hyprland.monitors.values.find(m => m.name === home?.name) ?? null
    readonly property bool fullscreen: homeMonitor?.activeWorkspace?.hasFullscreen ?? false
    readonly property HyprlandWorkspace workspace: Hyprland.focusedWorkspace
    readonly property bool special: (workspace?.id ?? 1) < 0
    // existing normal workspaces (Hyprland drops empty ones) plus the current
    readonly property list<int> workspaceIds: {
        const ids = Hyprland.workspaces.values.map(w => w.id).filter(id => id > 0);
        if (workspace && workspace.id > 0 && !ids.includes(workspace.id)) ids.push(workspace.id);
        return ids.sort((a, b) => a - b).slice(0, 12);
    }
    onWorkspaceChanged: if (ready) flash("workspace", "")
    Connections {
        target: Hyprland
        function onRawEvent(e: var) {
            // special workspaces (SUPER+S…) toggle without changing the focused one
            if (root.ready && e.name === "activespecial") root.flash("workspace", "");
            if (/^(openwindow|closewindow|movewindow|changefloatingmode|fullscreen|workspace|activespecial|activewindow|focusedmon|moveworkspace|togglegroup|minimized)/.test(e.name))
                geometryTimer.restart();
        }
    }

    // ── windows under the island ──
    // the island's footprint in compositor pixels, below the frame: the resting
    // pill's height and a generous width (it grows with what it shows)
    readonly property real uiScale: parseFloat(Quickshell.env("QT_SCALE_FACTOR") || "1") || 1
    readonly property real zoneHalfW: 170 * uiScale
    readonly property real zoneBottom: Theme.frameThickness + 34 * uiScale + 4
    property bool covered: false
    // false until the first check: a freshly started island stays tucked
    // rather than popping out for a moment over a window that covers it
    property bool settled: false
    function checkCovered(): void {
        settled = true;
        const m = homeMonitor;
        if (!m) { covered = false; return; }
        const mo = m.lastIpcObject ?? {};
        const scale = mo.scale ?? 1;
        const mx = mo.x ?? 0, my = mo.y ?? 0, mw = (mo.width ?? 1920) / scale;
        const cx = mx + mw / 2;
        const ws = m.activeWorkspace?.id;
        const special = mo.specialWorkspace?.name ?? "";
        covered = Hyprland.toplevels.values.some(t => {
            const o = t.lastIpcObject;
            if (!o?.mapped || o.hidden || !o.at || !o.size) return false;
            if (o.workspace?.id !== ws && !(special && o.workspace?.name === special)) return false;
            const x = o.at[0], y = o.at[1], w = o.size[0];
            return y - my < root.zoneBottom && x < cx + root.zoneHalfW && x + w > cx - root.zoneHalfW;
        });
    }
    // geometry isn't pushed: refresh after window events (debounced), and poll
    // slowly for floating windows being dragged around
    Timer {
        id: geometryTimer
        interval: 80
        onTriggered: { Hyprland.refreshMonitors(); Hyprland.refreshToplevels(); settleTimer.restart(); }
    }
    Timer { id: settleTimer; interval: 120; onTriggered: root.checkCovered() }
    Timer { interval: 1500; repeat: true; running: true; triggeredOnStart: true; onTriggered: geometryTimer.restart() }

    // ── launcher ──
    property bool launcherOpen: false
    // workspace overview (Super+Tab); opening one closes the other
    property bool overviewOpen: false
    onOverviewOpenChanged: if (overviewOpen) launcherOpen = false
    property string launcherMode: ""
    onLauncherOpenChanged: if (!launcherOpen) { Ask.clear(); launcherMode = ""; } // closing stops a question in flight
    // opened or closed from a keybind (these IPC calls): the island morphs
    // about twice as fast and without overshoot, since a key has no momentum
    // and you do it many times a day. Clicks keep the full spring.
    property bool keyed: false
    function byKey(): void { keyed = true; keyedOff.restart(); }
    Timer { id: keyedOff; interval: 700; onTriggered: root.keyed = false }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.byKey(); root.launcherOpen = !root.launcherOpen; }
        function open(): void { root.byKey(); root.launcherOpen = true; }
        function close(): void { root.byKey(); root.launcherOpen = false; }
        // open asking Claude straight away
        function ask(question: string): void {
            search("?" + question);
            Ask.ask(question);
        }
        // open in a mode (";" clipboard, ":" emoji); again closes it
        function mode(prefix: string): void {
            root.byKey();
            if (root.launcherOpen && root.launcherMode === prefix) { root.launcherOpen = false; return; }
            search(prefix);
            root.launcherMode = prefix;
        }
        // open with text already typed
        function search(text: string): void {
            root.launcherSeed = text;
            if (root.launcherOpen) root.launcherSeedChanged();
            root.launcherOpen = true;
        }
    }
    property string launcherSeed: ""
    property real lastTap: 0
    function launcherTap(): void {
        const now = Date.now();
        if (now - lastTap < 300) return;
        lastTap = now;
        launcherOpen = !launcherOpen;
    }
    // bound in Hyprland as hl.dsp.global("bead:launcher") on a Super tap
    GlobalShortcut {
        appid: "bead"
        name: "launcher"
        description: "Toggle the launcher"
        // a real Super tap (a release bind) arrives as "released" only, a
        // dispatched one as "pressed" only: either toggles, a pair counts once
        onPressed: root.launcherTap()
        onReleased: root.launcherTap()
    }

    // bound in Hyprland as hl.dsp.global("bead:overview") on Super+Tab
    // push-to-talk dictation: hold, speak, release (Super+A)
    GlobalShortcut {
        appid: "bead"
        name: "dictate"
        description: "Hold to dictate (typed on release), or tap for hands-free live typing"
        onPressed: Dictation.keyDown()
        onReleased: Dictation.keyUp()
    }
    Process {
        id: looker
        property string what: ""
        stdinEnabled: true
        onRunningChanged: if (!running) clickRing.finish(false)
        stdout: SplitParser {
            onRead: line => {
                let m;
                try { m = JSON.parse(line); } catch (e) { return; }
                if (m.found) clickRing.show(m.found.x, m.found.y, m.found.label || looker.what);
                else if (m.error === "Stopped") root.toast("block", "Didn't click", "info", 1400);
                else if (m.error) root.toast("ads_click", m.error, "error", 3200);
                else if (m.clicked) root.toast("ads_click", "Clicked " + looker.what, "action", 1800);
            }
        }
    }
    // where a voice click will land, a moment before it does (Esc: don't)
    ClickRing {
        id: clickRing
        onGo: if (looker.running) looker.write("go\n")
        onCancelled: if (looker.running) looker.write("cancel\n")
    }

    // ── a moment to change your mind: things that can't be undone (closing
    // windows) wait ~1.4 s on the island first; tap it to stop them ──
    property var pendingRun: null
    function confirmThen(icon: string, text: string, run: var, ms: int): void {
        if (root.pendingRun) pendingTimer.triggered(); // the one before goes ahead
        root.pendingRun = run;
        pendingTimer.interval = ms || 1400;
        root.toast(icon, text + " \u00b7 tap to stop", "error", pendingTimer.interval + 200, { now: true });
        pendingTimer.restart();
    }
    function cancelPending(): void {
        if (!root.pendingRun) return;
        root.pendingRun = null;
        pendingTimer.stop();
        root.toast("block", "Stopped", "info", 1200, { now: true });
    }
    // which windows on workspace WS are terminals with something running in
    // them (closing those asks first, and would lose what's running): their
    // addresses, to THEN. "Something": a program other than a bare shell
    // (kitty running `htop` directly), or anything a shell is running.
    Process {
        id: busyCheck
        property var then: null
        stderr: StdioCollector { onStreamFinished: if (text) console.warn("voice: busy check:", text) }
        stdout: StdioCollector {
            onStreamFinished: {
                const f = busyCheck.then;
                busyCheck.then = null;
                if (f) f(text.split(/\s+/).filter(x => x));
            }
        }
    }
    function busyOn(ws: int, then: var): void {
        busyCheck.then = then;
        busyCheck.command = ["sh", "-c", `hyprctl clients -j | jq -r --argjson ws "$1" '.[] | select(.workspace.id == $ws) | select(.class | test("^(kitty|foot|footclient|alacritty|Alacritty|org[.]wezfurlong[.]wezterm|com[.]mitchellh[.]ghostty|konsole|org[.]kde[.]konsole|xterm|bead-.*)$")) | "\\(.address) \\(.pid)"' |
            while read -r a p; do for c in $(pgrep -P "$p"); do
                case $(ps -o comm= -p "$c") in
                kitten) continue ;; # kitty's own helpers
                sh|bash|zsh|fish|dash|nu|ksh|tcsh|elvish|xonsh) pgrep -P "$c" >/dev/null || continue ;;
                esac
                echo "$a"; break
            done; done`, "sh", String(ws)];
        busyCheck.running = true;
    }
    function names(ts: var): string { return nameList(ts.map(t => root.winName(t))); }
    function nameList(ns: var): string {
        const n = ns.filter((x, i, all) => all.indexOf(x) === i);
        return n.length > 3 ? n.slice(0, 2).join(", ") + " and " + (n.length - 2) + " more" : n.join(n.length === 2 ? " and " : ", ");
    }

    Timer {
        id: pendingTimer
        interval: 1400
        onTriggered: { const f = root.pendingRun; root.pendingRun = null; if (f) f(); }
    }

    Connections {
        target: Dictation
        function onFailed(why) { root.toast("mic_off", why, "error", 3500); }
    }
    // voice commands: hold, say what you want, release (Super+Space)
    GlobalShortcut {
        appid: "bead"
        name: "voice"
        description: "Hold to give a voice command"
        onPressed: Voice.start()
        onReleased: Voice.stop()
    }
    Connections {
        target: Voice
        function onFailed(why) { root.toast("mic_off", why, "error", 3500); }
        function onDecided(a, heard) { root.doVoice(a, heard); }
    }
    // "1 hour and thirty seconds", "an hour and a half", "90 seconds" -> ms (0 if none)
    function spokenDuration(text: string): real {
        const words = { a: 1, an: 1, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10,
            eleven: 11, twelve: 12, fifteen: 15, twenty: 20, thirty: 30, forty: 40, "forty-five": 45, fifty: 50, sixty: 60, ninety: 90 };
        const unit = { h: 3600, m: 60, s: 1 };
        const t = text.toLowerCase().replace(/-(?!five)/g, " ")
            .replace(/\bhalf (an|a) hour\b/g, "30 minutes").replace(/\bhalf (a|an) minute\b/g, "30 seconds");
        let total = 0;
        const re = /(\d+(?:\.\d+)?|[a-z-]+)\s+(hour|hr|minute|min|second|sec)s?\b(\s+and\s+a\s+half)?/g;
        let m;
        while ((m = re.exec(t)) !== null) {
            const n = /^\d/.test(m[1]) ? parseFloat(m[1]) : words[m[1]];
            if (n === undefined) continue;
            const u = unit[m[2][0]];
            total += (n + (m[3] ? 0.5 : 0)) * u;
        }
        return Math.round(total) * 1000;
    }
    // ── "again" and "undo" ──
    // each command leaves how to take itself back (remember), newest last; a
    // custom action's steps all go in one, so "undo" takes back the lot
    property var lastVoice: null   // { a, heard }
    property var undoLog: []       // [{ label, run }] of the last command
    property var recording: null   // where remember() writes while a command runs
    function remember(label: string, undo: var): void { if (root.recording) root.recording.push({ label: label, run: undo }); }
    // ── teaching: the last few commands, to save as one of your own ──
    property var said: []          // [{ a, heard }], newest last
    // a command as a step of a saved action. A toggle is saved as where it
    // ended up, so running it later can't flip it the wrong way
    function asSteps(e: var): var {
        const mine = Voice.custom.find(c => c.name === e.a.action);
        if (mine) return mine.steps.map(st => Object.assign({}, st, mine.text && st.text === undefined && st.do ? { text: e.a.text || e.heard } : {}));
        const st = { do: e.a.action };
        for (const k in e.a) if (k !== "action" && e.a[k] !== undefined && e.a[k] !== null && e.a[k] !== "") st[k] = e.a[k];
        if (e.on !== undefined) st.on = e.on;
        return [st];
    }
    readonly property var unteachable: ["ask", "look", "click", "reply", "layout_save"]
    function teachVoice(a: var): void {
        const name = String(a.text ?? "").trim();
        const take = root.said.slice(-Math.max(1, Math.min(5, a.count || 1)));
        if (!name) return root.toast("bolt", "Save it as what? \u201csave that as focus\u201d", "info", 3000);
        if (!take.length) return root.toast("bolt", "Nothing to save yet: say a command first", "info", 3000);
        const no = take.find(e => root.unteachable.includes(e.a.action));
        if (no) return root.toast("bolt", "\u201c" + no.heard + "\u201d can't be saved in a command", "info", 3200);
        const steps = [].concat(...take.map(e => root.asSteps(e)));
        root.confirmThen("bolt", "Saving \u201c" + Voice.norm(name) + "\u201d: " + take.map(e => e.heard.replace(/[.!?]+$/, "")).join(" \u2192 "), () => {
            const why = Voice.teach(name, steps);
            root.toast(why ? "error" : "bolt", why || "Saved \u00b7 say \u201c" + Voice.norm(name) + "\u201d", why ? "error" : "action", 2800);
        }, 3200);
    }
    function forgetVoice(a: var): void {
        const c = Voice.custom.find(x => x.name === a.text);
        if (!c) return;
        const label = c.phrases[0] ?? c.name.replace(/_/g, " ");
        root.confirmThen("delete", "Forgetting \u201c" + label + "\u201d", () => {
            root.toast("delete", Voice.forget(c.name) ? "Forgot \u201c" + label + "\u201d" : "Couldn't change voice.json", "info", 2200);
        }, 2600);
    }
    function doVoice(a: var, heard: string): void {
        if (a.action === "undo") return root.undoLast();
        if (a.action === "teach") return root.teachVoice(a);
        if (a.action === "forget") return root.forgetVoice(a);
        if (a.action === "again") {
            if (!root.lastVoice) return root.toast("replay", "Nothing to do again", "info", 2000);
            a = root.lastVoice.a;
            heard = root.lastVoice.heard;
        }
        const rec = [];
        root.recording = rec;
        root.runVoice(a, heard);
        root.recording = null;
        if (a.action === "none") return;
        root.lastVoice = { a: a, heard: heard };
        root.undoLog = rec;
        const on = a.action === "dnd" ? Notifs.dnd : a.action === "mute" ? Audio.muted : a.action === "mic_mute" ? Audio.micMuted : undefined;
        root.said = [...root.said.slice(-4), { a: a, heard: heard, on: on }];
    }
    function undoLast(): void {
        const log = root.undoLog;
        root.undoLog = [];
        if (!log.length) return root.toast("undo", root.lastVoice ? "That one can't be undone" : "Nothing to undo", "info", 2200);
        for (let i = log.length - 1; i >= 0; i--) log[i].run();
        root.toast("undo", "Undid " + log.map(x => x.label).filter((x, i, all) => all.indexOf(x) === i).join(", "), "action", 2200);
    }

    // ── windows, for voice ──
    function addr(t: var): string { return t.address.startsWith("0x") ? t.address : "0x" + t.address; }
    function windowsNow(): var { return Hyprland.toplevels.values.map(t => root.addr(t)); }
    function winName(t: var): string {
        const e = Apps.entryFor(t.wayland?.appId ?? t.lastIpcObject?.class ?? "");
        return e?.name || t.title || "the window";
    }
    function spokenWorkspace(heard: string): int {
        const m = heard.match(/(?:workspace|window|desktop|screen)\s+(?:number\s+)?(\w+)/i);
        const nums = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
        const n = m ? (parseInt(m[1]) || nums.indexOf(m[1].toLowerCase())) : 0;
        return n > 0 ? n : 0;
    }
    // a window by what you call its app: its class ("discord", the last part
    // of "com.discordapp.Discord"), the app's name ("vs code"), or its title.
    // "this"/"it"/nothing: the focused one
    function findWindow(said: string): var {
        const n = Voice.norm(said).replace(/\b(the|window|app|my)\b/g, " ").replace(/\s+/g, " ").trim();
        if (!n || /^(this|it|that|current|this one|active|focused)$/.test(n)) return Hyprland.activeToplevel;
        const flat = n.replace(/ /g, "");
        const named = Apps.search(n)[0];
        let best = null, score = 0;
        for (const t of Hyprland.toplevels.values) {
            const id = String(t.wayland?.appId ?? t.lastIpcObject?.class ?? "").toLowerCase();
            const short = id.split(".").pop().replace(/[^a-z0-9]/g, "");
            const cls = id.replace(/[^a-z0-9]/g, "");
            const e = Apps.entryFor(id);
            const ename = Voice.norm(e?.name ?? "").replace(/ /g, "");
            let v = 0;
            if (flat === short || flat === cls || (ename && flat === ename)) v = 1;
            else if (named && e && named.id === e.id) v = 0.95;
            else if (short.length >= 3 && (cls.includes(flat) || flat.includes(short))) v = 0.9;
            else if ((" " + Voice.norm(t.title ?? "") + " ").includes(" " + n + " ")) v = 0.8;
            else v = Math.max(Apps.similar(flat, short), ename ? Apps.similar(flat, ename) : 0) * 0.85;
            // the same app twice: the one where you are wins
            if (t.workspace?.id === Hyprland.focusedWorkspace?.id) v += 0.01;
            if (v > score) { score = v; best = t; }
        }
        return score >= 0.6 ? best : null;
    }
    // undoing an open: close the windows that appeared since, of that app
    function closeNew(before: var, names: var): void {
        const want = names.filter(x => x).map(x => String(x).toLowerCase().replace(/[^a-z0-9]/g, ""));
        const fresh = Hyprland.toplevels.values.filter(t => !before.includes(root.addr(t)));
        const mine = fresh.filter(t => {
            const id = String(t.wayland?.appId ?? t.lastIpcObject?.class ?? "").toLowerCase();
            const k = id.replace(/[^a-z0-9]/g, ""), short = id.split(".").pop().replace(/[^a-z0-9]/g, "");
            return want.some(w => w && (k === w || short === w || k.includes(w) || (short.length >= 3 && w.includes(short))));
        });
        for (const t of (mine.length ? mine : fresh.length === 1 ? fresh : []))
            Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.window.close({ window = "address:${root.addr(t)}" })`]);
    }
    Process {
        id: shooter
        property string q: ""
        command: [Paths.cmd("bead-look"), "shot"]
        stdout: SplitParser {
            onRead: line => {
                let m;
                try { m = JSON.parse(line); } catch (e) { return; }
                if (m.error) return root.toast("screenshot_monitor", m.error, "error", 3000);
                if (!m.dir) return;
                root.launcherSeed = "?" + shooter.q;
                if (root.launcherOpen) root.launcherSeedChanged();
                root.launcherOpen = true;
                Ask.askScreen(shooter.q, m.dir);
            }
        }
    }

    // run what the voice model picked; each says what it did on the island
    property bool voiceQuiet: false // running a step of your action: its own "say" speaks for it
    function runVoice(a: var, heard: string): void {
        const say = (icon, text) => { if (!root.voiceQuiet) root.toast(icon, text, "action", 2200); };
        const dispatch = lua => Quickshell.execDetached(["hyprctl", "dispatch", lua]);
        // layouts: the small model mixes up saving and setting one up; the words decide
        if (/\blayout\b/i.test(heard) || a.action === "layout_save" || a.action === "layout_open") {
            if (/\bsave\b/i.test(heard)) a = Object.assign({}, a, { action: "layout_save" });
            // saving needs the word "save"
            else if (a.action === "layout_save" || /\b(set\s*up|load|restore|bring\s+up|open|switch\s+to|go\s+to|use)\b/i.test(heard)) a = Object.assign({}, a, { action: "layout_open" });
        }
        switch (a.action) {
        case "timer": {
            // the words themselves first: small models mix up units
            const ms = root.spokenDuration(heard) || (((a.hours ?? 0) * 60 + (a.minutes ?? 0)) * 60 + (a.seconds ?? 0)) * 1000;
            if (!(ms > 0)) break;
            const id = Countdown.startTimer(ms, "");
            if (id > 0) remember("the timer", () => Countdown.stop(id));
            return say("timer", "Timer \u00b7 " + Countdown.fmtTotal(ms));
        }
        case "stopwatch": {
            const before = Countdown.items;
            Countdown.startStopwatch();
            remember("the stopwatch", () => Countdown.items = before.concat(Countdown.items.filter(i => i.kind !== "stopwatch" && !before.some(b => b.id === i.id))));
            return say("timer", "Stopwatch started");
        }
        case "stop_timers": { const before = Countdown.items; Countdown.stopAll(); remember("stopping timers", () => Countdown.items = before); return say("timer_off", "Timers stopped"); }
        case "play_pause": if (root.player?.canTogglePlaying) { const p = root.player; p.togglePlaying(); remember("play/pause", () => p.togglePlaying()); return say(root.player.isPlaying ? "pause" : "play_arrow", root.player.isPlaying ? "Paused" : "Playing"); } break;
        case "next_track": if (root.player?.canGoNext) { const p = root.player; p.next(); remember("the skip", () => p.previous()); return say("skip_next", "Next track"); } break;
        case "previous_track": if (root.player?.canGoPrevious) { const p = root.player; p.previous(); remember("going back", () => p.next()); return say("skip_previous", "Previous track"); } break;
        case "volume_set": case "volume_up": case "volume_down": {
            if (a.action === "volume_set" && a.level === undefined) break;
            const v = Audio.volume;
            Audio.setVolume(a.action === "volume_set" ? a.level / 100 : v + (a.action === "volume_up" ? 0.1 : -0.1));
            remember("the volume", () => { Audio.setVolume(v); root.flash("volume", ""); });
            root.flash("volume", "");
            return;
        }
        // `on` (in a saved command): which way, instead of the other way
        case "mute": if (a.on !== undefined && a.on === Audio.muted) return; Audio.toggleMute(); remember("mute", () => Audio.toggleMute()); root.flash("volume", ""); return;
        case "mic_mute": if (a.on !== undefined && a.on === Audio.micMuted) return; Audio.toggleMicMute(); remember("mic mute", () => Audio.toggleMicMute()); root.flash("mic", ""); return;
        case "open_app": {
            // small models sometimes leave the place in the name ("x on window 5"):
            // take it off, and read the workspace and "close the rest" from the
            // words too in case the model missed them
            const words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
            const place = /\s+(?:on|in|to|at)\s+(?:the\s+)?(?:workspace|window|desktop|screen)\s+(\w+).*$/i;
            const name = (a.app ?? "").replace(place, "").trim();
            const m = heard.match(/(?:workspace|window|desktop|screen)\s+(?:number\s+)?(\w+)/i);
            const spoken = m ? (parseInt(m[1]) || words.indexOf(m[1].toLowerCase())) : -1;
            // only when you said where (the model sometimes adds one of its own)
            const ws = !m ? 0 : spoken > 0 ? spoken : a.workspace > 0 ? a.workspace : 0;
            const alone = a.alone === true || /close\s+(?:all\s+)?(?:the\s+)?(?:other|rest|everything)/i.test(heard);
            const e = name ? Apps.search(name)[0] : null;
            if (!e) return root.toast("search_off", "No app called \u201c" + (name || heard) + "\u201d", "error", 2600);
            const before = root.windowsNow(), wasOn = Hyprland.focusedWorkspace?.name ?? "";
            remember("opening " + e.name, () => {
                root.closeNew(before, [e.startupClass, e.id, e.name, name]);
                if (ws && wasOn) dispatch(`hl.dsp.focus({ workspace = "${wasOn}" })`);
            });
            if (!ws) { Apps.launch(e); return say("open_in_new", "Opening " + e.name); }
            const there = alone ? Hyprland.toplevels.values.filter(t => t.workspace?.id === ws) : [];
            if (!there.length) {
                Apps.launchOn(e, ws);
                dispatch(`hl.dsp.focus({ workspace = "${ws}" })`);
                return say("open_in_new", "Opening " + e.name + " on " + ws);
            }
            // "close the rest": what's there closes, except terminals with
            // something running in them, which move to a free workspace (their
            // close would ask, and lose what's running). Shown first, with time
            // to stop it.
            const moved = []; // [address, from] once moved, for undo
            remember("making room", () => { for (const [ad, from] of moved) dispatch(`hl.dsp.window.move({ workspace = "${from}", window = "address:${ad}", follow = false })`); });
            root.busyOn(ws, busy => {
                const moving = there.filter(t => busy.includes(root.addr(t)));
                const closing = there.filter(t => !busy.includes(root.addr(t)));
                let spare = 0;
                for (let i = 1; !spare && i <= 20; i++)
                    if (i !== ws && !Hyprland.toplevels.values.some(t => t.workspace?.id === i)) spare = i;
                const parts = [];
                if (closing.length) parts.push("Closing " + root.names(closing));
                if (moving.length) parts.push(spare ? "moving " + root.names(moving) + " to " + spare + " (busy)" : "leaving " + root.names(moving) + " (busy)");
                parts.push("then " + e.name + " on " + ws);
                root.confirmThen(closing.length ? "close" : "move_item", parts.join(" \u00b7 "), () => {
                    for (const t of closing) dispatch(`hl.dsp.window.close({ window = "address:${root.addr(t)}" })`);
                    if (spare) for (const t of moving) {
                        dispatch(`hl.dsp.window.move({ workspace = "${spare}", window = "address:${root.addr(t)}", follow = false })`);
                        moved.push([root.addr(t), String(ws)]);
                    }
                    Apps.launchOn(e, ws);
                    dispatch(`hl.dsp.focus({ workspace = "${ws}" })`);
                }, 2600);
            });
            return;
        }
        case "window": {
            // something done to an open window, found by its app's name ("this": the focused one)
            const t = root.findWindow(a.app ?? "");
            if (!t) return root.toast("search_off", "No window like \u201c" + (a.app || heard) + "\u201d", "error", 2600);
            const ad = root.addr(t), name = root.winName(t), from = t.workspace?.name ?? "";
            const sel = `window = "address:${ad}"`;
            let op = String(a.op ?? "");
            // "send the terminal to 4": a move, whatever the model called it
            if (op !== "side_by_side" && /\b(move|send|put|throw|shift|take)\b/i.test(heard) && (root.spokenWorkspace(heard) || a.workspace > 0)) op = "move";
            switch (op) {
            case "focus": {
                const prev = Hyprland.activeToplevel;
                if (prev && prev !== t) { const pa = root.addr(prev); remember("switching to " + name, () => dispatch(`hl.dsp.focus({ window = "address:${pa}" })`)); }
                dispatch(`hl.dsp.focus({ ${sel} })`);
                return;
            }
            case "close": {
                const cls = t.wayland?.appId ?? t.lastIpcObject?.class ?? "";
                // a window can't come back, but its app can (once it's really closed)
                const e = Apps.entryFor(cls);
                let gone = false;
                if (e) remember("closing " + name + " (reopened)", () => { if (gone) Apps.launch(e); });
                root.confirmThen("close", "Closing " + name, () => { gone = true; dispatch(`hl.dsp.window.close({ ${sel} })`); });
                return;
            }
            case "move": {
                const ws = root.spokenWorkspace(heard) || (a.workspace > 0 ? a.workspace : 0);
                if (!ws) break;
                dispatch(`hl.dsp.window.move({ workspace = "${ws}", ${sel}, follow = false })`);
                if (from) remember("moving " + name, () => dispatch(`hl.dsp.window.move({ workspace = "${from}", ${sel}, follow = false })`));
                return say("move_item", "Moved " + name + " to " + ws);
            }
            case "fullscreen":
                dispatch(`hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", ${sel} })`);
                remember("fullscreen", () => dispatch(`hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", ${sel} })`));
                return;
            case "float":
                dispatch(`hl.dsp.window.float({ action = "toggle", ${sel} })`);
                remember("floating " + name, () => dispatch(`hl.dsp.window.float({ action = "toggle", ${sel} })`));
                return;
            case "side_by_side": {
                const u = root.findWindow(a.with_app ?? "");
                if (!u || u === t) return root.toast("search_off", "Which other window? \u201c" + (a.with_app || heard) + "\u201d", "error", 2600);
                // the two alone on one workspace (here, if they're all that's on it;
                // else the first empty one) tile side by side
                const here = Hyprland.focusedWorkspace?.id ?? 1, hereName = Hyprland.focusedWorkspace?.name ?? "";
                const on = id => Hyprland.toplevels.values.filter(w => w.workspace?.id === id);
                const ok = id => on(id).every(w => w === t || w === u);
                let to = ok(here) ? here : 0;
                for (let i = 1; !to && i <= 20; i++) if (on(i).length === 0) to = i;
                if (!to) break;
                const ua = root.addr(u), uFrom = u.workspace?.name ?? "";
                for (const [x, xa] of [[t, ad], [u, ua]]) if (x.workspace?.id !== to)
                    dispatch(`hl.dsp.window.move({ workspace = "${to}", window = "address:${xa}", follow = false })`);
                if (to !== here) dispatch(`hl.dsp.focus({ workspace = "${to}" })`);
                remember("side by side", () => {
                    if (from) dispatch(`hl.dsp.window.move({ workspace = "${from}", ${sel}, follow = false })`);
                    if (uFrom) dispatch(`hl.dsp.window.move({ workspace = "${uFrom}", window = "address:${ua}", follow = false })`);
                    if (hereName) dispatch(`hl.dsp.focus({ workspace = "${hereName}" })`);
                });
                return say("splitscreen", name + " and " + root.winName(u) + (to !== here ? " on " + to : ""));
            }
            }
            break;
        }
        case "look": {
            // a question about the screen: screenshot first (before anything
            // opens over it), then ask Claude with it in the launcher
            if (shooter.running) return;
            let q = a.text || heard;
            if (Voice.mentionsClip(heard) && Voice.clip) q = heard + "\n\nMy clipboard:\n" + Voice.clip;
            shooter.q = q;
            shooter.running = true;
            return;
        }
        case "click": {
            // "click the update button": Claude finds it on a screenshot of this
            // monitor (bin/bead-look), then the pointer moves there and clicks
            const what = String(a.text || heard.replace(/^\s*(click|press|tap|hit)\s+(on\s+)?/i, "")).replace(/\s+(on|in)\s+(the|my)\s+screen\b.*$/i, "").trim();
            if (!what) break;
            if (looker.running) return root.toast("ads_click", "Still looking…", "action", 1600);
            looker.what = what;
            looker.command = [Paths.cmd("bead-look"), "click", what, "--confirm"];
            looker.running = true;
            root.toast("ads_click", "Looking for " + what + "…", "action", 6000);
            return;
        }
        case "ssh": {
            // a new terminal with ssh in it; on a workspace if you said one.
            // No host said (or not one of yours): ask which, by voice or tap
            const m = heard.match(/(?:workspace|window|desktop|screen)\s+(?:number\s+)?(\w+)/i);
            const nums = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
            const spoken = m ? (parseInt(m[1]) || nums.indexOf(m[1].toLowerCase())) : -1;
            // only when you said where (the model sometimes adds one of its own)
            const ws = !m ? 0 : spoken > 0 ? spoken : a.workspace > 0 ? a.workspace : 0;
            const before = root.windowsNow(), wasOn = Hyprland.focusedWorkspace?.name ?? "";
            const open = host => {
                remember("the SSH session", () => {
                    root.closeNew(before, ["bead-ssh"]);
                    if (ws && wasOn) dispatch(`hl.dsp.focus({ workspace = "${wasOn}" })`);
                });
                const cmd = ["bead-term", "--class", "bead-ssh", "--title", "ssh " + host, "--", "ssh", "--", host];
                if (ws) {
                    dispatch(`hl.dsp.exec_cmd(${JSON.stringify(`[workspace ${ws}] ` + cmd.join(" "))})`);
                    dispatch(`hl.dsp.focus({ workspace = "${ws}" })`);
                } else Quickshell.execDetached(cmd);
                root.toast("terminal", "SSH \u00b7 " + host + (ws ? " on " + ws : ""), "action", 2200);
            };
            // the host only ever comes from your own words (a model will happily
            // guess one), minus the "on workspace N" and the filler; no ordinals
            // here ("two" is a workspace): those are for answering the question
            const hosts = Voice.sshHosts;
            const rest = heard.replace(/\b(?:on|in|to|at)?\s*(?:the\s+)?(?:workspace|window|desktop|screen)\s+(?:number\s+)?\w+/ig, " ")
                .replace(/\b(?:ssh|s s h|into|in to|open|start|a|an|new|terminal|session|connect|connection|to|me|please|the|server|shell|remote)\b/ig, " ").trim();
            // "ssh to the IP in my clipboard": a host from the clipboard (checked
            // to be just a host: it reaches a shell, so nothing else gets through)
            if (Voice.mentionsClip(heard) || /\b(that|this|the) (ip|address|server)\b/i.test(heard)) {
                const h = Voice.hostIn(Voice.clip);
                if (h && /^[A-Za-z0-9._@-]+$/.test(h) && !h.startsWith("-")) return open(h);
                if (Voice.mentionsClip(heard)) return root.toast("content_paste_off", "No server address on the clipboard", "error", 2600);
            }
            // or an address said out loud ("ssh to 10.0.0.5")
            const said = Voice.hostIn(heard.replace(/\s+dot\s+/gi, "."));
            if (said && /^[A-Za-z0-9._@-]+$/.test(said)) return open(said);
            const hit = rest ? Voice.matchOption(rest, hosts, false) : "";
            if (hit) return open(hit);
            if (!hosts.length) return root.toast("terminal", "No hosts in ~/.ssh/config", "error", 2600);
            Voice.ask("Which server?", hosts, open);
            return;
        }
        case "workspace": {
            if (!(a.workspace > 0)) break;
            const wasOn = Hyprland.focusedWorkspace?.name ?? "";
            if (wasOn) remember("the workspace switch", () => dispatch(`hl.dsp.focus({ workspace = "${wasOn}" })`));
            dispatch(`hl.dsp.focus({ workspace = "${a.workspace}" })`);
            return;
        }
        case "overview": root.overviewOpen = true; return;
        case "layout_save": {
            const n = (a.text || (heard.match(/\bas\s+(.+)$/i)?.[1] ?? "")).trim();
            const k = Layouts.key(n);
            if (!k) return root.toast("dashboard_customize", "Save it as what? \u201csave this layout as coding\u201d", "info", 3000);
            const old = Layouts.layouts[k] ?? null;
            remember("saving " + k, () => Layouts.put(k, old));
            Layouts.save(k, (name, count, wss) => say("dashboard_customize",
                (old ? "Updated \u201c" : "Saved \u201c") + name + "\u201d \u00b7 " + count + (count === 1 ? " window" : " windows") + " on " + wss.join(", ")));
            return;
        }
        case "layout_open": {
            const k = Layouts.find(a.text || heard);
            if (!k) return root.toast("dashboard_customize", Layouts.names.length
                ? "No layout like \u201c" + (a.text || heard) + "\u201d \u00b7 " + Layouts.names.join(", ")
                : "No layouts yet \u00b7 say \u201csave this layout as coding\u201d", "error", 3200);
            const p = Layouts.plan(k);
            if (!p.moves.length && !p.opens.length) return say("dashboard_customize", "\u201c" + k + "\u201d is already set up");
            const before = Hyprland.toplevels.values.map(t => root.addr(t));
            const moved = p.moves.map(m => ({ ad: root.addr(m.t), from: m.from }));
            remember("setting up " + k, () => {
                for (const m of moved) if (m.from) dispatch(`hl.dsp.window.move({ workspace = "${m.from}", window = "address:${m.ad}", follow = false })`);
                root.closeNew(before, p.opens.map(o => o.cls));
            });
            for (const m of p.moves) dispatch(`hl.dsp.window.move({ workspace = "${m.ws}", window = "address:${root.addr(m.t)}", follow = false })`);
            for (const o of p.opens) Apps.launchOn(o.e, o.ws);
            const bits = [];
            if (p.opens.length) bits.push("opening " + root.nameList(p.opens.map(o => o.e.name)));
            if (p.moves.length) bits.push("moving " + root.names(p.moves.map(m => m.t)));
            if (p.unknown.length) bits.push("can't open " + root.nameList(p.unknown));
            return say("dashboard_customize", "Setting up " + k + " \u00b7 " + bits.join(" \u00b7 "));
        }
        case "reply": {
            const text = String(a.text ?? "").trim();
            const want = Voice.norm(a.app ?? "").replace(/ /g, "");
            const app = e => Voice.norm(e.appName ?? "").replace(/ /g, "");
            const can = Notifs.entries.filter(e => Notifs.notif(e.key)?.hasInlineReply);
            const e = can.find(e => !want || app(e).includes(want) || (app(e).length >= 3 && want.includes(app(e))));
            if (!e) return root.toast("reply", "Nothing to reply to" + (want ? " from " + a.app : "") + " (it needs a notification with a reply box)", "error", 3200);
            if (!text) return root.toast("reply", "Reply what? \u201creply to that: on my way\u201d", "info", 2800);
            const who = e.summary || e.appName || "that";
            // read back first: what goes, and to whom; tap to stop
            root.confirmThen("reply", "Replying to " + who + ": \u201c" + text + "\u201d", () => {
                const n = Notifs.notif(e.key);
                if (!n) return root.toast("reply", "That message is gone", "error", 2400);
                n.sendInlineReply(text);
                Notifs.remove(e.key);
                root.toast("send", "Sent to " + who, "action", 1800);
            }, 3600);
            return;
        }
        case "wallpaper": {
            const k = Wallpaper.kind, c = Wallpaper.current;
            if (c) remember("the wallpaper", () => k === "live" ? Wallpaper.setLive(c) : Wallpaper.setStill(c));
            Wallpaper.random("");
        } return say("wallpaper", "New wallpaper");
        case "dnd": if (a.on !== undefined && a.on === Notifs.dnd) return; Notifs.dnd = !Notifs.dnd; remember("do not disturb", () => Notifs.dnd = !Notifs.dnd); return say(Notifs.dnd ? "do_not_disturb_on" : "notifications", Notifs.dnd ? "Do not disturb on" : "Do not disturb off");
        case "screenshot_area": Capture.shot("area"); return;
        case "screenshot_screen": Capture.shot("screen"); return;
        case "ask": {
            let q = a.text || heard;
            // "explain what I copied": the clipboard goes along with the question
            if (Voice.mentionsClip(heard) && Voice.clip) q = heard + "\n\nMy clipboard:\n" + Voice.clip;
            root.launcherSeed = "?" + q;
            if (root.launcherOpen) root.launcherSeedChanged();
            root.launcherOpen = true;
            Ask.ask(q);
            return;
        }
        }
        const mine = Voice.custom.find(c => c.name === a.action);
        if (mine) return root.runCustom(mine, mine.text ? (a.text || heard) : "", heard);
        root.toast("help", "Not a command: \u201c" + heard + "\u201d", "info", 2800);
    }
    // your action (services/Voice.qml): its steps in order. Built-in steps run
    // quietly; commands get what you said as $BEAD_TEXT, never in the command
    function runCustom(c: var, text: string, heard: string): void {
        const rec = root.recording;
        const step = i => {
            if (i >= c.steps.length) { if (c.say) root.toast("bolt", c.say, "action", 2200); return; }
            const st = c.steps[i];
            if (st.wait > 0) { later.start(Math.min(60000, st.wait), () => step(i + 1)); return; }
            if (st.run) Quickshell.execDetached({ command: ["sh", "-c", String(st.run)], environment: { BEAD_TEXT: text, BEAD_HEARD: heard, BEAD_CLIP: Voice.clip } });
            else if (st.do) {
                root.voiceQuiet = !!c.say;
                const outer = root.recording;
                root.recording = rec; // steps after a wait still undo with the rest
                root.runVoice(Object.assign({}, st, { action: st.do, text: st.text ?? text }), st.text ?? (text || heard));
                root.recording = outer;
                root.voiceQuiet = false;
            }
            step(i + 1);
        };
        step(0);
    }
    // waits between steps (several actions may be waiting at once)
    QtObject {
        id: later
        function start(ms: int, then: var): void {
            const t = Qt.createQmlObject("import QtQuick; Timer { }", root);
            t.interval = ms;
            t.triggered.connect(() => { t.destroy(); then(); });
            t.start();
        }
    }
    GlobalShortcut {
        appid: "bead"
        name: "overview"
        description: "Workspace overview"
        onPressed: root.overviewOpen = !root.overviewOpen
    }
    IpcHandler {
        target: "overview"
        function toggle(): void { root.byKey(); root.overviewOpen = !root.overviewOpen; }
        function open(): void { root.byKey(); root.overviewOpen = true; }
        function close(): void { root.byKey(); root.overviewOpen = false; }
        // left right up down enter esc 1-9 f x p, as if pressed in the overview
        function key(name: string): string { if (!root.overviewOpen) return "overview not open"; root.overviewKey(name); return "sent"; }
    }
    signal overviewKey(string name)

    // ── dashboard ──
    readonly property ShellScreen focused: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    property string pinnedOn: ""           // screen opened from IPC (stays until closed)
    property real rightTaken: 0            // a chip's own right-click just happened (the island menu stays shut)
    // the island's right-click menu
    function islandMenu(screen: string): var {
        return [
            { t: pinnedOn ? "Close the dashboard" : "Open the dashboard", g: "dashboard", act: () => { pinnedOn = pinnedOn ? "" : screen; } },
            { t: "Focus mode", g: Focus.mode?.icon ?? "self_improvement", sub: [
                ...Focus.modes.map(m => ({ t: m.name, g: m.icon, checked: Focus.active === m.id, act: () => Focus.toggle(m.id) })),
                { sep: true },
                { t: "Off", g: "block", enabled: !!Focus.active, act: () => Focus.off() },
                { t: "Edit modes…", g: "edit", act: () => SettingsApp.show("focus") }
            ] },
            { t: Notifs.dnd ? "Turn off Do Not Disturb" : "Do Not Disturb", g: Notifs.dnd ? "notifications_active" : "notifications_off", act: () => { Notifs.dnd = !Notifs.dnd; } },
            { sep: true },
            { t: "Customise the island…", g: "tune", act: () => SettingsApp.show("island") },
            { t: "Hide the island", g: "visibility_off", keys: "Super+I", act: () => { hidden = true; } }
        ];
    }
    property int tab: 0
    property int openCount: 0              // islands currently open
    IpcHandler {
        target: "dashboard"
        function toggle(): void { root.pinnedOn = root.pinnedOn ? "" : root.home.name; }
        function open(): void { root.pinnedOn = root.home.name; }
        function close(): void { root.pinnedOn = ""; }
        function tab(n: int): void { root.tab = Math.max(0, Math.min(9, n)); root.pinnedOn = root.home.name; }
        // a key, by name (Down, Return, Escape, 3, ]…), straight into the open
        // dashboard's key handler: no synthetic typing, so nothing can land in
        // another window. Does nothing unless the dashboard is open by key.
        function key(name: string): string { root.dashKey(name); return root.pinnedOn ? "sent" : "dashboard not open"; }
    }
    signal dashKey(string name)

    SystemClock { id: clock; precision: SystemClock.Seconds }

    property MprisPlayer picked: null
    // media keys (bead:mediaToggle/Next/Prev/Stop): the player the island shows
    GlobalShortcut { appid: "bead"; name: "mediaToggle"; description: "Play / pause"; onPressed: if (root.player?.canTogglePlaying) root.player.togglePlaying() }
    GlobalShortcut { appid: "bead"; name: "mediaNext"; description: "Next track"; onPressed: if (root.player?.canGoNext) root.player.next() }
    GlobalShortcut { appid: "bead"; name: "mediaPrev"; description: "Previous track"; onPressed: if (root.player?.canGoPrevious) root.player.previous() }
    GlobalShortcut { appid: "bead"; name: "mediaStop"; description: "Stop playback"; onPressed: if (root.player?.canControl) root.player.stop() }

    // demo mode: a made-up track (services/Demo.qml), not yours
    readonly property var player: Demo.on ? Demo.player : (picked && Mpris.players.values.includes(picked) ? picked : null)
        ?? Mpris.players.values.find(p => p.isPlaying) ?? Mpris.players.values[0] ?? null
    readonly property bool playing: player?.isPlaying ?? false
    // the cover's colour for the island's halo, or null (artglow.js)
    // (the quantizer reads only local files: a web cover is fetched once into
    // the runtime folder, named by its URL, and read from there)
    readonly property string artUrl: root.player?.trackArtUrl ?? ""
    property string artFile: ""
    property string artFetching: ""   // the file being fetched (set with the URL, not a binding: no stale names)
    onArtUrlChanged: {
        if (/^https?:\/\//.test(artUrl)) {
            artFile = "";
            artFetching = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/bead/art/" + Qt.md5(artUrl) + ".img";
            artFetch.exec(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && { [ -s \"$1\" ] || curl -sfL --max-time 5 --max-filesize 5000000 -o \"$1\" -- \"$2\"; }", "sh", artFetching, artUrl]);
        } else artFile = artUrl.startsWith("file://") ? artUrl : "";
    }
    Process {
        id: artFetch
        onExited: code => { if (code === 0) root.artFile = "file://" + root.artFetching; }
    }
    ColorQuantizer {
        id: artColours
        source: root.artFile
        depth: 2
        rescaleSize: 64
    }
    readonly property var artGlow: Glow.pick(artColours.colors.map(c => ({ r: c.r, g: c.g, b: c.b })))

    // the pill shows the track briefly when a song starts or changes (or while
    // hovered), then goes back to the time; a tiny equaliser stays while playing
    property bool peek: false
    function peekMedia(): void { if (playing && Look.v.islandMediaPeek) { peek = true; peekTimer.restart(); } }
    Timer { id: peekTimer; interval: Look.v.islandMediaPeekMs; onTriggered: root.peek = false }
    onPlayingChanged: playing ? peekMedia() : peek = false
    Connections {
        target: root.player
        function onTrackTitleChanged() { root.peekMedia(); }
    }

    Binding { target: SysStats; property: "active"; value: root.openCount > 0 }
    onOpenCountChanged: if (openCount > 0) Weather.refresh()
    Component.onCompleted: { Weather.refresh(); artUrlChanged(); }
    Timer { interval: 20 * 60 * 1000; repeat: true; running: true; onTriggered: Weather.refresh() }
    Timer { // MPRIS doesn't push positions
        interval: 1000
        repeat: true
        running: root.openCount > 0 && root.playing
        onTriggered: root.player?.positionChanged()
    }

    // ── activity (volume / mic / brightness) ──
    property string activity: ""       // "" | volume | mic | brightness | workspace
    property string activityOn: ""     // the screen it is about (brightness)
    // what (volume|mic|brightness|workspace|notif|timerdone|recstart),
    // the screen it is about (brightness), how long to show it (ms)
    function flash(what, screenName, ms) {
        if (openCount > 0 && what !== "workspace") return; // the dashboard shows it already
        // a game (or video) fullscreen: no workspace bar dropping over it
        if (what === "workspace" && (root.fullscreen || (Hyprland.focusedWorkspace?.hasFullscreen ?? false))) return;
        // Customise → Island: which of these show
        const level = ["volume", "mic", "brightness"].includes(what);
        if ((level && !Look.v.islandLevels) || (what === "workspace" && !Look.v.islandWorkspaces)) return;
        activityOn = screenName || focused.name;
        activity = what;
        activityTimer.interval = ms || (level ? Look.v.islandLevelMs : 1600);
        activityTimer.restart();
    }
    property var peekEntry: null
    // notifications arriving while one shows wait their turn (the newest 5),
    // each shown a little shorter while more are waiting
    property var peekQueue: []   // a plain array: list<var> elements are live references by position
    function peekAt(e: var): void {
        if (openCount > 0) { peekQueue = []; return; } // the dashboard lists them already
        peekEntry = e;
        flash("notif", "", peekQueue.length ? Math.min(2200, Look.v.islandNotifMs) : Look.v.islandNotifMs);
    }
    Connections {
        target: Notifs
        function onPosted(e: var) {
            if (root.activity === "timerdone" || root.activity === "call") return; // its own alarm is showing
            if (!Look.v.islandNotifs || !Notifs.showsOnIsland(e)) return;
            if (root.activity === "notif") root.peekQueue = [...root.peekQueue, e].slice(-5);
            else root.peekAt(e);
        }
    }
    property real doneTotal: 0

    // ── toasts: a short line with an icon (Caps Lock, config reload, `bead toast`) ──
    property string toastIcon: ""
    property string toastText: ""
    property string toastTone: "info"
    // opts: { tap: a function a click runs, colour: the icon's colour, now: don't wait }
    // One at a time: another waits its turn (toastq.js), an update of the same
    // thing (the same icon) or an urgent one takes its place at once
    property var toastNow: null
    property var toastQueue: []   // a plain array: list<var> elements are live references by position
    function toast(icon: string, text: string, tone: string, ms: int, opts: var): void {
        if (activity === "timerdone" || activity === "call") return; // its own alarm is showing
        const t = { icon: icon, text: text, tone: tone || "info", ms: ms || 1600, tap: opts?.tap ?? null, colour: opts?.colour ?? "", now: !!opts?.now };
        const showing = activity === "toast" ? toastNow : null;
        const r = ToastQ.push(toastQueue, showing, t);
        toastQueue = r.queue;
        if (r.show) showToast(r.show, showing !== null);
    }
    function showToast(t: var, swap: bool): void {
        toastNow = t;
        toastFull = false;
        toastTap = t.tap;
        toastColour = t.colour;
        toastIcon = t.icon;
        toastText = t.text;
        toastTone = t.tone;
        if (swap) toastSwapped();
        flash("toast", "", Math.round(ToastQ.duration(t, toastQueue.length) * Look.v.islandToastScale));
        toastTap = t.tap; // flash may have changed the activity, which clears it
    }
    signal toastSwapped()
    Connections {
        target: Activities
        function onFinished(it, ok, text) {
            const took = Activities.elapsed(it);
            // a finishing line of its own replaces "<label> done" (read together
            // they said "Downloading x done · 1s · Downloaded")
            if (ok) root.toast("check_circle", (text || it.label + " done") + " \u00b7 " + took, "action", 2600);
            else root.toast("error", it.label + " failed \u00b7 " + (text || took), "error", 3400);
        }
    }
    Connections { target: Demo; function onToastWanted(icon, text, tone) { root.toast(icon, text, tone, 3000); } }
    // an app stopped responding (services/Frozen.qml): tap to force quit it
    Connections {
        target: Frozen
        function onFrozen(a) { root.toast("hourglass_empty", a.name + " isn't responding \u00b7 tap to force quit", "warning", Frozen.promptMs, { tap: () => Frozen.forceQuit(), now: true }); }
        function onThawed() { if (root.activity === "toast" && root.toastText.includes("isn't responding")) root.activity = ""; }
    }
    // `demo pop KIND`: a pop-up as its trigger shows it, nothing changed
    property int demoPeek: -1
    Connections {
        target: Demo
        function onPopWanted(kind) {
            if (kind === "notif") {
                root.demoPeek = (root.demoPeek + 1) % 5;
                const n = Demo.worst ? DemoData.worstPopup(root.demoPeek, Date.now()) : DemoData.popup(root.demoPeek, Date.now());
                if (root.activity === "notif") root.peekQueue = [...root.peekQueue, n].slice(-5); // as Notifs.posted does
                else root.peekAt(n);
            } else if (kind === "timerdone") { root.doneTotal = 25 * 60; root.flash("timerdone", "", 5000); }
            else if (kind === "call") root.flash("call", "", 8000);
            else root.flash(kind, kind === "brightness" ? root.focused.name : "");
        }
    }
    // copied something with an obvious next step: offered, a tap does it
    Connections {
        target: ClipHints
        function onHint(kind, text) {
            const open = url => () => Quickshell.execDetached(["xdg-open", url]);
            const short = text.length > 28 ? text.slice(0, 26) + "\u2026" : text;
            switch (kind) {
            case "colour": {
                const other = ClipHints.otherColour(text);
                root.toast("circle", "Copied " + short + (other ? " \u00b7 tap for " + other : ""), "info", 3000,
                    { colour: Clipboard.colourOf(text), tap: other ? () => Quickshell.execDetached(["wl-copy", "--", other]) : null });
                return;
            }
            case "parcel":
                root.toast("local_shipping", "Tracking number \u00b7 tap to track it", "action", 3500, { tap: open("https://parcelsapp.com/en/tracking/" + encodeURIComponent(text.replace(/\s+/g, ""))) });
                return;
            case "address":
                root.toast("map", short + " \u00b7 tap for the map", "action", 3500,
                    { tap: open("https://www.openstreetmap.org/search?query=" + encodeURIComponent(text.replace(/\s+/g, " "))) });
                return;
            case "link":
                root.toast("link", "Link copied \u00b7 tap to open", "info", 2800, { tap: open(/^www\./i.test(text) ? "https://" + text : text) });
                return;
            }
        }
    }
    // focus modes: say so when one comes on or goes off
    Connections {
        target: Focus
        function onSwitched(from: string, to: string) {
            if (!root.ready) return;
            const m = Focus.modes.find(x => x.id === to), was = Focus.modes.find(x => x.id === from);
            if (m) root.toast(m.icon, m.name + " mode" + (Focus.reason === "schedule" ? " (scheduled)" : Focus.reason === "app" ? " (app opened)" : "") + " · " + Focus.summary(m), "action", 3200);
            else if (was) root.toast(was.icon, was.name + " mode off · back as it was", "info", 2200);
        }
    }
    // Settings → Customise → Try it: the real thing, with the settings as they are
    Connections {
        target: Look
        function onTryIt(what: string) {
            if (what === "volume") root.flash("volume", "");
            else if (what === "toast") root.toast("palette", "A toast, as your settings show it", "action", 1800);
            else if (what === "notif") { if (Look.v.islandNotifs) root.peekAt(Look.sample(0)); else root.toast("notifications_off", "Notifications don't peek on the island", "info", 1800); }
            else if (what === "dashboard") root.pinnedOn = root.pinnedOn ? "" : root.home.name;
            else if (what === "media") root.mediaPinned = !root.mediaPinned;
            else if (what === "rest") { root.pinnedOn = ""; root.mediaPinned = false; root.activity = ""; }
        }
    }
    Connections {
        target: GameMode
        function onStarted(game: string) { root.toast("sports_esports", "Game mode \u00b7 " + (Apps.entryFor(game)?.name || game), "action", 1800); }
        function onEnded() { root.toast("sports_esports", "Game mode off", "info", 1600); }
    }
    Connections {
        target: CapsLock
        function onToggled(on: bool) {
            root.toast("keyboard_capslock", on ? "Caps Lock on" : "Caps Lock off", on ? "action" : "loading", 1300);
        }
    }
    // a toast you can tap (the DND digest opens the history)
    property var toastTap: null
    // a toast cut short: a click shows all of it, on a few lines, for a while
    property bool toastFull: false

    // ── a new size, just applied (Settings → Appearance → Size): keep it? Ten
    // seconds on the island, then back to the size before, so one that turns
    // out unusable undoes itself (config/sizecheck.js) ──
    property int sizeLeft: 0
    readonly property bool sizePending: SizeCheck.pending(Settings.scale, Settings.scaleWas)
    onSizePendingChanged: if (sizePending && !sizeAsk.running) { sizeLeft = 11; sizeAsk.interval = 1800; sizeAsk.start(); }
    function sizeKeep(): void {
        sizeAsk.stop();
        Settings.scaleWas = 0;
        root.toast("check", "Keeping " + SizeCheck.percent(Settings.scale), "action", 1800);
    }
    Timer {
        id: sizeAsk
        repeat: true
        onTriggered: {
            interval = 1000;
            if (!root.sizePending) return stop();
            const n = SizeCheck.next(root.sizeLeft);
            root.sizeLeft = n.left;
            if (n.revert) {
                stop();
                const was = Settings.scaleWas;
                Settings.scaleWas = 0;
                Settings.scale = was;
                root.toast("undo", "Back to " + SizeCheck.percent(was), "info", 1600);
                Quickshell.execDetached(["setsid", "-f", "sh", "-c", 'sleep 0.8; exec "$1" restart', "sh", Paths.cmd("bead")]);
                return;
            }
            // each second again: it stays up, and stays tappable, whatever else toasts
            root.toast("aspect_ratio", SizeCheck.prompt(Settings.scale, n.left), "action", 1300, { tap: () => root.sizeKeep(), now: true });
        }
    }
    property string toastColour: "" // the icon in this colour (a copied colour)
    Connections {
        target: Notifs
        function onMissed(list) {
            // "12 while you were away · Discord 5, Firefox 2"
            const by = {};
            for (const e of list) { const a = e.appName || "Other"; by[a] = (by[a] ?? 0) + 1; }
            const top = Object.keys(by).sort((a, b) => by[b] - by[a]).slice(0, 2).map(a => a + " " + by[a]).join(", ");
            root.toast("notifications", list.length + " while you were away \u00b7 " + top, "action", 6000, { tap: () => { Notifs.panelOpen = true; } });
        }
    }
    Connections {
        target: Osd // batteries, Bluetooth, Do Not Disturb, keyboard layout
        function onToast(icon: string, text: string, tone: string, ms: int) { root.toast(icon, text, tone, ms); }
    }
    Connections {
        target: Discord
        function onJoined(name: string) { root.toast("headset_mic", "Joined " + name, "action", 1800); }
        function onLeft() { root.toast("call_end", "Left the call", "loading", 1500); }
        // a call ringing: tap the toast to answer (the bar's Discord panel has Answer too)
        // a call ringing: the island pops out with the caller (Answer / Decline)
        function onRinging(call: var) { root.flash("call", "", 45000); }
        function onRingChanged() { if (!Discord.ring && !Calls.ringing && root.activity === "call") root.activity = ""; }
        function onMuteToggled(mute: bool) { root.toast(mute ? "mic_off" : "mic", mute ? "Discord muted" : "Discord unmuted", mute ? "error" : "action", 1300); }
    }
    // a phone call over Bluetooth, like Discord's: ringing (or calling out) pops
    // the call card (it fills itself in); picked up, a toast and the live chip;
    // over, a toast with how long it was
    Connections {
        target: Calls
        function onRang(call: var) { root.flash("call", "", 45000); }
        function onDialing(call: var) { root.flash("call", "", 60000); }
        function onConnected(call: var) {
            if (root.activity === "call" && !Discord.ring) root.activity = "";
            root.toast("call", "On a call with " + Calls.who(call), "success", 1800);
        }
        function onEnded(call: var, lasted: string) {
            if (root.activity === "call" && !Discord.ring) root.activity = "";
            root.toast("call_end", lasted ? "Call ended · " + lasted : (call.state === "incoming" || call.state === "waiting") ? "Missed call · " + Calls.who(call) : "Call ended", "loading", 2200);
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") configErrors.running = true;
        }
    }
    Process {
        id: configErrors
        command: ["hyprctl", "configerrors"]
        stdout: StdioCollector {
            onStreamFinished: {
                const errs = text.split("\n").map(l => l.trim()).filter(l => l);
                if (errs.length)
                    root.toast("error", errs.length === 1 ? "Config error: " + errs[0].slice(0, 60) : errs.length + " config errors", "error", 4000);
                else
                    root.toast("check_circle", "Config reloaded", "success", 1800);
            }
        }
    }
    Connections {
        target: Countdown
        function onFinished(t: real) { root.doneTotal = t; root.flash("timerdone", "", 5000); }
    }
    Connections {
        target: Recorder
        function onRecordingChanged() { if (Recorder.recording && root.ready) root.flash("recstart", "", 2200); }
    }
    Timer {
        id: activityTimer
        interval: 1600
        onTriggered: {
            if (root.activity === "toast" && root.toastQueue.length) { // the next waiting toast
                const n = ToastQ.next(root.toastQueue);
                root.toastQueue = n.queue;
                root.showToast(n.show, true);
                return;
            }
            if (root.peekQueue.length) { // the next waiting notification
                const next = root.peekQueue[0];
                root.peekQueue = root.peekQueue.slice(1);
                root.peekAt(next);
                return;
            }
            root.activity = "";
        }
    }

    property bool ready: false // ignore what PipeWire reports at startup
    Timer { interval: 1500; running: true; onTriggered: root.ready = true }
    Connections {
        target: Audio
        function onVolumeChanged() { if (root.ready) root.flash("volume", ""); }
        function onMutedChanged() { if (root.ready) root.flash("volume", ""); }
        function onMicMutedChanged() { if (root.ready) root.flash("mic", ""); }
    }
    Connections {
        target: Brightness
        function onChanged(screenName: string, value: real) {
            if (root.ready) root.flash("brightness", screenName);
        }
    }
    IpcHandler {
        target: "osd"
        function brightnessUp(): void { Brightness.change(root.focused, 5); }
        function brightnessDown(): void { Brightness.change(root.focused, -5); }
        // a one-line toast in the island: `bead toast TEXT [ICON] [TONE]`
        function toast(text: string, icon: string, tone: string): void { root.toast(icon || "info", text, tone || "info", 2200); }
    }

    // which level the pill shows, kept while it fades out (activity is "" by then)
    property string levelKind: "volume"
    onActivityChanged: {
        if (["volume", "mic", "brightness"].includes(activity)) levelKind = activity;
        if (activity !== "toast") toastTap = null; // a tappable toast ends with its toast
        if (activity === "" && toastQueue.length) Qt.callLater(() => {
            if (root.activity !== "" || !root.toastQueue.length) return;
            const n = ToastQ.next(root.toastQueue);
            root.toastQueue = n.queue;
            root.showToast(n.show, false);
        });
    }
    readonly property real activityLevel: levelKind === "brightness" ? (Brightness.values[activityOn] ?? 0.5)
        : levelKind === "mic" ? (Audio.micMuted ? 0 : 1)
        : (Audio.muted ? 0 : Audio.volume)
    readonly property bool activityDim: levelKind === "mic" ? Audio.micMuted : levelKind === "volume" && Audio.muted
    readonly property string activityIcon: levelKind === "brightness" ? "light_mode"
        : levelKind === "mic" ? (Audio.micMuted ? "mic_off" : "mic")
        : Audio.muted || Audio.volume <= 0 ? "volume_off" : Audio.volume < 0.5 ? "volume_down" : "volume_up"

    readonly property ShellScreen activityScreen: Quickshell.screens.find(s => s.name === activityOn) ?? home
    function nudge(dir: int): void {
        if (activity === "brightness") Brightness.change(activityScreen, dir * 5);
        else Audio.setVolume(Audio.volume + dir * 0.05);
    }

    Variants {
        model: root.home ? [root.home] : []

        PanelWindow {
            id: win
            required property ShellScreen modelData
            screen: modelData

            property bool hovered: false
            property bool expanded: false       // hovered long enough
            readonly property bool open: expanded || root.pinnedOn === modelData.name
            readonly property bool showsActivity: root.activity !== ""
            readonly property bool tucked: root.hidden || root.fullscreen || (root.covered && !IslandShape.previewing) || !root.settled
                || !Boot.ready                // still loading: it comes out with the frame
                || (Lock.cold && Lock.locked) // started locked: it comes out as the lock clears
            readonly property string state: Passkey.active || Polkit.active ? "passkey" : Updates.shown && Updates.phase !== "" && root.pinnedOn === "" ? "update" : Voice.active ? "voice" : root.overviewOpen ? "overview" : root.launcherOpen ? "launcher" : open ? "open" : shelfShown ? "shelf" : mediaCard || (root.mediaPinned && !!root.player) ? "media" : showsActivity ? "activity" : tucked && !Dictation.active && !Voice.active && !(Activities.items.length > 0 && !root.fullscreen) ? "tucked" : "rest"
            onStateChanged: {
                // see tuckW: keep a small state's width; a big one (dashboard,
                // launcher…) tucks at the resting width, not as a wide strip
                if (state === "tucked") tuckW = prevState === "activity" || prevState === "rest" ? sw.value : restW;
                prevState = state;
                if (state === "launcher") { launcherView.reset(root.launcherSeed); root.launcherSeed = ""; grabTimer.restart(); }
                else if (state === "overview") { overviewView.reset(); grabTimer.restart(); }
                else { grabTimer.stop(); grabbing = false; }
                if (state === "passkey" || state === "launcher" || state === "overview") focusTimer.restart();
            }
            // the layer gets keyboard focus a moment after it asks for it
            Timer {
                id: focusTimer
                interval: 120
                onTriggered: win.state === "passkey" ? passkeyView.focusField() : win.state === "overview" ? overviewView.focusField() : launcherView.focusField()
            }
            Connections {
                target: root
                function onLauncherSeedChanged() {
                    if (win.state === "launcher" && root.launcherSeed) { launcherView.reset(root.launcherSeed); root.launcherSeed = ""; }
                }
            }
            // a click anywhere else closes the launcher. The grab starts once the
            // launcher has grown: started while the island is tucked (no input
            // region yet) Hyprland clears it at once
            property bool grabbing: false
            Timer { id: grabTimer; interval: 250; onTriggered: win.grabbing = win.state === "launcher" || win.state === "overview" }
            HyprlandFocusGrab {
                windows: [win]
                active: win.grabbing
                onCleared: if (win.grabbing) { win.grabbing = false; root.launcherOpen = false; root.overviewOpen = false; }
            }
            // the shelf's moment, while you're on it: Esc or a click anywhere else
            // puts it away (the file stays where it is). Only while hovered, so a
            // moment that just appeared never takes the keyboard from your app
            // (Ctrl+V right after copying an image). The keyboard first, then the
            // grab once the layer has it (as the launcher does): asked for together,
            // Hyprland cleared the grab at once, which hid the moment on hover.
            property bool momentKeys: false
            property bool momentGrabbing: false
            readonly property bool momentGrab: shelfView.momentGrab
            onMomentGrabChanged: {
                if (momentGrab) momentKeysTimer.restart();
                else { momentKeysTimer.stop(); momentGrabTimer.stop(); momentGrabbing = false; momentKeys = false; }
            }
            Timer {
                id: momentKeysTimer
                interval: 150
                onTriggered: { win.momentKeys = win.momentGrab; if (win.momentKeys) { momentFocus.restart(); momentGrabTimer.restart(); } }
            }
            Timer { id: momentFocus; interval: 120; onTriggered: if (win.momentKeys) shelfView.focusMoment() }
            Timer { id: momentGrabTimer; interval: 250; onTriggered: { win.momentGrabbing = win.momentKeys && win.momentGrab; win.momentGrabAt = Date.now(); } }
            property real momentGrabAt: 0
            HyprlandFocusGrab {
                windows: [win]
                active: win.momentGrabbing
                // cleared straight away isn't you clicking elsewhere: keep the moment
                onCleared: {
                    if (!win.momentGrabbing) return;
                    win.momentGrabbing = false;
                    if (Date.now() - win.momentGrabAt > 300) Shelf.dropMoment();
                }
            }
            readonly property bool showMedia: Look.v.islandMedia && root.playing && (root.peek || hovered)
            // clock ↔ track: fade the old one out, swap at the low point, let the
            // pill reshape, then fade the new one in (a cut used to jump, and the
            // wider row spilled past the pill while it caught up)
            property bool mediaShown: showMedia
            property real mediaSwapOp: 1
            onShowMediaChanged: { mediaSwap.stop(); mediaSwap.start(); }
            SequentialAnimation {
                id: mediaSwap
                NumberAnimation { target: win; property: "mediaSwapOp"; to: 0; duration: Motion.ms(110); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
                ScriptAction { script: win.mediaShown = win.showMedia }
                PauseAnimation { duration: Motion.ms(140) }
                NumberAnimation { target: win; property: "mediaSwapOp"; to: 1; duration: Motion.ms(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
            }
            onOpenChanged: root.openCount += open ? 1 : -1

            // hover a moment before it grows (passing by doesn't open it)
            // while something plays, hover first grows the media card; staying on
            // (or clicking it) goes on to the dashboard
            property bool mediaCard: false
            // the shelf (services/Shelf.qml): hover shows it instead of the media card
            // while it holds anything; a drag over the island grows into its drop
            // target; and the moment after a screenshot or download shows here
            // (below)
            property bool shelfCard: false
            property bool dropping: false
            // one island (on the home screen): the moment shows on it whichever
            // monitor has focus (only showing with the home screen focused, a
            // download's moment went unseen while you worked on the other one)
            readonly property bool momentHere: !!Shelf.moment
            readonly property bool shelfShown: ((shelfCard || Shelf.showing) && Shelf.count > 0) || dropping || momentHere
            Timer { id: dropLeave; interval: 220; onTriggered: win.dropping = false }
            Timer {
                id: openTimer
                interval: Look.v.islandHoverDelay
                onTriggered: {
                    if (win.dropping) return; // something carried over the island isn't a hover
                    if (Shelf.count > 0) win.shelfCard = true;
                    else if (root.playing && Look.v.islandHoverMedia) win.mediaCard = true; // the card opens the dashboard itself
                    else win.expanded = true;
                }
            }
            Timer {
                id: leaveTimer
                interval: Look.v.islandLeaveDelay
                onTriggered: {
                    win.hovered = false;
                    if (win.expanded || win.mediaCard || win.shelfCard) win.closedAt = Date.now();
                    win.expanded = false;
                    win.mediaCard = false;
                    win.shelfCard = false;
                    if (!activityTimer.running && win.showsActivity) root.activity = "";
                }
            }
            // one state for the edge strip and the island together: moving from
            // one to the other must not count as leaving
            readonly property bool pointerIn: edgeHover.hovered || boxHover.hovered
            onPointerInChanged: pointerIn ? enterHover() : leaveHover()
            // just after it closes, crossing the top strip on the way out (or the
            // pill as it shrinks) isn't a request to open it again: that made it
            // spring back to full size before closing for real
            property real closedAt: 0
            function enterHover(): void {
                if (root.fullscreen && !open) return;
                leaveTimer.stop();
                hovered = true;
                if (Look.v.islandHover && Hover.opens({ expanded: expanded, popup: showsActivity, live: win.overLive, fullscreen: false, sinceClosed: Date.now() - closedAt })) openTimer.restart();
            }
            // the pointer on a call's chip (its hang-up, deafen, faces) came to press
            // something there: the dashboard waits until it moves off the chip
            readonly property bool overLive: phoneChipHover.hovered || discordLiveHover.hovered
            onOverLiveChanged: { if (overLive) openTimer.stop(); else if (pointerIn) enterHover(); }
            // a popup arriving under the pointer: it isn't swapped for the media card
            onShowsActivityChanged: if (showsActivity) openTimer.stop()
            function leaveHover(): void {
                openTimer.stop();
                leaveTimer.restart();
            }

            readonly property real wallW: Theme.frameThickness / devicePixelRatio
            readonly property real openW: Look.v.islandOpenW
            readonly property real openH: Look.v.islandOpenH
            anchors.top: true
            implicitWidth: openW + 80
            implicitHeight: openH + wallW + 60
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "bead-island"
            // the dashboard too, but only when a key opened it: hovering it open must not take your typing
            readonly property bool dashKeys: root.pinnedOn === modelData.name && state === "open"
            onDashKeysChanged: if (dashKeys) dashFocus.restart()
            Timer { id: dashFocus; interval: 140; onTriggered: if (win.dashKeys) dash.takeKeys() }
            WlrLayershell.keyboardFocus: Passkey.asking || Polkit.asking || root.launcherOpen || root.overviewOpen || dashKeys || momentKeys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            // input: the island itself, plus the top frame strip (hover opens it)
            mask: Region {
                item: win.state === "tucked" ? null : hit
                Region { item: root.fullscreen ? null : edge }
            }

            // ── size, springing between the states ──
            // a file, folder or text dragged over the island: it grows into the
            // shelf's drop target; let go and it's on the shelf. A shelf item let go
            // over the island is just put back (see Shelf.droppedBack)
            function dragIn(d: var): void {
                dropLeave.stop();
                if (d.source) return; // one of the shelf's own
                console.log("shelf: drag over the island", JSON.stringify(d.formats));
                if (!d.hasUrls && !d.hasText) return;
                d.accept(Qt.CopyAction);
                dropping = true;
                openTimer.stop();
                expanded = false;
                mediaCard = false;
            }
            function dropIn(d: var): void {
                dropLeave.stop();
                dropping = false;
                if (d.source) { Shelf.droppedBack = true; return; }
                const own = Shelf.carriedOf(d.formats);
                if (own) { Shelf.dropBytes(own.name, d.getDataAsArrayBuffer(own.format)); d.accept(Qt.CopyAction); return; }
                Shelf.drop(d.hasUrls ? d.urls.map(u => u.toString()) : [], d.hasUrls ? "" : d.text);
                d.accept(Qt.CopyAction);
            }
            readonly property real restW: Math.max(Look.v.islandRestMinW, restRow.implicitWidth + 36)
            Binding { target: IslandShape; property: "restW"; value: win.restW }   // for the welcome intro
            Binding { target: IslandShape; property: "tucked"; value: win.state === "tucked" }
            Binding { target: IslandShape; property: "state"; value: win.state }
            Binding { target: IslandShape; property: "w"; value: sw.to }
            Binding { target: IslandShape; property: "h"; value: sh.to }
            readonly property real activityW: root.activity === "workspace" ? Math.max(120, wsRow.implicitWidth + 44)
                : root.activity === "notif" ? Look.v.islandNotifW
                : root.activity === "call" ? 380
                : root.activity === "timerdone" || root.activity === "recstart" || root.activity === "toast" ? eventRow.implicitWidth + 48
                : Look.v.islandLevelW
            // tucking keeps the width it had, so it only retracts upwards (it used to
            // take the resting width and spread out on its way up)
            property real tuckW: restW
            property string prevState: "rest"
            Spring {
                id: sw
                to: win.state === "passkey" ? passkeyView.wantW : win.state === "update" ? updateView.wantW : win.state === "voice" ? voiceView.wantW : win.state === "overview" ? overviewView.wantW : win.state === "launcher" ? launcherView.wantW : win.state === "open" ? win.openW : win.state === "shelf" ? shelfView.wantW : win.state === "media" ? mediaView.wantW : win.state === "activity" ? win.activityW : win.state === "tucked" ? win.tuckW : win.restW
                settleWhenShrinking: true
                bounce: !root.keyed
                duration: Motion.dur * (root.keyed ? 0.45 : 0.9)
            }
            Spring {
                id: sh
                to: win.state === "passkey" ? passkeyView.wantH : win.state === "update" ? updateView.wantH : win.state === "voice" ? voiceView.wantH : win.state === "overview" ? overviewView.wantH : win.state === "launcher" ? launcherView.wantH : win.state === "open" ? win.openH : win.state === "shelf" ? shelfView.wantH : win.state === "media" ? mediaView.wantH
                    : win.state === "activity" ? (root.activity === "notif" ? 58 : root.activity === "call" ? 104 : root.activity === "toast" && root.toastFull ? Math.max(46, eventRow.implicitHeight + 26) : 46) : win.state === "tucked" ? 0 : Look.v.islandRestH
                settleWhenShrinking: true
                bounce: !root.keyed
                duration: Motion.dur * (root.keyed ? 0.45 : 0.9)
            }
            readonly property real radius: Math.min(Look.v.islandRadius, sh.value / 2)

            // the shape: island + the frame's top edge, joined by rounded fillets
            ShaderEffect {
                anchors.fill: parent
                visible: sh.value > 0.5
                fragmentShader: Qt.resolvedUrl("../../shaders/goo.frag.qsb")
                property size size: Qt.size(width, height)
                // the top runs up into the frame (hidden there), so only the
                // bottom corners are rounded
                property vector4d pill: Qt.vector4d((width - sw.value) / 2, win.wallW - win.radius, sw.value, sh.value + win.radius)
                property vector4d body: Qt.vector4d(0, 0, 0, 0)
                property vector4d wall: Qt.vector4d(0, 0, width, win.wallW)
                property real radius: win.radius
                property real goo: Look.v.islandGoo
                property color fill: Theme.frameFill
                property color shadow: "transparent"
                // while music plays, a soft halo in the cover's colour (artglow.js)
                property color glow: Look.v.islandGlow && root.artGlow && root.playing && win.state !== "open" && win.state !== "launcher" && win.state !== "overview"
                    ? Qt.rgba(root.artGlow.r, root.artGlow.g, root.artGlow.b, Look.v.islandGlowStrength) : Qt.rgba(root.artGlow?.r ?? 0, root.artGlow?.g ?? 0, root.artGlow?.b ?? 0, 0)
                Behavior on glow { ColorAnimation { duration: Motion.fade(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
            }

            // a moment on the shelf: its seconds left run round the island's edge,
            // from both top corners down to the middle of the bottom (held while
            // you're on it). Each half is a dash as long as the time left
            Shape {
                id: momentEdge
                x: (win.width - sw.value) / 2
                y: win.wallW
                width: sw.value
                height: Math.max(0, sh.value)
                preferredRendererType: Shape.CurveRenderer
                opacity: win.state === "shelf" && shelfView.showMoment && !!Shelf.moment ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Motion.fade(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                readonly property real i: 1.25                           // half the stroke: it sits inside the edge
                readonly property real r: Math.max(0, win.radius - i)
                readonly property real half: (height - win.radius) + Math.PI * r / 2 + Math.max(0, width / 2 - win.radius)
                readonly property real remain: Shelf.momentLeft
                readonly property var dash: [Math.max(0.001, half * remain / (2 * i)), half / (2 * i) + 4]
                component EdgeHalf: ShapePath {
                    strokeColor: Qt.alpha(Theme.tone("action"), 0.85)
                    strokeWidth: momentEdge.i * 2
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    strokeStyle: ShapePath.DashLine
                    dashPattern: momentEdge.dash
                }
                EdgeHalf {
                    startX: momentEdge.width / 2; startY: momentEdge.height - momentEdge.i
                    PathLine { x: win.radius; y: momentEdge.height - momentEdge.i }
                    PathArc { x: momentEdge.i; y: momentEdge.height - win.radius; radiusX: momentEdge.r; radiusY: momentEdge.r; direction: PathArc.Clockwise }
                    PathLine { x: momentEdge.i; y: 0 }
                }
                EdgeHalf {
                    startX: momentEdge.width / 2; startY: momentEdge.height - momentEdge.i
                    PathLine { x: momentEdge.width - win.radius; y: momentEdge.height - momentEdge.i }
                    PathArc { x: momentEdge.width - momentEdge.i; y: momentEdge.height - win.radius; radiusX: momentEdge.r; radiusY: momentEdge.r; direction: PathArc.Counterclockwise }
                    PathLine { x: momentEdge.width - momentEdge.i; y: 0 }
                }
            }

            Item {
                id: edge
                x: (win.width - win.openW) / 2
                width: win.openW
                height: win.wallW
                HoverHandler { id: edgeHover }
                DropArea { anchors.fill: parent; onEntered: d => win.dragIn(d); onExited: dropLeave.restart(); onDropped: d => win.dropIn(d) }
            }

            // the island's box: content is clipped to it, so it is revealed as it grows
            Item {
                id: box
                x: (win.width - sw.value) / 2
                y: win.wallW
                width: sw.value
                height: Math.max(0, sh.value)
                clip: true
                // on the box, not a child: hover-enabled controls inside (sliders,
                // buttons) would otherwise steal it and the island would close
                HoverHandler { id: boxHover }
                DropArea { anchors.fill: parent; onEntered: d => win.dragIn(d); onExited: dropLeave.restart(); onDropped: d => win.dropIn(d) }
                // hover doesn't open it (Customise → Island): a click on the resting island does
                TapHandler { enabled: !Look.v.islandHover && (win.state === "rest" || win.state === "media"); onTapped: root.pinnedOn = win.modelData.name }
                Connections {
                    target: Menus
                    function onDemo(what: string) { if (what === "island" && win.modelData.name === root.home.name) Menus.open(box, box.width / 2, box.height / 2, root.islandMenu(win.modelData.name)); }
                }
                // right-click the island: its menu (unless a chip took the click: see rightTaken)
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: ep => {
                        const at = ep.position;
                        Qt.callLater(() => {
                            if (Date.now() - root.rightTaken < 300) return;
                            Menus.open(box, at.x, at.y, root.islandMenu(win.modelData.name));
                        });
                    }
                }

                Item {
                    id: hit
                    anchors.fill: parent
                    WheelHandler {
                        enabled: !win.open && win.state !== "media" // the media card scrolls the player's volume
                        onWheel: e => {
                            if (!win.showsActivity || root.activity === "workspace") root.flash("volume", "");
                            root.nudge(e.angleDelta.y > 0 ? 1 : -1);
                        }
                    }
                }

                // ── rest ──
                Row {
                    id: restRow
                    anchors.centerIn: parent
                    spacing: 10
                    // something joining (a timer, the weather, a call) pops in, and the
                    // rest slide aside for it rather than jumping (scale only: their
                    // opacity is bound to the media swap)
                    add: Transition { NumberAnimation { property: "scale"; from: 0.7; to: 1; duration: Motion.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                    move: Transition { NumberAnimation { property: "x"; duration: Motion.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
                    // waits for the dashboard to be gone, so the two never overlap
                    opacity: win.state === "rest" && dash.opacity < 0.05 ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}

                    // live: dictation. The mic and your level while you hold the key,
                    // then pulsing dots while whisper works (click: stop / cancel)
                    Row {
                        id: voiceChip
                        visible: Dictation.active || Voice.active
                        // the command one shows a different glyph and "thinks" after transcribing
                        readonly property bool cmd: Voice.active
                        readonly property string phase: cmd ? Voice.state : Dictation.state
                        readonly property real level: cmd ? Voice.level : Dictation.level
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        // hands-free dictation: a recording dot, then the words as they go in
                        readonly property bool free: !cmd && Dictation.handsFree
                        Icon {
                            visible: !voiceChip.free
                            anchors.verticalCenter: parent.verticalCenter
                            name: voiceChip.cmd ? "graphic_eq" : "mic"
                            size: 17
                            fill: 1
                            color: Theme.tone("action")
                        }
                        Rectangle {
                            visible: voiceChip.free
                            anchors.verticalCenter: parent.verticalCenter
                            width: 9; height: 9; radius: 4.5
                            color: Theme.tone("error")
                            scale: 0.85 + 0.5 * Math.min(1, voiceChip.level * 1.4)
                            Behavior on scale { NumberAnimation { duration: Motion.ms(90); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                            SequentialAnimation on opacity {
                                running: (voiceChip.free && voiceChip.visible) && Motion.moves
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.45; duration: 700; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                            }
                        }
                        Row {
                            visible: voiceChip.phase === "listening" && !voiceChip.free
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: 5
                                Rectangle {
                                    required property int index
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    radius: 1.5
                                    color: Theme.text
                                    // the middle bars reach highest
                                    readonly property real shape: [0.55, 0.8, 1, 0.8, 0.55][index]
                                    height: 4 + 12 * Math.min(1, voiceChip.level * shape * 1.3)
                                    Behavior on height { NumberAnimation { duration: Motion.ms(70); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                                }
                            }
                        }
                        Row {
                            visible: voiceChip.phase === "transcribing" || voiceChip.phase === "thinking"
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Repeater {
                                model: 3
                                Rectangle {
                                    id: dot
                                    required property int index
                                    width: 5; height: 5; radius: 2.5
                                    color: Theme.text
                                    opacity: 0.3
                                    SequentialAnimation on opacity {
                                        running: (voiceChip.visible && voiceChip.phase !== "listening") && Motion.moves
                                        loops: Animation.Infinite
                                        PauseAnimation { duration: dot.index * 140 }
                                        NumberAnimation { to: 1; duration: 260 }
                                        NumberAnimation { to: 0.3; duration: 260 }
                                        PauseAnimation { duration: (2 - dot.index) * 140 }
                                    }
                                }
                            }
                        }
                        // dictation: the last few words, newest at the right
                        Text {
                            visible: !voiceChip.cmd && text !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 210)
                            elide: Text.ElideLeft
                            font.family: Theme.font
                            font.pixelSize: Theme.body
                            color: voiceChip.free ? Theme.text : Theme.subtext
                            text: Dictation.partial.split(" ").slice(-7).join(" ")
                        }
                        TapHandler { onTapped: voiceChip.cmd ? (Voice.state === "listening" ? Voice.stop() : Voice.cancel()) : Dictation.state === "listening" ? Dictation.stop() : Dictation.cancel() }
                    }
                    // live: a phone call over Bluetooth: the time on it (or "Calling…"),
                    // and a red button to hang up
                    Row {
                        id: phoneChip
                        visible: Look.v.islandLive && !!Calls.current
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        HoverHandler { id: phoneChipHover }
                        // who: their initials in a green ring (a pause glyph while held), like a Discord face
                        Rectangle {
                            readonly property string letters: MJ.initials(Calls.who(Calls.current))
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 22; radius: 11
                            color: Qt.alpha(Theme.tone("success"), 0.2)
                            border.width: 1.5
                            border.color: Calls.current?.state === "active" ? Theme.tone("success") : Qt.alpha(Theme.tone("success"), 0.4)
                            Icon { visible: parent.letters === "" || Calls.current?.state === "held"; anchors.centerIn: parent; name: Calls.current?.state === "held" ? "phone_paused" : "call"; size: 13; fill: 1; color: Theme.tone("success") }
                            Text {
                                visible: parent.letters !== "" && Calls.current?.state !== "held"
                                anchors.centerIn: parent
                                text: parent.letters
                                font.family: Theme.font; font.pixelSize: 9; font.weight: Font.DemiBold
                                color: Theme.tone("success")
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 160)
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: Theme.small; font.letterSpacing: Theme.track(Theme.small); font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                            color: Theme.text
                            text: Calls.who(Calls.current) + "  " + Calls.elapsed
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24; height: 24; radius: 12
                            color: hangHover.hovered ? Theme.tone("error") : Qt.alpha(Theme.tone("error"), 0.22)
                            Behavior on color { ColorAnimation { duration: Motion.fade(150); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            scale: hangTap.pressed ? 0.92 : 1
                            Behavior on scale { PressAnimation {} }
                            Icon { anchors.centerIn: parent; name: "call_end"; size: 15; fill: 1; color: hangHover.hovered ? Theme.frame : Theme.tone("error") }
                            HoverHandler { id: hangHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: hangTap; onTapped: Calls.hangup() }
                        }
                    }
                    // live: Discord. In a call: a deafen button, then who's
                    // there (talking lights them up). Unread DMs (never servers): the
                    // latest sender and a count; tap to go read them
                    Row {
                        visible: Look.v.islandLive && (Discord.inCall || Discord.dmCount > 0)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        HoverHandler { id: discordLiveHover; enabled: Discord.inCall }
                        Repeater { // deafen
                            model: Discord.inCall ? [
                                { on: Discord.deaf, g: Discord.deaf ? "headset_off" : "headphones", act: () => Discord.toggleDeaf() }
                            ] : []
                            Rectangle {
                                id: dBtn
                                required property var modelData
                                anchors.verticalCenter: parent?.verticalCenter
                                width: 24; height: 24; radius: 12
                                color: dBtn.modelData.on ? Qt.alpha(Theme.tone("error"), 0.22) : dHover.hovered ? Qt.alpha(Theme.text, 0.12) : "transparent"
                                Behavior on color { ColorAnimation { duration: Motion.fade(150); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                                scale: dTap.pressed ? 0.92 : 1
                                Behavior on scale { PressAnimation {} }
                                Icon {
                                    anchors.centerIn: parent
                                    name: dBtn.modelData.g
                                    size: 16
                                    fill: 1
                                    color: dBtn.modelData.on ? Theme.tone("error") : Theme.tone("action")
                                    Behavior on color { ColorAnimation { duration: Motion.fade(150); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                                }
                                HoverHandler { id: dHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: dTap; onTapped: dBtn.modelData.act() }
                            }
                        }
                        // who's in the call: the first three as a small overlapping stack,
                        // "+N" for the rest. Talking lights a face's ring and pulses it in
                        // place: the width only changes when someone joins or leaves, so
                        // the island doesn't spring about while people talk
                        Item {
                            id: faces
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property int shown: Math.min(3, Discord.members.length)
                            readonly property real step: 13
                            // no width animation: the island springs to fit, and a width that
                            // moves every frame keeps restarting its spring (it lags and clips)
                            width: shown > 0 ? 22 + (shown - 1) * step : 0
                            height: 22
                            Repeater {
                                model: faces.shown
                                Item {
                                    id: face
                                    required property int index
                                    readonly property var m: Discord.members[index] ?? null
                                    readonly property bool talking: !!m?.speaking
                                    x: index * faces.step
                                    z: faces.shown - index
                                    width: 22; height: 22
                                    scale: talking ? 1.12 : 1
                                    Behavior on scale { NumberAnimation { duration: talking ? 260 : 220; easing.type: talking ? Easing.OutBack : Easing.OutCubic; easing.overshoot: 2 } }
                                    // the ring: the island's colour (separates the stack), green while talking
                                    Rectangle { anchors.fill: parent; radius: 11; color: Theme.frame }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 11
                                        color: Theme.tone("success")
                                        opacity: face.talking ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: Motion.fade(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                                    }
                                    Image {
                                        id: faceImg
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        source: face.m?.avatar ?? ""
                                        sourceSize: Qt.size(40, 40)
                                        visible: false
                                    }
                                    Rectangle { id: faceMask; anchors.fill: faceImg; radius: width / 2; visible: false; layer.enabled: true }
                                    MultiEffect { anchors.fill: faceImg; source: faceImg; maskEnabled: true; maskSource: faceMask }
                                }
                            }
                        }
                        Text { // more than three: how many more (green if one of them talks)
                            visible: Discord.members.length > 3
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.font
                            font.pixelSize: Theme.small
                            font.letterSpacing: Theme.track(Theme.small)
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                            color: Discord.members.slice(3).some(m => m.speaking) ? Theme.tone("success") : Theme.subtext
                            Behavior on color { ColorAnimation { duration: Motion.fade(180); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            text: "+" + (Discord.members.length - 3)
                        }
                        // unread DMs: the latest sender's face with the count on it
                        Item {
                            id: dmChip
                            visible: Discord.dmCount > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: dmRow.width
                            height: 24
                            Row {
                                id: dmRow
                                spacing: 5
                                anchors.verticalCenter: parent.verticalCenter
                                Item {
                                    width: 22; height: 22
                                    anchors.verticalCenter: parent.verticalCenter
                                    Image {
                                        id: dmImg
                                        anchors.fill: parent
                                        source: Discord.dms[0]?.avatar ?? ""
                                        sourceSize: Qt.size(40, 40)
                                        visible: false
                                    }
                                    Rectangle { id: dmMask; anchors.fill: parent; radius: 11; visible: false; layer.enabled: true }
                                    MultiEffect { anchors.fill: parent; source: dmImg; maskEnabled: true; maskSource: dmMask; visible: dmImg.status === Image.Ready }
                                    Icon { anchors.centerIn: parent; visible: dmImg.status !== Image.Ready; name: "chat_bubble"; size: 15; fill: 1; color: Theme.tone("action") }
                                }
                                Rectangle { // the count: pops when it goes up
                                    id: dmBadge
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(18, dmNum.implicitWidth + 10)
                                    height: 18
                                    radius: 9
                                    color: Theme.tone("error")
                                    Text {
                                        id: dmNum
                                        anchors.centerIn: parent
                                        font.family: Theme.font
                                        font.pixelSize: Theme.caption
                                        font.letterSpacing: Theme.track(Theme.caption)
                                        font.weight: Font.Medium
                                        font.features: { "tnum": 1 }
                                        color: "white"
                                        text: Discord.dmCount > 99 ? "99+" : Discord.dmCount
                                    }
                                    Connections {
                                        target: Discord
                                        function onDmArrived(): void { dmPop.restart(); }
                                    }
                                    SequentialAnimation {
                                        id: dmPop
                                        NumberAnimation { target: dmBadge; property: "scale"; to: 1.35; duration: Motion.ms(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
                                        NumberAnimation { target: dmBadge; property: "scale"; to: 1; duration: Motion.ms(380); easing.type: Easing.OutBack; easing.overshoot: 2.5 }
                                    }
                                }
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: Discord.openDms() }
                        }
                    }
                    // live: screen recording (click stops it)
                    Row {
                        visible: Recorder.recording
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 10; height: 10; radius: 5
                            color: Theme.tone("error")
                            SequentialAnimation on opacity {
                                running: (Recorder.recording && win.state === "rest") && Motion.moves
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.font
                            font.pixelSize: Theme.body
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                            color: Theme.tone("error")
                            text: Recorder.label
                        }
                        TapHandler { onTapped: Recorder.stop() }
                    }
                    // a focus mode on: its icon (click leaves it)
                    Item {
                        visible: !!Focus.mode
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22
                        Rectangle { anchors.fill: parent; radius: 11; color: Qt.alpha(Theme.tone("action"), focusTap.pressed ? 0.3 : 0.18) }
                        Icon { anchors.centerIn: parent; name: Focus.mode?.icon ?? ""; size: 14; fill: 1; color: Theme.tone("action") }
                        TapHandler { id: focusTap; onTapped: Focus.off() }
                    }
                    // live: timer / stopwatch (click pauses, right-click stops)
                    Row {
                        id: timerChip
                        visible: Look.v.islandLive && Countdown.mode !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        opacity: Countdown.running ? 1 : 0.55
                        Behavior on opacity { NumberAnimation { duration: Motion.fade(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18; height: 18
                            Shape {
                                anchors.fill: parent
                                visible: Countdown.mode === "timer"
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Qt.alpha(Theme.tone("action"), 0.25)
                                    strokeWidth: 3
                                    fillColor: "transparent"
                                    PathAngleArc { centerX: 9; centerY: 9; radiusX: 7; radiusY: 7; startAngle: 0; sweepAngle: 360 }
                                }
                                ShapePath {
                                    strokeColor: Theme.tone("action")
                                    strokeWidth: 3
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc { centerX: 9; centerY: 9; radiusX: 7; radiusY: 7; startAngle: -90; sweepAngle: 360 * (1 - Countdown.progress) }
                                }
                            }
                            Icon { anchors.centerIn: parent; visible: Countdown.mode === "stopwatch"; name: "timer"; size: 17; fill: 1; color: Theme.tone("action") }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.font
                            font.pixelSize: Theme.body
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                            color: Theme.text
                            text: Countdown.label
                        }
                        TapHandler { acceptedButtons: Qt.LeftButton; onTapped: Countdown.toggle() }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.rightTaken = Date.now(); Countdown.stop(); } }
                    }
                    // live activities (bead-activity, IPC "activity"): a ring and how
                    // long it's been; right-click drops one
                    Repeater {
                        model: ScriptModel { values: Look.v.islandLive ? Activities.items.slice(-2) : []; objectProp: "id" }
                        delegate: Row {
                            id: act
                            required property var modelData
                            anchors.verticalCenter: parent?.verticalCenter
                            spacing: 6
                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18
                                Shape {
                                    anchors.fill: parent
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: Qt.alpha(Theme.tone("action"), 0.25)
                                        strokeWidth: 3
                                        fillColor: "transparent"
                                        PathAngleArc { centerX: 9; centerY: 9; radiusX: 7; radiusY: 7; startAngle: 0; sweepAngle: 360 }
                                    }
                                    ShapePath {
                                        strokeColor: Theme.tone("action")
                                        strokeWidth: 3
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap
                                        PathAngleArc { centerX: 9; centerY: 9; radiusX: 7; radiusY: 7; startAngle: -90; sweepAngle: act.modelData.progress < 0 ? 100 : 360 * act.modelData.progress }
                                    }
                                    // no progress known: it spins
                                    RotationAnimator on rotation {
                                        running: (act.modelData.progress < 0 && win.state === "rest") && Motion.moves
                                        from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                    }
                                }
                            }
                            // the label gives way in the middle (a file name's end is the part
                            // that tells two apart); the progress never does
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, 150)
                                elide: Text.ElideMiddle
                                font.family: Theme.font
                                font.pixelSize: Theme.body
                                font.weight: Font.Medium
                                color: Theme.text
                                textFormat: Text.PlainText
                                text: act.modelData.label
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                font.family: Theme.font
                                font.pixelSize: Theme.body
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                                color: Theme.subtext
                                text: act.modelData.progress >= 0 ? Math.round(act.modelData.progress * 100) + "%" : Activities.elapsed(act.modelData)
                            }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.rightTaken = Date.now(); Activities.items = Activities.items.filter(i => i.id !== act.modelData.id); } }
                        }
                    }
                    // two live chips at most, the newest; the rest are counted
                    Text {
                        visible: Look.v.islandLive && Activities.items.length > 2
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.font
                        font.pixelSize: Theme.small
                        font.letterSpacing: Theme.track(Theme.small)
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: Theme.subtext
                        text: "+" + (Activities.items.length - 2)
                    }
                    Rectangle { // between live chips and the rest
                        visible: Activities.items.length > 0 || Recorder.recording || Countdown.mode !== "" || Discord.inCall || Discord.dmCount > 0 || Dictation.active || Voice.active || phoneChip.visible
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 14
                        color: Qt.alpha(Theme.text, 0.15)
                    }

                    // playing: art, title, a little equaliser
                    Art {
                        visible: win.mediaShown
                        opacity: win.mediaSwapOp
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22; radius: 7
                        source: root.player?.trackArtUrl ?? ""
                    }
                    Text {
                        visible: win.mediaShown
                        opacity: win.mediaSwapOp
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 190)
                        elide: Text.ElideRight
                        font.family: Theme.font
                        font.pixelSize: Theme.body
                        font.weight: Font.Medium
                        color: Theme.text
                        text: root.player?.trackTitle ?? ""
                    }
                    Row {
                        visible: root.playing
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        height: 14
                        Repeater {
                            model: 4
                            Rectangle {
                                id: eqBar
                                required property int index
                                property real level: 0.4
                                anchors.bottom: parent.bottom
                                width: 3
                                radius: 1.5
                                height: 3 + 11 * level
                                color: Theme.tone("action")
                                Behavior on height { enabled: Motion.moves; SpringAnimation { spring: 5; damping: 0.35 } }
                                Timer {
                                    interval: 170 + eqBar.index * 23
                                    repeat: true
                                    running: root.playing && win.state === "rest"
                                    onTriggered: eqBar.level = Math.random()
                                }
                            }
                        }
                    }

                    // idle: time and weather
                    RollText {
                        easeWidth: false
                        visible: !win.mediaShown && Look.v.islandClock
                        opacity: win.mediaSwapOp
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.font
                        font.pixelSize: Theme.title
                        font.letterSpacing: Theme.track(Theme.title)
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: Theme.text
                        text: Qt.formatTime(clock.date, Look.v.clock24 ? "hh:mm" : "h:mm")
                    }
                    Row {
                        visible: !win.mediaShown && Weather.ready && Look.v.islandWeather
                        opacity: win.mediaSwapOp
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: Weather.icon(Weather.code, Weather.isDay); size: 16; fill: 1; color: Theme.subtext }
                        Label { anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.small; font.letterSpacing: Theme.track(Theme.small); text: Math.round(Weather.temp) + "°" }
                    }

                    // your widgets (Settings → Widgets): the pinned ones, an icon and a value
                    Rectangle {
                        visible: Widgets.pinned.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 14
                        color: Qt.alpha(Theme.text, 0.15)
                    }
                    Repeater {
                        model: ScriptModel { values: Widgets.pinned; objectProp: "id" }
                        delegate: Row {
                            id: wchip
                            required property var modelData
                            readonly property color tone: modelData.tone ? Theme.tone(modelData.tone) : Theme.text
                            anchors.verticalCenter: parent?.verticalCenter
                            spacing: 5
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: wchip.modelData.icon || "widgets"; size: 16; fill: 1; color: wchip.modelData.tone ? wchip.tone : Theme.subtext }
                            RollText {
                                easeWidth: false
                                anchors.verticalCenter: parent.verticalCenter
                                maxWidth: 110
                                font.family: Theme.font
                                font.pixelSize: Theme.small
                                font.letterSpacing: Theme.track(Theme.small)
                                font.weight: Font.Medium
                                font.features: { "tnum": 1 }
                                color: Theme.text
                                text: wchip.modelData.value
                            }
                            // click: a toggle flips, the rest open the dashboard's Widgets tab;
                            // right-click: check again
                            TapHandler { onTapped: { if (wchip.modelData.template === "toggle") Widgets.activate(wchip.modelData.id); else { root.tab = 8; root.pinnedOn = root.home.name; } } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.rightTaken = Date.now(); Widgets.refresh(wchip.modelData.id); } }
                        }
                    }
                    // the shelf: a tiny fanned stack of what's on it (hover or click shows it)
                    Row {
                        visible: Shelf.count > 0
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Qt.alpha(Theme.text, 0.15) }
                        Item {
                            id: mini
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property int n: Math.min(3, Shelf.count)
                            width: 18 + (n - 1) * 9; height: 20
                            Repeater {
                                model: mini.n
                                ClippingRectangle {
                                    id: m
                                    required property int index
                                    readonly property var it: Shelf.items[index] ?? null
                                    x: index * 9; y: 1
                                    z: mini.n - index
                                    width: 18; height: 18; radius: 5
                                    rotation: [-8, 5, 12][index]
                                    color: it?.kind === "folder" ? Qt.tint(Theme.frame, Qt.alpha(Theme.tone("action"), 0.35)) : Qt.tint(Theme.frame, Qt.alpha(Theme.text, 0.16))
                                    border.width: 2; border.color: Theme.frame
                                    Image {
                                        anchors.fill: parent
                                        visible: status === Image.Ready
                                        source: m.it?.kind === "image" && m.it.path ? "file://" + m.it.path : ""
                                        sourceSize: Qt.size(40, 40)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }
                                }
                            }
                        }
                        Label { visible: Shelf.count > 3; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); color: Theme.subtext; text: "+" + (Shelf.count - 3) }
                        TapHandler { onTapped: win.shelfCard = true }
                    }
                    Text {
                        visible: Widgets.chips.more > 0
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.font
                        font.pixelSize: Theme.small
                        font.letterSpacing: Theme.track(Theme.small)
                        font.weight: Font.Medium
                        color: Theme.subtext
                        text: "+" + Widgets.chips.more
                    }
                }

                // ── activity: workspaces ──
                Row {
                    id: wsRow
                    anchors.centerIn: parent
                    spacing: 6
                    opacity: win.state === "activity" && root.activity === "workspace" ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}

                    // special workspace: its name
                    Row {
                        visible: root.special
                        spacing: 8
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "layers"; size: 18; fill: 1; color: Theme.tone("action") }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.font
                            font.pixelSize: Theme.body
                            font.weight: Font.Medium
                            color: Theme.text
                            width: Math.min(implicitWidth, 220)
                            elide: Text.ElideRight
                            text: (root.workspace?.name ?? "").replace(/^special:/, "") || "special"
                        }
                    }
                    Repeater {
                        model: root.special ? [] : root.workspaceIds
                        Rectangle {
                            id: dot
                            required property int modelData
                            readonly property bool current: modelData === root.workspace?.id
                            anchors.verticalCenter: parent.verticalCenter
                            width: current ? 34 : 10
                            height: current ? 20 : 10
                            radius: height / 2
                            color: current ? Theme.tone("action") : Qt.alpha(Theme.text, 0.3)
                            Behavior on width { enabled: Motion.moves; SpringAnimation { spring: 4.5; damping: 0.3; epsilon: 0.2 } }
                            Behavior on height { enabled: Motion.moves; SpringAnimation { spring: 4.5; damping: 0.3; epsilon: 0.2 } }
                            Behavior on color { ColorAnimation { duration: Motion.fade(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            Text {
                                anchors.centerIn: parent
                                visible: dot.current
                                font.family: Theme.font
                                font.pixelSize: Theme.caption
                                font.letterSpacing: Theme.track(Theme.caption)
                                font.weight: Font.Medium
                                color: Theme.frame
                                text: dot.modelData
                            }
                        }
                    }
                }

                // ── activity: levels ──
                Row {
                    anchors.centerIn: parent
                    spacing: 12
                    opacity: win.state === "activity" && ["volume", "mic", "brightness"].includes(root.activity) ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    readonly property color tone: root.activityDim ? Theme.neutral : Theme.tone("action")

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.activityIcon
                        size: 20
                        fill: 1
                        color: parent.tone
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.activity === "volume") Audio.toggleMute()
                        }
                    }
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 190
                        height: 20
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 6
                            radius: 3
                            color: Qt.alpha(parent.parent.tone, 0.18)
                            Rectangle {
                                height: parent.height
                                radius: 3
                                width: Math.max(height, parent.width * Math.max(0, Math.min(1, root.activityLevel)))
                                color: parent.parent.parent.tone
                                Behavior on width { enabled: Motion.moves; SpringAnimation { spring: drag.pressed ? 9 : 4.5; damping: drag.pressed ? 0.45 : 0.26; epsilon: 0.2 } }
                            }
                        }
                        MouseArea {
                            id: drag
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            enabled: root.activity !== "mic"
                            function set(x: real): void {
                                const v = Math.max(0, Math.min(1, x / width));
                                if (root.activity === "brightness") Brightness.set(root.activityScreen, v);
                                else Audio.setVolume(v);
                            }
                            onPressed: e => set(e.x)
                            onPositionChanged: e => { if (pressed) set(e.x); }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 32
                        horizontalAlignment: Text.AlignRight
                        font.family: Theme.font
                        font.pixelSize: Theme.small
                        font.letterSpacing: Theme.track(Theme.small)
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                        color: parent.tone
                        text: root.levelKind === "mic" ? (Audio.micMuted ? "off" : "on")
                            : root.activityDim ? "off" : Math.round(root.activityLevel * 100)
                    }
                }

                // ── activity: a new notification ──
                Item {
                    anchors.fill: parent
                    opacity: win.state === "activity" && root.activity === "notif" ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    readonly property var e: root.peekEntry
                    Row {
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 34; height: 34; radius: 17
                            color: Qt.alpha(Theme.tone("action"), 0.15)
                            readonly property url src: parent.parent.e?.image ? parent.parent.e.image
                                : parent.parent.e?.appIcon ? Quickshell.iconPath(parent.parent.e.appIcon, true) : ""
                            Image {
                                id: nimg
                                anchors.centerIn: parent
                                width: 22; height: 22
                                sourceSize: Qt.size(48, 48)
                                source: parent.src
                                fillMode: Image.PreserveAspectFit
                                visible: status === Image.Ready
                            }
                            Icon { anchors.centerIn: parent; visible: nimg.status !== Image.Ready; name: "notifications"; size: 18; fill: 1; color: Theme.tone("action") }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 300
                            Label {
                                width: parent.width
                                visible: text !== ""
                                elide: Text.ElideRight
                                font.pixelSize: Theme.caption
                                font.letterSpacing: Theme.track(Theme.caption)
                                text: parent.parent.parent.e?.appName ?? ""
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                font.family: Theme.font
                                font.pixelSize: Theme.body
                                font.weight: Font.Medium
                                color: Theme.text
                                // some apps put everything in the body
                                text: parent.parent.parent.e?.summary || parent.parent.parent.e?.body || ""
                            }
                        }
                    }
                    TapHandler {
                        onTapped: {
                            const e = root.peekEntry;
                            if (e && Notifs.invoke(e.key, "default")) Notifs.remove(e.key);
                            root.activity = "";
                        }
                    }
                }

                // ── activity: a Discord call ringing: the caller, big, with rings
                // rippling out of their avatar; Answer joins, Decline stops ringing ──
                Item {
                    id: callCard
                    anchors.fill: parent
                    opacity: win.state === "activity" && root.activity === "call" ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    // kept while the card fades out (Discord.ring is null by then)
                    property var call: null
                    Connections { target: Discord; function onRingChanged() { if (Discord.ring) callCard.call = Object.assign({ kind: "discord" }, Discord.ring); } }
                    Connections {
                        target: Calls
                        function onRang(call: var) { callCard.call = { kind: "phone", name: Calls.who(call), avatar: "", sub: "Call on " + Calls.phoneName(call.address) }; }
                        function onDialing(call: var) { callCard.call = { kind: "phone", outgoing: true, name: Calls.who(call), avatar: "" }; }
                    }
                    Connections { target: Demo; function onPopWanted(kind) { if (kind === "call") callCard.call = Demo.worst ? DemoData.worstRing : DemoData.ring; } }
                    // springs in: a little late, so the island has room first
                    property real pop: visible ? 1 : 0
                    Behavior on pop { NumberAnimation { duration: Motion.ms(520); easing.type: Easing.OutBack; easing.overshoot: 2 } }

                    Item {
                        id: face
                        x: 22
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: 4
                        width: 60; height: 60
                        scale: 0.6 + 0.4 * callCard.pop
                        // rings rippling out while it rings
                        Repeater {
                            model: 2
                            Rectangle {
                                required property int index
                                anchors.centerIn: parent
                                width: face.width; height: width; radius: width / 2
                                color: "transparent"
                                border.width: 2
                                border.color: Theme.tone("success")
                                opacity: 0
                                SequentialAnimation on scale {
                                    running: (callCard.visible) && Motion.moves
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: index * 700 }
                                    NumberAnimation { from: 1; to: 1.7; duration: 1400; easing.type: Easing.OutCubic }
                                }
                                SequentialAnimation on opacity {
                                    running: (callCard.visible) && Motion.moves
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: index * 700 }
                                    NumberAnimation { from: 0.7; to: 0; duration: 1400; easing.type: Easing.OutCubic }
                                }
                            }
                        }
                        Image {
                            id: callImg
                            anchors.fill: parent
                            source: callCard.call?.avatar ?? ""
                            sourceSize: Qt.size(120, 120)
                            visible: false
                        }
                        Rectangle { id: callMask; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
                        MultiEffect { anchors.fill: parent; source: callImg; maskEnabled: true; maskSource: callMask; visible: callImg.status === Image.Ready }
                        Rectangle {
                            anchors.fill: parent; radius: width / 2
                            visible: callImg.status !== Image.Ready
                            color: Qt.alpha(Theme.tone("success"), 0.2)
                            readonly property string letters: callCard.call?.kind === "phone" ? MJ.initials(callCard.call?.name ?? "") : ""
                            Icon { visible: parent.letters === ""; anchors.centerIn: parent; name: "person"; size: 30; fill: 1; color: Theme.tone("success") }
                            Text {
                                visible: parent.letters !== ""
                                anchors.centerIn: parent
                                text: parent.letters
                                font.family: Theme.font; font.pixelSize: 22; font.weight: Font.DemiBold; font.letterSpacing: Theme.track(22)
                                color: Theme.tone("success")
                            }
                        }
                        // a little phone badge, wiggling like a ringer
                        Rectangle {
                            x: parent.width - width + 2; y: parent.height - height + 2
                            width: 22; height: 22; radius: 11
                            color: Theme.tone("success")
                            border.width: 2; border.color: Theme.frame
                            Icon {
                                anchors.centerIn: parent; name: "call"; size: 12; fill: 1; color: Theme.frame
                                SequentialAnimation on rotation {
                                    running: (callCard.visible) && Motion.moves
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 18; duration: 80 }
                                    NumberAnimation { to: -18; duration: 160 }
                                    NumberAnimation { to: 0; duration: 80 }
                                    PauseAnimation { duration: 700 }
                                }
                            }
                        }
                    }
                    Column {
                        anchors.left: face.right
                        anchors.leftMargin: 16
                        anchors.right: callBtns.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: face.verticalCenter
                        spacing: 2
                        opacity: callCard.pop
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            font.family: Theme.font
                            font.pixelSize: Theme.title
                            font.letterSpacing: Theme.track(Theme.title)
                            font.weight: Font.Medium
                            color: Theme.text
                            text: callCard.call?.name ?? ""
                        }
                        Text {
                            font.family: Theme.font
                            font.pixelSize: Theme.small
                            font.letterSpacing: Theme.track(Theme.small)
                            color: Theme.subtext
                            // calling out: Calling… then Ringing… as the phone says
                            text: callCard.call?.outgoing ? (Calls.elapsed || "Calling…") : callCard.call?.sub ?? "Discord call"
                        }
                    }
                    Row {
                        id: callBtns
                        anchors.right: parent.right
                        anchors.rightMargin: 22
                        anchors.verticalCenter: face.verticalCenter
                        spacing: 10
                        component CallBtn: Rectangle {
                            id: cb
                            property string glyph: ""
                            property color tone: Theme.text
                            signal hit()
                            width: 44; height: 44; radius: 22
                            color: cbMa.containsMouse ? Qt.lighter(tone, 1.15) : tone
                            scale: (cbMa.pressed ? 0.92 : 1) * callCard.pop
                            Behavior on color { ColorAnimation { duration: Motion.fade(120); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.ease } }
                            Behavior on scale { PressAnimation {} }
                            Icon { anchors.centerIn: parent; name: cb.glyph; size: 22; fill: 1; color: Theme.frame }
                            MouseArea { id: cbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cb.hit() }
                        }
                        CallBtn { glyph: "call_end"; tone: Theme.tone("error"); onHit: { if (callCard.call?.kind === "phone") Calls.hangup(); else Discord.dismiss(); root.activity = ""; } }
                        CallBtn { visible: !callCard.call?.outgoing; glyph: "call"; tone: Theme.tone("success"); onHit: { if (callCard.call?.kind === "phone") Calls.answer(); else Discord.answer(); root.activity = ""; } }
                    }
                }

                // ── activity: timer done / recording started ──
                Row {
                    id: eventRow
                    anchors.centerIn: parent
                    spacing: 10
                    opacity: win.state === "activity" && ["timerdone", "recstart", "toast"].includes(root.activity) ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    // the kind being shown, kept while the row fades out (activity is "" by then)
                    property string kind: ""
                    readonly property bool done: kind === "timerdone"
                    readonly property bool isToast: kind === "toast"
                    Connections {
                        target: root
                        function onActivityChanged() {
                            if (["timerdone", "recstart", "toast"].includes(root.activity)) eventRow.kind = root.activity;
                        }
                    }
                    // one toast following another: the new one fades in where the old was
                    property real swapOp: 1
                    NumberAnimation { id: toastIn; target: eventRow; property: "swapOp"; from: 0; to: 1; duration: Motion.fade(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
                    Connections { target: root; function onToastSwapped() { toastIn.restart(); } }
                    Icon {
                        id: eventIcon
                        opacity: eventRow.swapOp
                        anchors.verticalCenter: parent.verticalCenter
                        name: eventRow.isToast ? root.toastIcon : eventRow.done ? "alarm" : "radio_button_checked"
                        size: 20
                        fill: 1
                        color: eventRow.isToast ? (root.toastColour || Theme.tone(root.toastTone)) : eventRow.done ? Theme.tone("action") : Theme.tone("error")
                        SequentialAnimation on scale {
                            running: (eventRow.visible && eventRow.done) && Motion.moves
                            loops: Animation.Infinite
                            NumberAnimation { to: 1.25; duration: 260; easing.type: Easing.OutBack }
                            NumberAnimation { to: 1; duration: 340; easing.type: Easing.InOutSine }
                        }
                    }
                    // a toast is a glance: one line, and never wider than a third of a
                    // 1080p screen (an error's full text is in the activity's log)
                    Text {
                        id: eventText
                        opacity: eventRow.swapOp
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 560)
                        elide: Text.ElideRight
                        wrapMode: eventRow.isToast && root.toastFull ? Text.Wrap : Text.NoWrap
                        maximumLineCount: eventRow.isToast && root.toastFull ? 6 : 1
                        lineHeight: 1.15
                        textFormat: Text.PlainText
                        font.family: Theme.font
                        font.pixelSize: Theme.body
                        font.weight: Font.Medium
                        color: Theme.text
                        text: eventRow.isToast ? root.toastText : eventRow.done ? "Timer done · " + Countdown.fmtTotal(root.doneTotal) : "Recording"
                    }
                }

                // a toast cut short: click to read the rest
                MouseArea {
                    anchors.fill: parent
                    visible: eventRow.isToast && eventText.truncated && !root.toastFull && root.toastTap === null && root.pendingRun === null && win.state === "activity"
                    z: 5
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.toastFull = true; activityTimer.interval = 8000; activityTimer.restart(); }
                }
                // a toast that leads somewhere (the DND digest)
                MouseArea {
                    anchors.fill: parent
                    visible: root.toastTap !== null && root.pendingRun === null && win.state === "activity"
                    z: 5
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { const f = root.toastTap; root.toastTap = null; root.activity = ""; if (f) f(); }
                }
                // a pending close: tap to stop it, and a bar running out
                MouseArea {
                    anchors.fill: parent
                    visible: root.pendingRun !== null
                    z: 5
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.cancelPending()
                }
                Rectangle {
                    id: pendingBar
                    visible: root.pendingRun !== null && win.state === "activity"
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 5
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 2
                    radius: 1
                    color: Theme.tone("error")
                    property real remaining: 1
                    width: (parent.width - 48) * remaining
                    NumberAnimation on remaining {
                        running: root.pendingRun !== null
                        from: 1; to: 0
                        duration: pendingTimer.interval
                        easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out
                    }
                }

                // ── launcher ──
                LauncherView {
                    id: launcherView
                    onSay: (icon, text, tone) => root.toast(icon, text, tone, 2600)
                    anchors.horizontalCenter: parent.horizontalCenter
                    // follow the springing shape, so switching modes (; clipboard,
                    // : emoji) or a longer result list grows smoothly, not in a snap
                    width: win.state === "launcher" ? Math.min(sw.value, wantW + 24) : wantW
                    height: win.state === "launcher" ? sh.value : wantH
                    clip: true
                    opacity: win.state === "launcher" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { id: fadeLauncher; SequentialAnimation { PauseAnimation { duration: fadeLauncher.targetValue > 0.5 ? 110 : 0 } NumberAnimation { duration: fadeLauncher.targetValue > 0.5 ? 240 : 110; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } } }
                    onClose: root.launcherOpen = false
                }

                // ── the shelf (hover while it holds something, a drag over the island, the moment) ──
                ShelfView {
                    id: shelfView
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    active: win.state === "shelf"
                    dropping: win.dropping
                    showMoment: win.momentHere && !win.dropping && !win.shelfCard && !Shelf.showing
                    opacity: active ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    onTookOut: it => {
                        root.toast("undo", it.name + " taken off the shelf \u00b7 tap to put it back", "info", 4000, { tap: () => Shelf.undo() });
                    }
                }

                // ── media card (hover while playing) ──
                MediaCard {
                    id: mediaView
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    player: root.player
                    radius: win.radius
                    liveW: sw.value
                    liveH: sh.value
                    active: win.state === "media"
                    pointerIn: win.pointerIn
                    opacity: active ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                    onExpand: win.expanded = true
                }

                // ── workspace overview ──
                VoiceView {
                    id: voiceView
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    active: win.state === "voice"
                    opacity: active ? 1 : 0
                    visible: opacity > 0.01
                    SwapFade on opacity {}
                }
                Connections {
                    target: root
                    function onOverviewKey(name: string): void { if (win.state === "overview") overviewView.press(name); }
                }
                OverviewView {
                    id: overviewView
                    maxW: win.width - 40
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    opacity: win.state === "overview" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { id: fadeOverview; SequentialAnimation { PauseAnimation { duration: fadeOverview.targetValue > 0.5 ? 110 : 0 } NumberAnimation { duration: fadeOverview.targetValue > 0.5 ? 240 : 110; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } } }
                    onClose: root.overviewOpen = false
                }

                // ── the system update ──
                UpdateView {
                    id: updateView
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    opacity: win.state === "update" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { id: fadeUpdate; SequentialAnimation { PauseAnimation { duration: fadeUpdate.targetValue > 0.5 ? 110 : 0 } NumberAnimation { duration: fadeUpdate.targetValue > 0.5 ? 260 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } } }
                }

                // ── passkey ──
                PasskeyView {
                    id: passkeyView
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: wantW
                    height: wantH
                    opacity: win.state === "passkey" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { id: fadePasskey; SequentialAnimation { PauseAnimation { duration: fadePasskey.targetValue > 0.5 ? 110 : 0 } NumberAnimation { duration: fadePasskey.targetValue > 0.5 ? 260 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } } }
                }

                // ── open: the dashboard ──
                DashboardContent {
                    id: dash
                    Connections {
                        target: root
                        function onDashKey(name: string): void { if (win.dashKeys) { dash.keys = true; dash.handle(name, false, false, false); } }
                    }
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: win.openW
                    height: win.openH
                    opacity: win.state === "open" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { id: fadeOpen; SequentialAnimation { PauseAnimation { duration: fadeOpen.targetValue > 0.5 ? 110 : 0 } NumberAnimation { duration: fadeOpen.targetValue > 0.5 ? 320 : 90; easing.type: fadeOpen.targetValue > 0.5 ? Easing.Linear : Easing.OutCubic } } } // gone before the resting row fades in; in after the last view has gone
                    clock: clock
                    player: root.player
                    screen: win.screen
                    tab: root.tab
                    onSelect: t => root.tab = t
                    onPick: p => root.picked = p
                    onClose: root.pinnedOn = ""
                }
            }
        }
    }
}
