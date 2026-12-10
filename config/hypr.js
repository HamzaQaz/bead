.pragma library
// Hyprland, from Settings (services/Hypr.qml, Settings → Hyprland): every option
// bead offers, once. Two kinds:
//   opt: a Hyprland option ("general:gaps_in"). Applied live with
//        `hyprctl eval 'hl.config({...})'`, kept in ~/.config/hypr/bead-hypr.lua,
//        which Hyprland runs last at boot.
//   var: one of the config's variables (variables.lua: apps, keys, cursor).
//        Kept in ~/.config/hypr/bead-vars.lua, merged before the config uses
//        them; they take effect on `hyprctl reload`.
// Only what you change is kept; the rest stays as your own config has it.
// Pure: tests/tst_hypr.qml.

var PAGES = [
    { id: "hyprWindows", t: "Windows", g: "select_window", d: "Gaps, borders, corners, opacity and layout" },
    { id: "hyprEffects", t: "Effects", g: "blur_on", d: "Blur, shadows, dimming and animations" },
    { id: "hyprInput", t: "Input", g: "mouse", d: "Keyboard layout and repeat, mouse, touchpad, cursor" },
    { id: "hyprSystem", t: "Behaviour", g: "tune", d: "Focus, waking the screen, refresh rate, XWayland" },
    { id: "hyprApps", t: "Apps & keys", g: "keyboard_command_key", d: "Default apps and every Hyprland shortcut" }
];

function n(page, group, opt, label, min, max, step, unit, hint, int) { return { k: opt, opt: opt, page: page, group: group, type: "num", label: label, hint: hint || "", min: min, max: max, step: step, unit: unit || "", int: int !== false && step >= 1 }; }
function b(page, group, opt, label, hint) { return { k: opt, opt: opt, page: page, group: group, type: "bool", label: label, hint: hint || "" }; }
function c(page, group, opt, label, choices, hint) { return { k: opt, opt: opt, page: page, group: group, type: "choice", label: label, hint: hint || "", choices: choices }; }
function t(page, group, opt, label, hint) { return { k: opt, opt: opt, page: page, group: group, type: "text", label: label, hint: hint || "" }; }
function col(page, group, opt, label, hint) { return { k: opt, opt: opt, page: page, group: group, type: "color", label: label, hint: hint || "" }; }
function v(page, group, name, label, hint) { return { k: "var:" + name, v: name, page: page, group: group, type: "text", label: label, hint: hint || "" }; }
function key(group, name, label) { return { k: "var:" + name, v: name, page: "hyprApps", group: group, type: "key", label: label, hint: "" }; }

