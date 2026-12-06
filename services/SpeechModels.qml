pragma Singleton

import QtQuick
import Quickshell
import qs.config
import Quickshell.Io

// Dictation's speech models (data/speech-models.json): which are downloaded,
// which one is in use, and fetching one when you pick it. bin/bead-models does
// the work (only models on the list, each checked against its sha256).
// Voice commands transcribe through the same whisper-server, so they use it too.
Singleton {
    id: root

    property var models: []          // the list, each with .present
    property string fallback: "base.en"
    property string fetching: ""     // the id downloading now
    property real progress: 0
    property string error: ""     // why the last download failed

    // in use: the one you picked once it's downloaded, else the default
    readonly property var current: {
        const picked = models.find(m => m.id === Settings.dictationModel && m.present);
        return picked ?? models.find(m => m.id === fallback) ?? null;
    }
    readonly property string path: Paths.models + "/" + (current?.file ?? "ggml-base.en.bin")
    readonly property string lang: current?.lang ?? "en"

    // picking one: use it if it's here, else fetch it and switch once it lands
    function pick(id: string): void {
        const m = models.find(x => x.id === id);
        if (!m) return;
        if (m.present) { Settings.dictationModel = id; return; }
        if (fetching) return;
        error = "";
        fetching = id;
        progress = 0;
        getter.command = [Paths.cmd("bead-models"), "get", id];
        getter.running = true;
    }
    function cancel(): void { if (getter.running) getter.signal(15); }
    function refresh(): void { lister.running = true; }

    Component.onCompleted: refresh()

    Process {
        id: lister
        command: [Paths.cmd("bead-models"), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    root.models = d.models;
                    root.fallback = d.default;
                } catch (e) { console.warn("speech models:", e); }
            }
        }
    }
    Process {
        id: getter
        stdout: SplitParser {
            onRead: line => {
                let m;
                try { m = JSON.parse(line); } catch (e) { return; }
                if (m.progress !== undefined) root.progress = m.progress;
                else if (m.done) Settings.dictationModel = root.fetching;
                else if (m.error) root.error = m.error;
            }
        }
        onExited: { root.fetching = ""; root.progress = 0; root.refresh(); }
    }
}
