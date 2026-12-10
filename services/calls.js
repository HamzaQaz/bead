.pragma library
// Phone calls over Bluetooth (services/Calls.qml): PipeWire's telephony service
// (org.pipewire.Telephony, from WirePlumber) is the hands-free kit; a phone
// connected to this computer is an AudioGateway1, each call a Call1 under it.
// Pure: tests/tst_calls.qml.

var CALL = "org.pipewire.Telephony.Call1";
var AG = "org.pipewire.Telephony.AudioGateway1";

function _val(p) { return p && typeof p === "object" && "data" in p ? p.data : p; }

// `busctl --user --json=short call org.pipewire.Telephony /org/pipewire/Telephony
//  org.freedesktop.DBus.ObjectManager GetManagedObjects` → { gateways, calls }
function parse(text) {
    var out = { gateways: [], calls: [] };
    var j; try { j = JSON.parse(text); } catch (e) { return out; }
    var objs = (j && j.data && j.data[0]) || {};
    Object.keys(objs).sort().forEach(function (path) {
        var ifs = objs[path] || {};
        if (ifs[AG]) out.gateways.push({ path: path, address: String(_val(ifs[AG].Address) || "") });
        if (ifs[CALL]) {
            var c = ifs[CALL];
            out.calls.push({
                path: path,
                gateway: path.replace(/\/[^/]*$/, ""),
                state: String(_val(c.State) || ""),
                number: String(_val(c.LineIdentification) || ""),
                name: String(_val(c.Name) || "")
            });
        }
    });
    out.calls.forEach(function (c) {
        var g = out.gateways.filter(function (x) { return x.path === c.gateway; })[0];
        c.address = g ? g.address : "";
    });
    return out;
}

function isRinging(c) { return c.state === "incoming" || c.state === "waiting"; }
function isOn(c) { return c.state === "active" || c.state === "dialing" || c.state === "alerting" || c.state === "held"; }
function ringing(calls) { return (calls || []).filter(isRinging)[0] || null; }
function current(calls) {
    var on = (calls || []).filter(isOn);
    return on.filter(function (c) { return c.state === "active"; })[0] || on[0] || null;
}
// who's calling: their name, else the number, else unknown
function who(c) { return !c ? "" : c.name || c.number || "Unknown number"; }
function stateText(c) {
    return !c ? "" : ({ dialing: "Calling…", alerting: "Ringing…", held: "On hold", incoming: "Incoming call", waiting: "Call waiting" })[c.state] || "";
}
function duration(ms) {
    var s = Math.max(0, Math.floor(ms / 1000));
    var m = Math.floor(s / 60);
    return (m >= 60 ? Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0") : String(m)) + ":" + String(s % 60).padStart(2, "0");
}

// PipeWire's node for a phone's audio coming in: bluez_input.C4_5B_…
function inputNode(address) { return "bluez_input." + String(address).replace(/:/g, "_"); }
function isPhone(icon) { return /phone/.test(String(icon || "")); }