var SCHEMA = [
    // ── windows ──
    n("hyprWindows", "Gaps", "general:gaps_in", "Between windows", 0, 40, 1, "px"),
    n("hyprWindows", "Gaps", "general:gaps_out", "Around the edge", 0, 80, 1, "px"),
    n("hyprWindows", "Gaps", "general:gaps_workspaces", "Between workspaces", 0, 200, 5, "px", "As they slide past each other"),
    n("hyprWindows", "Borders & corners", "general:border_size", "Border", 0, 10, 1, "px"),
    col("hyprWindows", "Borders & corners", "general:col.active_border", "Focused border", "Empty: as your config has it (bead's follows the wallpaper)"),
    col("hyprWindows", "Borders & corners", "general:col.inactive_border", "Other borders"),
    n("hyprWindows", "Borders & corners", "decoration:rounding", "Roundness", 0, 40, 1, "px"),
    n("hyprWindows", "Borders & corners", "decoration:rounding_power", "Corner shape", 1, 10, 0.5, "", "2 is a circle's arc, higher is squircle-like", false),
    b("hyprWindows", "Borders & corners", "general:resize_on_border", "Resize by dragging a border"),
    n("hyprWindows", "Opacity", "decoration:active_opacity", "Focused window", 0.3, 1, 0.05, "%"),
    n("hyprWindows", "Opacity", "decoration:inactive_opacity", "Other windows", 0.3, 1, 0.05, "%"),
    n("hyprWindows", "Opacity", "decoration:fullscreen_opacity", "Fullscreen", 0.3, 1, 0.05, "%"),
    c("hyprWindows", "Layout", "general:layout", "Tiling", [{ v: "dwindle", t: "Dwindle" }, { v: "master", t: "Master" }, { v: "scrolling", t: "Scrolling" }]),
    b("hyprWindows", "Layout", "dwindle:preserve_split", "Keep splits", "A split's direction stays when windows close"),
    b("hyprWindows", "Layout", "dwindle:smart_split", "Split toward the pointer"),
    b("hyprWindows", "Layout", "general:allow_tearing", "Allow tearing", "Lower latency for games that ask for it"),

    // ── effects ──
    b("hyprEffects", "Blur", "decoration:blur:enabled", "Blur"),
    n("hyprEffects", "Blur", "decoration:blur:size", "Size", 1, 20, 1),
    n("hyprEffects", "Blur", "decoration:blur:passes", "Passes", 1, 6, 1, "", "More is smoother and heavier"),
    n("hyprEffects", "Blur", "decoration:blur:noise", "Grain", 0, 0.2, 0.01, "", "", false),
    n("hyprEffects", "Blur", "decoration:blur:vibrancy", "Vibrancy", 0, 1, 0.05, "%", "", false),
    b("hyprEffects", "Blur", "decoration:blur:xray", "X-ray", "Floating windows blur the wallpaper, not what's under them"),
    b("hyprEffects", "Blur", "decoration:blur:popups", "Blur menus"),
    b("hyprEffects", "Blur", "decoration:blur:special", "Blur special workspaces"),
    b("hyprEffects", "Shadow", "decoration:shadow:enabled", "Shadow"),
    n("hyprEffects", "Shadow", "decoration:shadow:range", "Size", 0, 80, 1, "px"),
    n("hyprEffects", "Shadow", "decoration:shadow:render_power", "Falloff", 1, 4, 1, "", "Higher is a sharper edge"),
    col("hyprEffects", "Shadow", "decoration:shadow:color", "Colour"),
    b("hyprEffects", "Dimming", "decoration:dim_inactive", "Dim other windows"),
    n("hyprEffects", "Dimming", "decoration:dim_strength", "How much", 0, 1, 0.05, "%", "", false),
    n("hyprEffects", "Dimming", "decoration:dim_special", "Behind special workspaces", 0, 1, 0.05, "%", "", false),
    b("hyprEffects", "Animation", "animations:enabled", "Window animations", "Game mode also turns these off while a game is fullscreen"),

    // ── input ──
    t("hyprInput", "Keyboard", "input:kb_layout", "Layout", "Comma-separated for more than one: us,de"),
    t("hyprInput", "Keyboard", "input:kb_variant", "Variant", "dvorak, intl, …"),
    t("hyprInput", "Keyboard", "input:kb_options", "Options", "grp:alt_shift_toggle, caps:escape, …"),
    n("hyprInput", "Keyboard", "input:repeat_rate", "Repeat rate", 10, 100, 1, "/s"),
    n("hyprInput", "Keyboard", "input:repeat_delay", "Repeat delay", 100, 1000, 10, "ms"),
    b("hyprInput", "Keyboard", "input:numlock_by_default", "Num Lock on at start"),
    n("hyprInput", "Mouse", "input:sensitivity", "Sensitivity", -1, 1, 0.05, "", "0 is unchanged", false),
    c("hyprInput", "Mouse", "input:accel_profile", "Acceleration", [{ v: "", t: "Default" }, { v: "flat", t: "Off" }, { v: "adaptive", t: "Adaptive" }]),
    b("hyprInput", "Mouse", "input:natural_scroll", "Natural scrolling"),
    b("hyprInput", "Mouse", "input:left_handed", "Left-handed"),
    n("hyprInput", "Mouse", "input:scroll_factor", "Scroll speed", 0.1, 3, 0.1, "×", "", false),
    c("hyprInput", "Mouse", "input:follow_mouse", "Focus follows the pointer", [{ v: 0, t: "Off" }, { v: 1, t: "Always" }, { v: 2, t: "Keys only" }, { v: 3, t: "Loose" }]),
    b("hyprInput", "Touchpad", "input:touchpad:natural_scroll", "Natural scrolling"),
    b("hyprInput", "Touchpad", "input:touchpad:disable_while_typing", "Off while typing"),
    b("hyprInput", "Touchpad", "input:touchpad:tap-to-click", "Tap to click"),
    n("hyprInput", "Touchpad", "input:touchpad:scroll_factor", "Scroll speed", 0.1, 3, 0.1, "×", "", false),
    n("hyprInput", "Cursor", "cursor:inactive_timeout", "Hide when still", 0, 30, 1, "s", "0 never hides it"),
    b("hyprInput", "Cursor", "cursor:hide_on_key_press", "Hide while typing"),
    b("hyprInput", "Cursor", "cursor:no_warps", "Don't move it with focus"),
    v("hyprInput", "Cursor", "cursorTheme", "Theme", "From the next login"),
    v("hyprInput", "Cursor", "cursorSize", "Size", "From the next login"),

    // ── behaviour ──
    b("hyprSystem", "Focus", "misc:focus_on_activate", "Apps can take focus", "A window asking for attention is focused"),
    c("hyprSystem", "Focus", "misc:on_focus_under_fullscreen", "A new window under fullscreen", [{ v: 0, t: "Stays behind" }, { v: 1, t: "Takes over" }, { v: 2, t: "Ends fullscreen" }]),
    b("hyprSystem", "Focus", "misc:middle_click_paste", "Middle-click pastes"),
    b("hyprSystem", "Waking the screen", "misc:key_press_enables_dpms", "A key press", "Turns the screens back on after they turned off"),
    b("hyprSystem", "Waking the screen", "misc:mouse_move_enables_dpms", "Moving the mouse"),
    c("hyprSystem", "Display", "misc:vrr", "Variable refresh rate", [{ v: 0, t: "Off" }, { v: 1, t: "On" }, { v: 2, t: "Fullscreen" }, { v: 3, t: "Games" }]),
    b("hyprSystem", "Display", "xwayland:force_zero_scaling", "Sharp X11 apps when scaled"),
    b("hyprSystem", "Display", "render:direct_scanout", "Direct scanout", "Less latency in fullscreen games; can flicker on some GPUs"),

    // ── apps & keys (variables) ──
    v("hyprApps", "Default apps", "terminal", "Terminal"),
    v("hyprApps", "Default apps", "browser", "Browser"),
    v("hyprApps", "Default apps", "editor", "Editor"),
    v("hyprApps", "Default apps", "fileExplorer", "Files"),
    v("hyprApps", "Default apps", "audioSettings", "Sound settings"),
    key("App keys", "kbTerminal", "Terminal"),
    key("App keys", "kbBrowser", "Browser"),
    key("App keys", "kbEditor", "Editor"),
    key("App keys", "kbFileExplorer", "Files"),
    key("Window keys", "kbCloseWindow", "Close"),
    key("Window keys", "kbWindowFullscreen", "Fullscreen"),
    key("Window keys", "kbWindowBorderedFullscreen", "Maximise"),
    key("Window keys", "kbToggleWindowFloating", "Float"),
    key("Window keys", "kbPinWindow", "Pin"),
    key("Window keys", "kbWindowPip", "Picture in picture"),
    key("Window keys", "kbMoveWindow", "Move with the mouse"),
    key("Window keys", "kbResizeWindow", "Resize with the mouse"),
    key("Window keys", "kbToggleGroup", "Group"),
    key("Window keys", "kbUngroup", "Ungroup"),
    key("Window keys", "kbWindowGroupCycleNext", "Next in group"),
    key("Window keys", "kbWindowGroupCyclePrev", "Previous in group"),
    key("Workspace keys", "kbGoToWs", "Go to workspace (+ number)"),
    key("Workspace keys", "kbMoveWinToWs", "Move window to workspace (+ number)"),
    key("Workspace keys", "kbGoToWsGroup", "Go to group (+ number)"),
    key("Workspace keys", "kbMoveWinToWsGroup", "Move window to group (+ number)"),
    key("Workspace keys", "kbNextWs", "Next workspace"),
    key("Workspace keys", "kbPrevWs", "Previous workspace"),
    key("Workspace keys", "kbSpecialWs", "Scratchpad"),
    key("Workspace keys", "kbSystemMonitorWs", "System monitor"),
    key("Workspace keys", "kbMusicWs", "Music"),
    key("Workspace keys", "kbCommunicationWs", "Chat"),
    key("Workspace keys", "kbTodoWs", "To-do"),
    key("Shell keys", "kbSession", "Power menu"),
    key("Shell keys", "kbShowSidebar", "Sidebar"),
    key("Shell keys", "kbClearNotifs", "Clear notifications"),
    key("Shell keys", "kbShowPanels", "Panels"),
    key("Shell keys", "kbToggleIsland", "Island"),
    key("Shell keys", "kbLock", "Lock"),
    key("Shell keys", "kbRestoreLock", "Restore the lock")
];

