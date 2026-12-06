.pragma library
// USB devices coming and going, from `udevadm monitor --udev --property
// --subsystem-match=usb/usb_device` (services/Osd.qml runs it): an event per
// blank-line-separated block of KEY=value lines. Hubs and root hubs are
// skipped, and a dock's worth of devices arriving together becomes one toast.
// Plain logic: tests/tst_usb.qml.

// one block of `udevadm monitor --property` output as { KEY: value }
function parse(block) {
    var out = {};
    var lines = String(block).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = /^([A-Z0-9_]+)=(.*)$/.exec(lines[i].trim());
        if (m) out[m[1]] = m[2];
    }
    return out;
}

function hex(s) { return /^[0-9a-fA-F]{4}$/.test(s || ""); }
function tidy(s) { return String(s || "").replace(/_+/g, " ").replace(/\s+/g, " ").trim(); }
// "HP__Inc" -> "HP", "Intel Corp." -> "Intel", "Logitech, Inc." -> "Logitech"
function vendorOf(p) {
    var v = !hex(p.ID_VENDOR) && p.ID_VENDOR ? p.ID_VENDOR : (p.ID_VENDOR_FROM_DATABASE || "");
    v = tidy(v).replace(/[,.]?\s+(Inc|Corp|Corporation|Co|Ltd|Limited|LLC|GmbH|Technology|Technologies|Electronics)\b\.?.*$/i, "");
    return v.replace(/[,.]$/, "").trim();
}

// what to call it: the device's own name, with its maker in front unless the
// name already says it ("Logitech USB Receiver", "PNY USB 3.2.1 FD")
function nameOf(p) {
    var model = !hex(p.ID_MODEL) && p.ID_MODEL ? tidy(p.ID_MODEL) : tidy(p.ID_MODEL_FROM_DATABASE);
    var vendor = vendorOf(p);
    var name = !model ? (vendor ? vendor + " device" : "USB device")
        : vendor && !hex(vendor) && model.toLowerCase().indexOf(vendor.toLowerCase()) < 0 ? vendor + " " + model
        : model;
    return name.length > 34 ? name.slice(0, 33).trim() + "…" : name;
}

// a glyph from its interface classes (":030102:030101:" is a mouse and a keyboard)
function glyphOf(p) {
    var f = String(p.ID_USB_INTERFACES || "");
    if (f.indexOf(":030102") >= 0) return "mouse";
    if (f.indexOf(":030101") >= 0) return "keyboard";
    if (f.indexOf(":01") >= 0) return "headphones";
    if (f.indexOf(":0e") >= 0) return "videocam";
    if (f.indexOf(":08") >= 0) return "hard_drive";
    if (f.indexOf(":07") >= 0) return "print";
    if (f.indexOf(":06") >= 0) return "smartphone";
    if (f.indexOf(":e0") >= 0) return "bluetooth";
    if (f.indexOf(":03") >= 0) return "sports_esports";
    return "usb";
}

// a hub only passes other devices along; a root hub is the controller itself
function isHub(p) {
    var f = String(p.ID_USB_INTERFACES || "");
    return /\/usb\d+$/.test(p.DEVPATH || "") || (f !== "" && f.replace(/:09[0-9a-f]{4}/g, "").replace(/:/g, "") === "");
}

// what has a name: udev's "remove" carries only the path, so a device's name
// and glyph are remembered while it's plugged in ({ DEVPATH: { name, glyph } })
function known(p) { return !!(p.ID_MODEL || p.ID_MODEL_FROM_DATABASE || p.ID_VENDOR || p.ID_VENDOR_FROM_DATABASE); }

// a block as an event: { added, path, name, glyph }, or null for anything not
// worth a toast. SEEN (DEVPATH -> { name, glyph }) names a device that's leaving
function event(p, seen) {
    if (p.DEVTYPE !== "usb_device" || (p.ACTION !== "add" && p.ACTION !== "remove") || isHub(p)) return null;
    var was = seen && p.DEVPATH ? seen[p.DEVPATH] : null;
    if (!known(p) && was) return { added: p.ACTION === "add", path: p.DEVPATH, name: was.name, glyph: was.glyph };
    return { added: p.ACTION === "add", path: p.DEVPATH || "", name: nameOf(p), glyph: glyphOf(p) };
}

// what a burst of events says, as one toast: { added, text, glyph }, or null.
// A device that left and came back inside the burst (a flaky cable, a reset)
// cancels out; several of one kind are counted
function summary(events) {
    var last = {}, order = [];
    for (var i = 0; i < events.length; i++) {
        var e = events[i];
        if (!(e.path in last)) order.push(e.path);
        else if (last[e.path] && last[e.path].added !== e.added) { last[e.path] = null; continue; }
        last[e.path] = e;
    }
    var left = order.map(function (k) { return last[k]; }).filter(function (e) { return !!e; });
    if (!left.length) return null;
    var ins = left.filter(function (e) { return e.added; }), outs = left.filter(function (e) { return !e.added; });
    var many = ins.length && outs.length ? (ins.length >= outs.length ? ins : outs) : (ins.length ? ins : outs);
    var added = many === ins;
    if (many.length === 1)
        return { added: added, text: many[0].name + (added ? " connected" : " disconnected"), glyph: added ? many[0].glyph : "usb_off" };
    return { added: added, text: many.length + " USB devices " + (added ? "connected" : "disconnected"), glyph: added ? "usb" : "usb_off" };
}
