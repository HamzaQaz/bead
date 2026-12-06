import QtQuick
import QtTest
import "../services/usb.js" as Usb

// USB devices coming and going (services/usb.js): naming them from udev's
// properties, skipping hubs, and turning a burst into one toast.
TestCase {
    name: "Usb"

    function dev(action, extra) {
        return Object.assign({ ACTION: action, DEVTYPE: "usb_device", DEVPATH: "/devices/pci0000:00/usb1/1-3" }, extra);
    }
    function ev(action, path, name) { return { added: action === "add", path: path, name: name, glyph: "usb" }; }

    // ── reading udevadm ──
    function test_a_block_becomes_its_properties() {
        const p = Usb.parse("UDEV  [123.4] add /devices/x (usb)\nACTION=add\nID_MODEL=USB_Receiver\nSEQNUM=7\n");
        compare(p.ACTION, "add");
        compare(p.ID_MODEL, "USB_Receiver");
        compare(p.SEQNUM, "7");
    }

    // ── names ──
    function test_the_maker_goes_in_front() { compare(Usb.nameOf({ ID_VENDOR: "Logitech", ID_MODEL: "USB_Receiver" }), "Logitech USB Receiver"); }
    function test_not_twice() { compare(Usb.nameOf({ ID_VENDOR: "Logitech", ID_MODEL: "Logitech_G502" }), "Logitech G502"); }
    function test_company_suffixes_go() { compare(Usb.nameOf({ ID_VENDOR: "HP__Inc", ID_MODEL: "HyperX_Cloud" }), "HP HyperX Cloud"); }
    function test_a_hex_id_falls_back_to_the_database() {
        compare(Usb.nameOf({ ID_VENDOR: "8087", ID_MODEL: "0032", ID_VENDOR_FROM_DATABASE: "Intel Corp.", ID_MODEL_FROM_DATABASE: "AX210 Bluetooth" }), "Intel AX210 Bluetooth");
    }
    function test_its_own_name_beats_the_chip_in_the_database() {
        compare(Usb.nameOf({ ID_VENDOR: "Maxone", ID_MODEL: "Maxone_USB_3.0", ID_MODEL_FROM_DATABASE: "JMS578 SATA 6Gb/s" }), "Maxone USB 3.0");
    }
    function test_nothing_known_is_a_usb_device() { compare(Usb.nameOf({}), "USB device"); }
    function test_a_long_name_is_cut() { verify(Usb.nameOf({ ID_MODEL: "A_very_long_product_name_that_goes_on_and_on_forever" }).length <= 34); }

    // ── glyphs ──
    function test_a_mouse_is_a_mouse() { compare(Usb.glyphOf({ ID_USB_INTERFACES: ":030102:030101:030000:" }), "mouse"); }
    function test_a_keyboard_is_a_keyboard() { compare(Usb.glyphOf({ ID_USB_INTERFACES: ":030101:030000:" }), "keyboard"); }
    function test_a_headset_is_headphones() { compare(Usb.glyphOf({ ID_USB_INTERFACES: ":010100:010200:030000:" }), "headphones"); }
    function test_a_stick_is_a_drive() { compare(Usb.glyphOf({ ID_USB_INTERFACES: ":080650:" }), "hard_drive"); }

    // ── which count ──
    function test_a_device_counts() { compare(Usb.event(dev("add", { ID_MODEL: "PNY_Stick", ID_USB_INTERFACES: ":080650:" })).name, "PNY Stick"); }
    function test_a_hub_does_not() { compare(Usb.event(dev("add", { ID_USB_INTERFACES: ":090001:090002:" })), null); }
    function test_a_root_hub_does_not() { compare(Usb.event(dev("add", { DEVPATH: "/devices/pci0000:00/usb3", ID_USB_INTERFACES: ":090000:" })), null); }
    function test_an_interface_does_not() { compare(Usb.event(dev("add", { DEVTYPE: "usb_interface" })), null); }
    function test_a_bind_does_not() { compare(Usb.event(dev("bind", {})), null); }
    function test_a_removal_is_named_from_when_it_arrived() {
        const seen = { "/devices/pci0000:00/usb1/1-3": { name: "Logitech USB Receiver", glyph: "mouse" } };
        compare(Usb.event(dev("remove", {}), seen).name, "Logitech USB Receiver");
    }
    function test_a_removal_nobody_saw_arrive_is_a_usb_device() { compare(Usb.event(dev("remove", {}), {}).name, "USB device"); }
    function test_a_removal_counts() { verify(!Usb.event(dev("remove", { ID_MODEL: "PNY_Stick" })).added); }

    // ── a burst, as one toast ──
    function test_one_device_by_name() {
        compare(Usb.summary([ev("add", "a", "PNY Stick")]).text, "PNY Stick connected");
        compare(Usb.summary([ev("remove", "a", "PNY Stick")]).text, "PNY Stick disconnected");
    }
    function test_unplugged_says_so_with_its_glyph() { compare(Usb.summary([ev("remove", "a", "PNY Stick")]).glyph, "usb_off"); }
    function test_a_dock_is_counted() {
        compare(Usb.summary([ev("add", "a", "A"), ev("add", "b", "B"), ev("add", "c", "C")]).text, "3 USB devices connected");
    }
    function test_out_and_back_in_cancels_out() { compare(Usb.summary([ev("remove", "a", "A"), ev("add", "a", "A")]), null); }
    function test_the_same_add_twice_is_one() { compare(Usb.summary([ev("add", "a", "A"), ev("add", "a", "A")]).text, "A connected"); }
    function test_nothing_is_nothing() { compare(Usb.summary([]), null); }
}
