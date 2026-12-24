pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import "usb.js" as Usb

// Small events worth a glance, shown as island toasts (Island.qml listens):
// wireless device batteries (charging, low, full), Bluetooth and USB devices
// coming and going, Do Not Disturb, keyboard layout changes. Silent for a few seconds after
// startup, so a restart doesn't announce everything that's already there.
Singleton {
    id: root

    signal toast(string icon, string text, string tone, int ms)

    property bool primed: false
    Timer { interval: 5000; running: true; onTriggered: root.primed = true }
    function say(icon: string, text: string, tone: string, ms: int): void {
        if (primed) toast(icon, text, tone, ms);
    }

    // ── wireless device batteries (UPower: mice, keyboards, headsets…) ──
    // the ones worth showing: not the laptop battery, the mains or UPower's summary
    readonly property list<var> peripherals: UPower.devices.values.filter(d =>
        !d.isLaptopBattery && d.nativePath !== "" && d.type !== UPowerDeviceType.LinePower && d.isPresent)
    readonly property var lowest: peripherals.reduce((a, d) => !a || pct(d) < pct(a) ? d : a, null)
    function charging(d: UPowerDevice): bool {
        return d.state === UPowerDeviceState.Charging || d.state === UPowerDeviceState.PendingCharge;
    }
    function stateText(d: UPowerDevice): string {
        switch (d.state) {
        case UPowerDeviceState.Charging: return "Charging";
        case UPowerDeviceState.FullyCharged: return "Full";
        case UPowerDeviceState.PendingCharge: return "Waiting to charge";
        default: return "On battery";
        }
    }
    // a Material battery glyph for a level (0-100)
    function batteryGlyph(p: int, isCharging: bool): string {
        if (isCharging) return "battery_charging_full";
        if (p <= 10) return "battery_alert";
        if (p >= 95) return "battery_full";
        return "battery_" + Math.max(0, Math.min(6, Math.floor(p / 100 * 7))) + "_bar";
    }
    function pct(d: UPowerDevice): int {
        const p = d.percentage;
        return Math.round(p <= 1 ? p * 100 : p); // 0..1 in recent Quickshell
    }
    function glyphFor(d: UPowerDevice): string {
        switch (d.type) {
        case UPowerDeviceType.Mouse: return "mouse";
        case UPowerDeviceType.Keyboard: return "keyboard";
        case UPowerDeviceType.Headset:
        case UPowerDeviceType.Headphones: return "headphones";
        case UPowerDeviceType.GamingInput: return "sports_esports";
        case UPowerDeviceType.Phone: return "smartphone";
        default: return "battery_full";
        }
    }
    // `qs ipc call devices list`: what's watched, for checking
    IpcHandler {
        target: "devices"
        function list(): string {
            const out = [];
            for (let i = 0; i < batteries.count; i++) {
                const o = batteries.objectAt(i);
                if (o?.watched) out.push(o.name + ": " + root.pct(o.modelData) + "% " + UPowerDeviceState.toString(o.modelData.state));
            }
            for (const d of Bluetooth.devices.values)
                if (d.connected) out.push((d.name || d.deviceName) + ": bluetooth connected" + (d.batteryAvailable ? " " + Math.round(d.battery <= 1 ? d.battery * 100 : d.battery) + "%" : ""));
            return out.join("\n") || "none";
        }
    }
    Instantiator {
        id: batteries
        model: UPower.devices
        delegate: QtObject {
            id: dev
            required property UPowerDevice modelData
            // peripherals only: not the laptop battery, the mains, or UPower's summary device
            readonly property bool watched: !modelData.isLaptopBattery && modelData.nativePath !== ""
                && modelData.type !== UPowerDeviceType.LinePower && modelData.isPresent
            readonly property string name: modelData.model || "Device"
            property int lastPct: -1
            property int lastState: -1

            function check(): void {
                if (!watched) return;
                const p = root.pct(modelData), st = modelData.state;
                if (lastState >= 0 && st !== lastState) {
                    if (st === UPowerDeviceState.Charging) root.say("battery_charging_full", name + " charging  ·  " + p + "%", "success", 1800);
                    else if (st === UPowerDeviceState.FullyCharged) root.say("battery_full", name + " fully charged", "success", 1800);
                }
                // crossing 20 / 10 / 5 % on the way down
                if (lastPct >= 0 && st !== UPowerDeviceState.Charging)
                    for (const t of [5, 10, 20])
                        if (lastPct > t && p <= t) {
                            root.say("battery_alert", name + " battery low  ·  " + p + "%", t <= 10 ? "error" : "warning", 3000);
                            break;
                        }
                lastPct = p;
                lastState = st;
            }
            readonly property Connections watch: Connections {
                target: dev.modelData
                function onPercentageChanged() { dev.check(); }
                function onStateChanged() { dev.check(); }
            }
            Component.onCompleted: check()
        }
    }

    // ── USB devices (services/usb.js): a toast and a soft tone ──
    // events arriving within 400 ms of each other (a dock, a hub, a reset) are one toast
    property var usbBurst: []
    property var usbSeen: ({})   // DEVPATH -> { name, glyph }: udev's "remove" has no name
    function usbHeard(block: string): void {
        const p = Usb.parse(block);
        const e = Usb.event(p, usbSeen);
        if (p.ACTION === "add" && Usb.known(p) && p.DEVPATH) usbSeen[p.DEVPATH] = { name: Usb.nameOf(p), glyph: Usb.glyphOf(p) };
        if (!e || (!Look.v.islandUsb && !Look.v.islandUsbSound)) return;
        usbBurst = usbBurst.concat([e]);
        usbQuiet.restart();
    }
    Timer {
        id: usbQuiet
        interval: 400
        onTriggered: {
            const s = Usb.summary(root.usbBurst);
            root.usbBurst = [];
            if (!s || !root.primed) return;
            console.info("usb:", s.text);
            if (Look.v.islandUsb) root.say(s.glyph, s.text, s.added ? "action" : "loading", 1700);
            // no tone under Do Not Disturb or while a game is fullscreen
            if (Look.v.islandUsbSound && !Notifs.dnd && !(Hyprland.focusedWorkspace?.hasFullscreen ?? false))
                Quickshell.execDetached(["pw-play", Paths.share + "/data/sounds/" + (s.added ? "usb-in.wav" : "usb-out.wav")]);
        }
    }
    // udevadm prints a block per event: a "UDEV  [time] add …" line, then KEY=value
    // lines (the blank line between them never arrives: SplitParser drops empty
    // lines). A block ends at the next one's header, or after a moment of quiet
    property string usbLines: ""
    function usbFlush(): void {
        const b = usbLines;
        usbLines = "";
        if (b) usbHeard(b);
    }
    Timer { id: usbEnd; interval: 80; onTriggered: root.usbFlush() }
    Process {
        id: usbWatch
        running: true
        command: ["setpriv", "--pdeathsig", "TERM", "udevadm", "monitor", "--udev", "--property", "--subsystem-match=usb/usb_device"]
        stdout: SplitParser {
            onRead: line => {
                if (/^UDEV\s/.test(line)) root.usbFlush();
                if (line.trim() !== "") root.usbLines += line + "\n";
                usbEnd.restart();
            }
        }
        onExited: usbAgain.start()
    }
    Timer { id: usbAgain; interval: 5000; onTriggered: usbWatch.running = true }
    // what's plugged in already, so pulling it out says its name
    Process {
        running: true
        command: ["sh", "-c", "for d in /sys/bus/usb/devices/*; do [ -f \"$d/idVendor\" ] && udevadm info -q property \"$d\" && echo; echo '--'; done"]
        stdout: SplitParser {
            splitMarker: "\n--\n"
            onRead: block => {
                const p = Usb.parse(block);
                if (Usb.known(p) && p.DEVPATH) root.usbSeen[p.DEVPATH] = { name: Usb.nameOf(p), glyph: Usb.glyphOf(p) };
            }
        }
    }

    // ── a chime at login ──
    // Once per login, as bead first starts (a mark in $XDG_RUNTIME_DIR, gone at
    // logout), so restarting bead stays quiet. PipeWire can start after bead
    // does, so pw-play gets a few tries before giving up.
    Process {
        running: Look.v.bootSound
        command: ["sh", "-c", 'm="${XDG_RUNTIME_DIR:-/tmp}/bead/chimed"; [ -e "$m" ] && exit; mkdir -p "${m%/*}" && : >"$m"; for i in 1 2 3 4 5 6 7 8 9 10; do pw-play "$1" && exit; sleep 0.5; done', "sh", Paths.share + "/data/sounds/boot.wav"]
    }

    // ── Bluetooth devices ──
    function btGlyph(icon: string): string {
        if (/audio|head/.test(icon)) return "headphones";
        if (/mouse/.test(icon)) return "mouse";
        if (/keyboard/.test(icon)) return "keyboard";
        if (/phone/.test(icon)) return "smartphone";
        if (/gaming|joystick/.test(icon)) return "sports_esports";
        return "bluetooth";
    }
    Instantiator {
        model: Bluetooth.devices
        delegate: QtObject {
            id: bt
            required property BluetoothDevice modelData
            readonly property Connections watch: Connections {
                target: bt.modelData
                function onConnectedChanged() {
                    const d = bt.modelData;
                    const name = d.name || d.deviceName || "Bluetooth device";
                    if (d.connected) {
                        const batt = d.batteryAvailable ? "  ·  " + Math.round(d.battery <= 1 ? d.battery * 100 : d.battery) + "%" : "";
                        root.say(root.btGlyph(d.icon), name + " connected" + batt, "action", 1800);
                    } else {
                        root.say("bluetooth_disabled", name + " disconnected", "loading", 1500);
                    }
                }
            }
        }
    }

    // ── Do Not Disturb ──
    Connections {
        target: Notifs
        function onDndChanged() {
            root.say(Notifs.dnd ? "do_not_disturb_on" : "notifications", Notifs.dnd ? "Do Not Disturb on" : "Do Not Disturb off", Notifs.dnd ? "warning" : "action", 1400);
        }
    }

    // ── keyboard layout ──
    property string layout: ""
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "activelayout") return;
            const kb = event.data.slice(0, event.data.indexOf(","));
            const name = event.data.slice(event.data.indexOf(",") + 1);
            // virtual keyboards (wtype, e.g. a toast answering Claude in the
            // terminal) come and go with no named layout: Hyprland says "error"
            if (/virtual|wtype|ydotool/i.test(kb) || name === "error") return;
            if (!name || name === root.layout) return;
            const first = root.layout === "";
            root.layout = name;
            if (!first) root.say("keyboard", name, "info", 1400);
        }
    }
}
