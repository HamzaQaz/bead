pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Emoji and symbols (data/emojis.txt, from Caelestia's CLI: "<char> <words>").
// search() matches every typed word against the names; type() types the
// character into the window you were in (pasted, as Clipboard does), or copies it.
Singleton {
    id: root

    property list<var> all: []   // { c, name }
    FileView {
        path: Quickshell.shellPath("data/emojis.txt")
        onLoaded: {
            const out = [];
            for (const line of text().split("\n")) {
                const sp = line.indexOf(" ");
                if (sp > 0) out.push({ c: line.slice(0, sp), name: line.slice(sp + 1) });
            }
            root.all = out;
        }
    }

    function search(q: string): list<var> {
        const words = q.toLowerCase().split(/\s+/).filter(w => w);
        if (!words.length) return all.slice(0, 60);
        const out = [];
        const esc = w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        const res = words.map(w => ({ whole: new RegExp("(^|\\s)" + esc(w) + "(\\s|$)"), lead: new RegExp("(^|\\s)" + esc(w)) }));
        for (const e of all) {
            const n = e.name.toLowerCase();
            if (!words.every(w => n.includes(w))) continue;
            // a whole word beats the start of one beats the middle of one; then
            // the earlier it comes (the name leads, keywords follow: "smile"
            // found "face exhaling … smile" before "smiling face"), then shorter
            const s = res.reduce((acc, r) => acc + (r.whole.test(n) ? 3 : r.lead.test(n) ? 2 : 1), 0);
            const at = Math.min(...res.map((r, i) => { const m = n.match(r.whole); return m ? m.index : 1000 + n.indexOf(words[i]); }));
            out.push({ e, s, at, len: n.length });
        }
        return out.sort((a, b) => b.s - a.s || a.at - b.at || a.len - b.len).slice(0, 60).map(x => x.e);
    }

    function type(e: var, copyOnly: bool): void {
        if (copyOnly) Quickshell.execDetached(["wl-copy", e.c]);
        // pasted (Ctrl+V, Ctrl+Shift+V in a terminal, as the clipboard picker
        // does), not typed: wtype typing an emoji into Chromium and Electron
        // apps gave a box (they keep its first keymap; tried in Helium)
        else Quickshell.execDetached(["sh", "-c", `printf %s "$1" | wl-copy; sleep 0.25
            case $(hyprctl activewindow -j 2>/dev/null | jq -r '.class // ""') in
            *kitty*|*foot*|*alacritty*|*Alacritty*|*wezterm*|*ghostty*|*konsole*|*terminal*|*Terminal*) wtype -M ctrl -M shift -k v -m shift -m ctrl ;;
            *) wtype -M ctrl -k v -m ctrl ;;
            esac`, "sh", e.c]);
    }
}
