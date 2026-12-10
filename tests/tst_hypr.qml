import QtQuick
import QtTest
import "../config/hypr.js" as H

// Hyprland from Settings (config/hypr.js): the schema, values on the way in,
// reading hyprctl, and the Lua that's applied live and kept for boot.
TestCase {
    name: "Hypr"

    function test_every_option_is_once_on_a_page() {
        const pages = H.PAGES.map(p => p.id), seen = {};
        for (const o of H.SCHEMA) {
            verify(!seen[o.k], "once: " + o.k);
            seen[o.k] = true;
            verify(pages.indexOf(o.page) >= 0, o.k + " has a page");
            verify(o.label.length > 0, o.k + " has a label");
            verify(!!o.opt !== !!o.v, o.k + " is an option or a variable");
        }
        for (const p of H.PAGES) verify(H.SCHEMA.some(o => o.page === p.id), p.id + " has options");
    }

    function test_values_are_checked() {
        compare(H.clean(H.entry("general:gaps_in"), 99), 40);
        compare(H.clean(H.entry("general:gaps_in"), 4.6), 5);
        compare(H.clean(H.entry("general:gaps_in"), "8"), undefined);
        compare(H.clean(H.entry("decoration:active_opacity"), 0.93), 0.95);
        compare(H.clean(H.entry("input:sensitivity"), -0.31), -0.3);
        compare(H.clean(H.entry("misc:vrr"), 2), 2);
        compare(H.clean(H.entry("misc:vrr"), 7), undefined);
        compare(H.clean(H.entry("general:col.active_border"), "#AABBCC"), "#aabbcc");
        compare(H.clean(H.entry("general:col.active_border"), "red"), undefined);
        compare(H.clean(H.entry("var:kbTerminal"), "super+return"), "super + return");
        compare(H.clean(H.entry("var:kbTerminal"), "SUPER; rm"), undefined);
        compare(H.clean(H.entry("var:terminal"), "kitty\nrm"), undefined);
        compare(H.load({ "general:gaps_in": 8, nope: 1, "misc:vrr": "x" }), { "general:gaps_in": 8 });
    }

    function test_reads_hyprctl_batch_output() {
        const text = '{"option": "general:gaps_in", "css": "5 5 5 5", "set": true }\n\n\n'
            + '{"option": "decoration:blur:enabled", "int": 1, "set": true }\n\n\n'
            + '{"option": "general:col.active_border", "gradient": "8cddc2a9 0deg", "set": true }\n\n\n'
            + '{"option": "decoration:shadow:color", "gradient": "ff000000 0deg", "set": true }\n\n\n'
            + '{"option": "input:kb_variant", "str": "[[EMPTY]]", "set": false }\n\n\n'
            + '{"option": "decoration:active_opacity", "float": 0.950000, "set": true }\n'
            + '{"option": "unknown:thing", "int": 3, "set": true }';
        const v = H.parseOptions(text);
        compare(v["general:gaps_in"], 5);
        compare(v["decoration:blur:enabled"], true);
        compare(v["general:col.active_border"], "#ddc2a98c");
        compare(v["decoration:shadow:color"], "#000000");
        compare(v["input:kb_variant"], "");
        compare(v["decoration:active_opacity"], 0.95);
        verify(!("unknown:thing" in v));
        verify(H.queryCommand().indexOf("getoption general:gaps_in; ") === 0);
    }

    function test_reads_variables() {
        const v = H.parseVars('return {\n    terminal = "kitty",\n    cursorSize  = 24,\n    blurEnabled = true,\n    kbLock = "SUPER + L", -- lock\n}');
        compare(v.terminal, "kitty");
        compare(v.cursorSize, "24");
        compare(v.kbLock, "SUPER + L");
        verify(!("blurEnabled" in v));
    }

    function test_live_change_is_one_line_of_lua() {
        compare(H.evalLua({ "decoration:blur:size": 6 }), "hl.config({ decoration = { blur = { size = 6, }, }, })");
        compare(H.evalLua({ "general:col.active_border": "#112233" }), 'hl.config({ general = { col = { active_border = "rgba(112233ff)", }, }, })');
        compare(H.evalLua({ "input:touchpad:tap-to-click": true }), 'hl.config({ input = { touchpad = { ["tap-to-click"] = true, }, }, })');
    }

    function test_boot_files_keep_only_their_own_kind() {
        const vals = { "general:gaps_in": 8, "general:gaps_out": 12, "misc:vrr": 2, "var:terminal": 'my "term"', "var:cursorSize": "32" };
        const opts = H.optionsFile(vals);
        verify(opts.indexOf("gaps_in = 8") > 0 && opts.indexOf("gaps_out = 12") > 0 && opts.indexOf("vrr = 2") > 0);
        verify(opts.indexOf("terminal") < 0);
        const vars = H.varsFile(vals);
        verify(vars.indexOf('terminal = "my \\"term\\""') > 0);
        verify(vars.indexOf("cursorSize = 32,") > 0);
        verify(vars.indexOf("gaps") < 0);
        verify(H.optionsFile({}).indexOf("hl.config") < 0, "nothing kept: no call");
    }

    function test_hooks_go_in_once() {
        const main = 'local x = 1\nrequire("hyprland.env")\nrequire("hyprland.general")\nrequire("hypr-user")\n';
        const once = H.hook(main);
        verify(once.indexOf('"bead-vars"') < once.indexOf('require("hyprland.env")'), "variables before the modules");
        verify(once.indexOf('"bead-hypr"') > once.indexOf('require("hypr-user")'), "options last");
        verify(once.indexOf('"bead-monitors"') > 0);
        compare(H.hook(once), once, "idempotent");
        compare(H.hooked(once), { early: true, monitors: true, late: true });
        compare(H.hooked(main), { early: false, monitors: false, late: false });
    }
}
