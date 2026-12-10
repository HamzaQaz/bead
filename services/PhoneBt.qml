pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import qs.config

// A phone over Bluetooth, beyond sound and calls (services/Calls.qml):
//   proximity lock: the screen locks when the phone goes out of range
//     (its Bluetooth connection drops and stays dropped for a while). A
//     disconnect you asked for (the Bluetooth panel, the speaker switch) doesn't count.
//   hotspot: the phone's internet over Bluetooth (its Personal Hotspot),
//     through NetworkManager's Bluetooth connection for it, made on first use.
Singleton {
    id: root

    // the phone: the one chosen in Settings, else the first paired one
    readonly property var phones: (Bluetooth.defaultAdapter?.devices?.values ?? []).filter(d => d.paired && /phone/.test(d.icon ?? ""))
    readonly property var phone: phones.find(d => d.address === Settings.btPhone) ?? phones[0] ?? null
    readonly property bool near: !!phone?.connected

    // ── proximity lock ──
    property var quiet: ({})            // address → until when a disconnect is on purpose
    function onPurpose(address: string): void { const q = Object.assign({}, quiet); q[address] = Date.now() + 15000; quiet = q; }
    property bool away: false           // it left and the grace period is running
    Connections {
        target: root.phone
        function onConnectedChanged() {
            if (root.phone.connected) { root.away = false; graceTimer.stop(); return; }
            if (!Settings.proximityLock || Lock.locked) return;
            if ((root.quiet[root.phone.address] ?? 0) > Date.now()) return;
            root.away = true;
            graceTimer.restart();
        }
    }
    Timer {
        id: graceTimer
        interval: Math.max(5, Settings.proximityGrace) * 1000
        onTriggered: {
            root.away = false;
            if (root.phone && !root.phone.connected && Settings.proximityLock && !Lock.locked) {
                Lock.lock();
                Quickshell.execDetached(["notify-send", "-a", "bead", "-i", "lock", "Locked", (root.phone.name || "Your phone") + " went out of range"]);
            }
        }
    }

    // ── hotspot ──
    property string netState: ""        // NetworkManager's state for the phone's Bluetooth device: connected | disconnected | connecting…
    property string netError: ""
    readonly property bool online: netState === "connected"
    readonly property bool joining: /connecting|prepare|config|ip-/.test(netState) || hot.running
    function refresh(): void { if (phone) netProbe.running = true; }
    Process {
        id: netProbe
        command: ["nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "device"]
        stdout: StdioCollector {
            onStreamFinished: {
                const want = (root.phone?.address ?? "").replace(/:/g, "\\:");
                const line = text.split("\n").find(l => l.startsWith(want + ":bt:"));
                root.netState = line ? line.split(":").slice(-1)[0] : "";
            }
        }
    }
    function hotspot(on: bool): void {
        if (!phone || hot.running) return;
        netError = "";
        hot.command = ["sh", "-c", root.hotScript, "sh", phone.address, phone.name || "Phone", on ? "up" : "down"];
        hot.running = true;
    }
    // the phone's NetworkManager connection (bluetooth, PANU), made the first time
    readonly property string hotScript: 'a=$1; name=$2; c=$(nmcli -t -f UUID,TYPE con show | while IFS=: read -r u t; do [ "$t" = bluetooth ] || continue; [ "$(nmcli -g bluetooth.bdaddr con show "$u")" = "$a" ] && { echo "$u"; break; }; done); '
        + 'if [ "$3" = down ]; then [ -n "$c" ] && nmcli con down "$c"; exit 0; fi; '
        + '[ -n "$c" ] || c=$(nmcli con add type bluetooth bt-type panu bluetooth.bdaddr "$a" con-name "$name hotspot" autoconnect no | sed -n "s/.*(\\(.*\\)).*/\\1/p"); '
        + 'nmcli -w 30 con up "$c" 2>&1 >/dev/null | tail -1'
    Process {
        id: hot
        stdout: StdioCollector { onStreamFinished: { const t = text.trim(); if (t) root.netError = /Personal Hotspot|NAP|refused|not available|failed/i.test(t) ? "Turn on Personal Hotspot on the phone (and keep that screen open), then try again" : t; } }
        onExited: root.refresh()
    }
    Timer { running: root.online || root.joining; interval: 5000; repeat: true; onTriggered: root.refresh() }
    onPhoneChanged: refresh()
    Component.onCompleted: refresh()

    IpcHandler {
        target: "phonebt"
        function status(): string { return JSON.stringify({ phone: root.phone?.name ?? "", near: root.near, away: root.away, hotspot: root.netState, error: root.netError }); }
        function hotspotOn(): void { root.hotspot(true); }
        function hotspotOff(): void { root.hotspot(false); }
    }
}