var _byKey = {};
SCHEMA.forEach(function (o) { _byKey[o.k] = o; });
function entry(k) { return _byKey[k] || null; }

// a value checked against its option; undefined when it can't be used
function clean(o, x) {
    if (!o) return undefined;
    switch (o.type) {
    case "bool": return typeof x === "boolean" ? x : x === 1 || x === 0 ? !!x : undefined;
    case "num":
        if (typeof x !== "number" || !isFinite(x)) return undefined;
        x = Math.min(o.max, Math.max(o.min, Math.round(x / o.step) * o.step));
        return o.int ? Math.round(x) : Number(x.toFixed(4));
    case "choice": return o.choices.some(function (ch) { return ch.v === x; }) ? x : undefined;
    case "color": return typeof x === "string" && /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(x) ? x.toLowerCase() : undefined;
    case "key": return typeof x === "string" && /^[A-Za-z0-9_ +]{1,60}$/.test(x) && x.trim() ? x.trim().replace(/\s*\+\s*/g, " + ") : undefined;
    default: return typeof x === "string" && x.length <= 200 && !/[\n\r]/.test(x) ? x : undefined;
    }
}
// the kept changes, each checked: what isn't an option or can't be used is dropped
function load(obj) {
    var out = {};
    for (var k in (obj || {})) { var x = clean(entry(k), obj[k]); if (x !== undefined) out[k] = x; }
    return out;
}

