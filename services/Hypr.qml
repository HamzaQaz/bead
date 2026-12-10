pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../config/hypr.js" as H

// Hyprland from Settings (config/hypr.js). A change applies at once (options
// through `hyprctl eval`, variables through `hyprctl reload`) and is kept in
// ~/.config/bead/hypr.json, written out for Hyprland as ~/.config/hypr/bead-hypr.lua
// (run last) and bead-vars.lua (merged before the config reads its variables).
// hyprland.lua loads them once hooked (`hook()`, a button in Settings), so they
// hold from boot; until then bead re-applies the options each time it starts.
Singleton {
    id: root

    readonly property string hyprDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/hypr"
    readonly property string mainPath: hyprDir + "/hyprland.lua"

    property var kept: ({})     // what you changed: key → value
    property var was: ({})      // each changed option's value before bead first changed it
    property var live: ({})     // Hyprland's options now (hyprctl getoption)
    property var base: ({})     // the config's variables, before bead's
    // every option: yours, else what Hyprland or the config has
    readonly property var v: {
        const out = Object.assign({}, live, base);
        for (const k in kept) out[k] = kept[k];
        return out;
    }
    property var hooks: ({ early: false, monitors: false, late: false })
    readonly property bool hooked: hooks.early && hooks.monitors && hooks.late
    readonly property bool canHook: mainText !== "" && /^require\("hyprland\./m.test(mainText)
    property string mainText: ""
    property string error: ""

    function changed(k: string): bool { return k in kept; }
    function count(page: string): int { return Object.keys(kept).filter(k => !page || H.entry(k)?.page === page).length; }

    function set(k: string, x: var): void {
        const o = H.entry(k);
        const c = H.clean(o, x);
        if (c === undefined) return;
        const next = Object.assign({}, kept);
        next[k] = c;
        if (o.opt && !(k in was) && k in live) { const w = Object.assign({}, was); w[k] = live[k]; was = w; }
        kept = next;
        if (o.opt) push(k, c);
        else reloadSoon.restart();
        save();
    }
    function reset(k: string): void {
        if (!(k in kept)) return;
        const o = H.entry(k);
        const next = Object.assign({}, kept);
        delete next[k];
        kept = next;
        if (o?.opt && k in was) {
            push(k, was[k]);
            const w = Object.assign({}, was); delete w[k]; was = w;
        } else if (o?.v) reloadSoon.restart();
        save();
    }
    function resetPage(page: string): void { for (const k of Object.keys(kept)) if (!page || H.entry(k)?.page === page) reset(k); }

    // ── Hyprland ──
    // live changes, batched: a dragged slider sends one eval per frame at most,
    // and never two at once
    property var pending: ({})
    function push(k: string, x: var): void { const p = Object.assign({}, pending); p[k] = x; pending = p; if (!flush.running) flush.start(); }
    function run(values: var): void { pending = Object.assign({}, pending, values); if (!flush.running) flush.start(); }
    Timer {
        id: flush
        interval: 16
        onTriggered: {
            if (runner.running) { restart(); return; }
            if (!Object.keys(root.pending).length) return;
            runner.command = ["hyprctl", "eval", H.evalLua(root.pending)];
            root.pending = {};
            runner.running = true;
        }
    }
    Process {
        id: runner
        stdout: StdioCollector { onStreamFinished: { const t = text.trim(); root.error = t && t !== "ok" ? t : ""; probeSoon.restart(); } }
    }
    // variables are read as the config loads: a reload (after a pause, so typing a key doesn't reload per letter)
    Timer { id: reloadSoon; interval: 1200; onTriggered: { root.writeFiles(); reloader.running = true; } }
    Process { id: reloader; command: ["hyprctl", "reload"]; onExited: probeSoon.restart() }
    Timer { id: probeSoon; interval: 400; onTriggered: root.refresh() }

    function refresh(): void {
        prober.running = true;
        varsReader.running = true;
        mainFile.reload();
    }
    Process {
        id: prober
        command: ["hyprctl", "-j", "--batch", H.queryCommand()]
        stdout: StdioCollector { onStreamFinished: root.live = H.parseOptions(text) }
    }
    // the config's variables, then its own overrides of them (hypr-vars), without bead's
    Process {
        id: varsReader
        command: ["sh", "-c", 'cat "$1/variables.lua" "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/hypr-vars.lua" 2>/dev/null', "sh", root.hyprDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = H.parseVars(text), out = {};
                for (const o of H.SCHEMA) if (o.v && o.v in all) out[o.k] = all[o.v];
                root.base = out;
            }
        }
    }

    // ── hooking bead's files into hyprland.lua (a copy of it is kept first) ──
    FileView {
        id: mainFile
        path: root.mainPath
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { root.mainText = text(); root.hooks = H.hooked(root.mainText); }
        onLoadFailed: { root.mainText = ""; root.hooks = H.hooked(""); }
    }
    function hook(): void {
        if (!canHook || hooked) return;
        writeFiles();
        // bead-monitors.lua must be today's layout before Hyprland starts reading it
        Displays.saveAfterRefresh = true;
        Displays.refresh();
        hooker.command = ["sh", "-c", 'cp -p "$1" "$1.bak-bead-$(date +%Y%m%d-%H%M%S)" && printf "%s" "$2" > "$1.bead-tmp" && mv "$1.bead-tmp" "$1"',
            "sh", mainPath, H.hook(mainText)];
        hooker.running = true;
    }
    Process {
        id: hooker
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.error = text.trim() }
        onExited: code => { if (code === 0) { mainFile.reload(); hookedCheck.restart(); } }
    }
    // after hooking, a reload proves the config still loads
    Timer { id: hookedCheck; interval: 1500; onTriggered: { reloader.running = true; errorsCheck.running = true; } }
    Process {
        id: errorsCheck
        command: ["hyprctl", "configerrors"]
        stdout: StdioCollector { onStreamFinished: { const t = text.trim(); root.error = t && !/^no errors/i.test(t) ? t : ""; } }
    }

    // ── the files ──
    property bool loaded: false
    function save(): void { if (loaded) saveTimer.restart(); }
    Timer { id: saveTimer; interval: 250; onTriggered: { store.setText(JSON.stringify({ values: root.kept, was: root.was }, null, 2)); root.writeFiles(); } }
    function writeFiles(): void {
        optsFile.setText(H.optionsFile(kept));
        varsFile.setText(H.varsFile(kept));
    }
    FileView { id: optsFile; path: root.hyprDir + "/bead-hypr.lua"; printErrors: false; atomicWrites: true }
    FileView { id: varsFile; path: root.hyprDir + "/bead-vars.lua"; printErrors: false; atomicWrites: true }
    FileView {
        id: store
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/bead/hypr.json"
        blockLoading: true
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const o = JSON.parse(text());
                root.kept = H.load(o.values ?? {});
                const w = {};
                for (const k in o.was ?? {}) if (H.entry(k)?.opt && H.clean(H.entry(k), o.was[k]) !== undefined) w[k] = o.was[k];
                root.was = w;
            } catch (e) {}
            root.loaded = true;
            root.startup();
        }
        onLoadFailed: { root.loaded = true; root.startup(); }
    }
    // bead starting: the kept options again, in case hyprland.lua doesn't load
    // them (not hooked yet, or Hyprland was reloaded without them)
    function startup(): void {
        const opts = {};
        for (const k in kept) if (H.entry(k)?.opt) opts[k] = kept[k];
        if (Object.keys(opts).length && !hooks.late) run(opts);
        refresh();
    }

    IpcHandler {
        target: "hypr"
        function get(k: string): string { return JSON.stringify(k ? root.v[k] : root.kept); }
        // a value as JSON: hypr set general:gaps_in 8, hypr set var:terminal '"foot"'
        function set(k: string, json: string): string {
            if (!H.entry(k)) return "no such option";
            let x; try { x = JSON.parse(json); } catch (e) { x = json; }
            root.set(k, x);
            return JSON.stringify(root.kept[k] ?? null);
        }
        function reset(k: string): void { k ? root.reset(k) : root.resetPage(""); }
        function hook(): string { root.hook(); return root.canHook ? "hooking" : "hyprland.lua isn't bead's layout: add the lines from Settings by hand"; }
        function status(): string { return JSON.stringify({ hooks: root.hooks, kept: Object.keys(root.kept).length, error: root.error }); }
    }
}
