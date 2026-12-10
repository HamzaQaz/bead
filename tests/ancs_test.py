#!/usr/bin/env python3
"""The pure parts of bin/bead-ancs (Apple's notification protocol): python3 tests/ancs_test.py (make test)."""
import importlib.machinery
import importlib.util
import os
import struct
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_loader = importlib.machinery.SourceFileLoader("bead_ancs", os.path.join(HERE, "..", "bin", "bead-ancs"))
_spec = importlib.util.spec_from_loader("bead_ancs", _loader)
ba = importlib.util.module_from_spec(_spec)
_loader.exec_module(ba)


def attr(a, text):
    b = text.encode()
    return bytes([a]) + struct.pack("<H", len(b)) + b


def notif_response(uid, app="com.apple.MobileSMS", title="Mum", sub="", msg="Dinner?", pos="", neg="Clear"):
    return (bytes([0]) + struct.pack("<I", uid) + attr(0, app) + attr(1, title) + attr(2, sub)
            + attr(3, msg) + attr(6, pos) + attr(7, neg))


class Source(unittest.TestCase):
    def test_an_event_is_read(self):
        n = ba.parse_source(bytes([0, ba.F_NEGATIVE | ba.F_IMPORTANT, 4, 1]) + struct.pack("<I", 77))
        self.assertEqual(n, {"event": 0, "flags": 18, "category": "social", "cat": 4, "uid": 77})

    def test_short_is_nothing(self):
        self.assertIsNone(ba.parse_source(b"\0\0"))

    def test_unknown_category_is_other(self):
        self.assertEqual(ba.parse_source(bytes([0, 0, 99, 1, 0, 0, 0, 0]))["category"], "other")


class Requests(unittest.TestCase):
    def test_asking_for_a_notification(self):
        q = ba.ask_notification(5)
        self.assertEqual(q[:5], b"\0\x05\0\0\0")
        # app id (no length), title 64, subtitle 64, message 400, then the two labels
        self.assertEqual(q[5:], bytes([0, 1, 64, 0, 2, 64, 0, 3]) + struct.pack("<H", 400) + bytes([6, 7]))

    def test_asking_for_an_app(self):
        self.assertEqual(ba.ask_app("com.x"), b"\x01com.x\0\0")

    def test_actions(self):
        self.assertEqual(ba.perform(9, True), b"\x02\x09\0\0\0\0")
        self.assertEqual(ba.perform(9, False), b"\x02\x09\0\0\0\x01")


class Responses(unittest.TestCase):
    def test_a_whole_notification(self):
        r, used = ba.parse_response(bytearray(notif_response(3)))
        self.assertEqual(r["kind"], "notification")
        self.assertEqual(r["uid"], 3)
        self.assertEqual(r["attrs"][ba.A_TITLE], "Mum")
        self.assertEqual(r["attrs"][ba.A_NEGATIVE], "Clear")
        self.assertEqual(used, len(notif_response(3)))

    def test_it_waits_for_the_rest(self):
        whole = notif_response(3)
        for cut in (1, 4, 9, len(whole) - 1):
            self.assertEqual(ba.parse_response(bytearray(whole[:cut])), (None, 0), cut)

    def test_two_back_to_back(self):
        buf = bytearray(notif_response(1) + notif_response(2, title="Bob"))
        r, used = ba.parse_response(buf)
        del buf[:used]
        r2, _ = ba.parse_response(buf)
        self.assertEqual((r["uid"], r2["uid"], r2["attrs"][ba.A_TITLE]), (1, 2, "Bob"))

    def test_an_app_name(self):
        r, _ = ba.parse_response(bytearray(b"\x01com.apple.MobileSMS\0" + attr(0, "Messages")))
        self.assertEqual((r["kind"], r["app"], r["attrs"][0]), ("app", "com.apple.MobileSMS", "Messages"))

    def test_broken_utf8_is_still_text(self):
        r, _ = ba.parse_response(bytearray(bytes([0]) + struct.pack("<I", 1) + bytes([0, 1, 0, 0xff]) + attr(1, "") + attr(2, "") + attr(3, "") + attr(6, "") + attr(7, "")))
        self.assertEqual(r["attrs"][0], "�")


class Shown(unittest.TestCase):
    def n(self, flags=0, cat=4, event=0):
        return {"event": event, "flags": flags, "cat": cat, "category": "social", "uid": 1}

    def test_title_body_and_actions(self):
        attrs = {0: "com.apple.MobileSMS", 1: "Mum", 2: "", 3: "Dinner <now>?", 6: "", 7: "Clear"}
        app, summary, body, actions = ba.shown(self.n(ba.F_NEGATIVE), attrs, "Messages")
        self.assertEqual((app, summary, body, actions), ("Messages", "Mum", "Dinner &lt;now&gt;?", ["negative", "Clear"]))

    def test_no_title_uses_the_app(self):
        self.assertEqual(ba.shown(self.n(), {0: "com.x", 3: "hi"}, None)[:2], ("com.x", "com.x"))

    def test_which_are_shown(self):
        self.assertTrue(ba.wanted(self.n(), False))
        self.assertFalse(ba.wanted(self.n(ba.F_PRE_EXISTING), False), "the replay on connect")
        self.assertFalse(ba.wanted(self.n(cat=ba.CAT_INCOMING_CALL), True), "the call card has it")
        self.assertTrue(ba.wanted(self.n(cat=ba.CAT_INCOMING_CALL), False))
        self.assertTrue(ba.wanted(self.n(event=ba.MODIFIED), False))
        self.assertFalse(ba.wanted(self.n(event=ba.REMOVED), False))


if __name__ == "__main__":
    unittest.main()