// `hyprctl -j --batch "getoption a; getoption b"` → { "a": value }
function parseOptions(text) {
    var out = {};
    var m = String(text || "").match(/\{"option"[^{}]*\}/g) || [];
    m.forEach(function (s) {
        var j; try { j = JSON.parse(s); } catch (e) { return; }
        var o = entry(j.option); if (!o) return;
        var x;
        if ("int" in j) x = j.int;
        else if ("float" in j) x = j.float;
        else if ("str" in j) x = j.str;
        else if ("css" in j) x = parseInt(String(j.css).split(/\s+/)[0], 10);
        else if ("gradient" in j) { var g = String(j.gradient).split(/\s+/)[0]; x = /^[0-9a-f]{8}$/i.test(g) ? "#" + g.slice(2) + g.slice(0, 2) : ""; }
        if (o.type === "bool") x = !!x;
        if (o.type === "color" && typeof x === "string") x = x.replace(/ff$/i, "").toLowerCase();
        if (o.type === "num" && typeof x === "number") x = o.int ? Math.round(x) : Number(x.toFixed(4));
        if (x === "[[EMPTY]]") x = "";
        out[o.k] = x;
    });
    return out;
}
function queryCommand() {
    return SCHEMA.filter(function (o) { return o.opt; }).map(function (o) { return "getoption " + o.opt; }).join("; ");
}

// variables.lua (and overrides) → { name: string }: plain `name = "x"` / `name = 12` lines
function parseVars(text) {
    var out = {};
    String(text || "").split("\n").forEach(function (l) {
        var m = l.match(/^\s*([A-Za-z_]\w*)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|(-?[0-9.]+))\s*,?\s*(--.*)?$/);
        if (m) out[m[1]] = m[2] !== undefined ? m[2].replace(/\\(.)/g, "$1") : m[3];
    });
    return out;
}

