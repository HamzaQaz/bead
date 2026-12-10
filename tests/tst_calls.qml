import QtQuick
import QtTest
import "../services/calls.js" as C

// Bluetooth phone calls (services/calls.js): PipeWire's telephony objects read
// from busctl, which call is ringing or on, and how it's shown.
TestCase {
    name: "Calls"

    readonly property string sample: JSON.stringify({ type: "a{oa{sa{sv}}}", data: [{
        "/org/pipewire/Telephony/ag0": { "org.pipewire.Telephony.AudioGateway1": { Address: { type: "s", data: "C4:5B:AC:07:62:B7" } } },
        "/org/pipewire/Telephony/ag0/call1": { "org.pipewire.Telephony.Call1": {
            State: { type: "s", data: "incoming" }, LineIdentification: { type: "s", data: "+15551234" }, Name: { type: "s", data: "" } } },
        "/org/pipewire/Telephony/ag0/call0": { "org.pipewire.Telephony.Call1": {
            State: { type: "s", data: "active" }, LineIdentification: { type: "s", data: "+15550000" }, Name: { type: "s", data: "Mum" } } }
    }] })

    function test_reads_gateways_and_calls() {
        const r = C.parse(sample);
        compare(r.gateways.length, 1);
        compare(r.gateways[0].address, "C4:5B:AC:07:62:B7");
        compare(r.calls.length, 2);
        compare(r.calls[0].path, "/org/pipewire/Telephony/ag0/call0");
        compare(r.calls[0].address, "C4:5B:AC:07:62:B7");
        compare(r.calls[1].number, "+15551234");
    }
    function test_nothing_or_garbage_is_no_calls() {
        compare(C.parse('{"type":"a{oa{sa{sv}}}","data":[{}]}'), { gateways: [], calls: [] });
        compare(C.parse("Failed to connect"), { gateways: [], calls: [] });
    }
    function test_ringing_and_current() {
        const r = C.parse(sample);
        compare(C.ringing(r.calls).number, "+15551234");
        compare(C.current(r.calls).name, "Mum");
        compare(C.current([{ state: "dialing" }, { state: "held" }]).state, "dialing");
        compare(C.current([{ state: "held" }, { state: "active", name: "x" }]).name, "x");
        compare(C.ringing([{ state: "active" }]), null);
        compare(C.current([{ state: "disconnected" }]), null);
    }
    function test_who_and_how_long() {
        compare(C.who({ name: "Mum", number: "1" }), "Mum");
        compare(C.who({ name: "", number: "+1555" }), "+1555");
        compare(C.who({ name: "", number: "" }), "Unknown number");
        compare(C.duration(0), "0:00");
        compare(C.duration(65000), "1:05");
        compare(C.duration(3725000), "1:02:05");
        compare(C.stateText({ state: "dialing" }), "Calling…");
    }
    function test_phone_audio_node() {
        compare(C.inputNode("C4:5B:AC:07:62:B7"), "bluez_input.C4_5B_AC_07_62_B7");
        verify(C.isPhone("phone"));
        verify(!C.isPhone("audio-headset"));
    }
}