// ── Lua ──
function luaString(s) { return '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"'; }
function luaValue(o, x) {
    if (o.type === "bool") return x ? "true" : "false";
    if (o.type === "num" || (o.type === "choice" && typeof x === "number")) return String(x);
    if (o.type === "color") { var h = x.slice(1); return luaString("rgba(" + (h.length === 6 ? h + "ff" : h) + ")"); }
    if (o.opt && o.type === "text" && x === "") return luaString("");
    if (o.v === "cursorSize" && /^[0-9]+$/.test(x)) return x;
    return luaString(x);
}
// "decoration:blur:size" → ["decoration", "blur", "size"]; "general:col.active_border" → [..., "col", "active_border"]
function path(opt) { return opt.split(/[:.]/); }
function luaKey(k) { return /^[A-Za-z_]\w*$/.test(k) ? k : "[" + luaString(k) + "]"; }
// options → one nested table literal
function luaTable(values) {
    var tree = {};
    Object.keys(values).sort().forEach(function (k) {
        var o = entry(k); if (!o || !o.opt) return;
        var p = path(o.opt), node = tree;
        for (var i = 0; i < p.length - 1; i++) node = node[p[i]] = node[p[i]] || {};
        node[p[p.length - 1]] = { __lua: luaValue(o, values[k]) };
    });
    function emit(node, ind) {
        var keys = Object.keys(node);
        if (!keys.length) return "{}";
        return "{\n" + keys.map(function (k) {
            var x = node[k];
            return ind + "    " + luaKey(k) + " = " + (x.__lua !== undefined ? x.__lua : emit(x, ind + "    "));
        }).join(",\n") + ",\n" + ind + "}";
    }
    return emit(tree, "");
}
// one live change: `hyprctl eval` takes it
function evalLua(values) { return "hl.config(" + luaTable(values).replace(/\n\s*/g, " ") + ")"; }

function optionsFile(values) {
    var keep = {};
    for (var k in values) if (entry(k) && entry(k).opt) keep[k] = values[k];
    return "-- Written by bead (Settings → Hyprland). Changes made there are saved here;\n"
        + "-- edit there, or delete this file to go back to your own config.\n"
        + "-- Hyprland runs it last, from hyprland.lua: pcall(require, \"bead-hypr\")\n\n"
        + (Object.keys(keep).length ? "hl.config(" + luaTable(keep) + ")\n" : "");
}
function varsFile(values) {
    var lines = [];
    Object.keys(values).sort().forEach(function (k) {
        var o = entry(k); if (o && o.v) lines.push("    " + luaKey(o.v) + " = " + luaValue(o, values[k]) + ",");
    });
    return "-- Written by bead (Settings → Hyprland → Apps & keys): your config's\n"
        + "-- variables, as changed there. hyprland.lua merges it over variables.lua.\n"
        + "return {\n" + lines.join("\n") + (lines.length ? "\n" : "") + "}\n";
}

// ── hooking it into the config ──
// lines hyprland.lua needs, once each; `missing` says which aren't there yet
var HOOK_EARLY = 'do local ok, t = pcall(require, "bead-vars"); if ok and type(t) == "table" then local vars = require("variables"); for k, x in pairs(t) do vars[k] = x end end end -- bead: Settings → Hyprland';
var HOOK_LATE = ['pcall(require, "bead-monitors") -- bead: Displays', 'pcall(require, "bead-hypr") -- bead: Settings → Hyprland'];
function hooked(main) {
    main = String(main || "");
    return { early: main.indexOf('"bead-vars"') >= 0, monitors: main.indexOf('"bead-monitors"') >= 0, late: main.indexOf('"bead-hypr"') >= 0 };
}
// hyprland.lua with the hooks added: the variables before the first module that
// reads them, the options and monitors at the very end (they win)
function hook(main) {
    main = String(main || "");
    var h = hooked(main), out = main;
    if (!h.early) {
        var i = out.search(/^require\("hyprland\./m);
        if (i >= 0) out = out.slice(0, i) + HOOK_EARLY + "\n" + out.slice(i);
    }
    var tail = [];
    if (!h.monitors) tail.push(HOOK_LATE[0]);
    if (!h.late) tail.push(HOOK_LATE[1]);
    if (tail.length) out = out.replace(/\s*$/, "\n") + "\n-- bead's saved changes, last so they win\n" + tail.join("\n") + "\n";
    return out;
}

function search(q) {
    var words = String(q || "").toLowerCase().split(/\s+/).filter(Boolean);
    if (!words.length) return [];
    return SCHEMA.filter(function (o) {
        var hay = (o.label + " " + o.hint + " " + o.group + " " + (o.opt || o.v)).toLowerCase();
        return words.every(function (w) { return hay.indexOf(w) >= 0; });
    });
}
