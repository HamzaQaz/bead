#!/usr/bin/env python3
"""The pure parts of bin/bead-btphone (contacts and texts over Bluetooth): python3 tests/btphone_test.py (make test)."""
import importlib.machinery
import importlib.util
import os
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_loader = importlib.machinery.SourceFileLoader("bead_btphone", os.path.join(HERE, "..", "bin", "bead-btphone"))
_spec = importlib.util.spec_from_loader("bead_btphone", _loader)
bp = importlib.util.module_from_spec(_spec)
_loader.exec_module(bp)

CARDS = (
    "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Ada Lovelace\r\nN:Lovelace;Ada;;;\r\nTEL;TYPE=CELL:+44 7700 900123\r\nTEL;TYPE=HOME:020 7946 0000\r\nEND:VCARD\r\n"
    "BEGIN:VCARD\r\nVERSION:3.0\r\nN:Babbage;Charles;;;\r\nTEL:+15550001\r\nEND:VCARD\r\n"
    "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:No Number\r\nEND:VCARD\r\n"
    "BEGIN:VCARD\r\nVERSION:2.1\r\nFN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Ren=C3=A9e\r\nTEL:123 4567\r\nEND:VCARD\r\n"
    "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Folded\r\n  Name\r\nTEL:5\r\nEND:VCARD\r\n"
)


class Contacts(unittest.TestCase):
    def test_names_and_numbers(self):
        c = bp.parse_vcards(CARDS)
        self.assertEqual([x["name"] for x in c], ["Ada Lovelace", "Charles Babbage", "Folded Name", "Renée"])
        self.assertEqual(c[0]["numbers"], ["+44 7700 900123", "020 7946 0000"])

    def test_nothing(self):
        self.assertEqual(bp.parse_vcards(""), [])

    def test_matching_numbers(self):
        self.assertEqual(bp.digits("+44 7700 900123"), bp.digits("07700900123"))
        self.assertEqual(bp.digits("12"), "12")


class Messages(unittest.TestCase):
    def test_time(self):
        self.assertEqual(bp.map_time("20261209T193512"), int(time.mktime((2026, 12, 9, 19, 35, 12, 0, 0, -1))))
        self.assertEqual(bp.map_time("garbage"), 0)

    def test_a_message_to_send(self):
        b = bp.bmessage("+44 (7700) 900-123", "hi\nthere")
        self.assertIn("TEL:+447700900123\r\n", b)
        msg = "BEGIN:MSG\r\nhi\r\nthere\r\nEND:MSG\r\n"
        self.assertIn("LENGTH:%d\r\n%s" % (len(msg.encode()), msg), b)
        self.assertTrue(b.startswith("BEGIN:BMSG\r\n") and b.endswith("END:BMSG\r\n"))
        self.assertNotIn("\n", b.replace("\r\n", ""))

    def test_an_originator_card_comes_before_the_envelope(self):
        b = bp.bmessage("+1555", "hi")
        card = "BEGIN:VCARD\r\nVERSION:2.1\r\nN:\r\nTEL:+1555\r\nEND:VCARD\r\n"
        self.assertIn("FOLDER:telecom/msg/outbox\r\n" + card + "BEGIN:BENV\r\n" + card + "BEGIN:BBODY", b)

    def test_a_text_cant_end_the_message_early(self):
        b = bp.bmessage("+1555", "a\nEND:MSG\nend:bbody")
        self.assertIn("\r\n END:MSG\r\n end:bbody\r\nEND:MSG\r\n", b)
        self.assertEqual(b.count("\r\nEND:MSG\r\n"), 1)

    def test_length_counts_bytes(self):
        b = bp.bmessage("1", "é")
        self.assertIn("LENGTH:%d\r\n" % len("BEGIN:MSG\r\né\r\nEND:MSG\r\n".encode()), b)

    def test_why_it_failed(self):
        self.assertEqual(bp.why("OBEX Connect failed with 0x43")[0], "denied")
        self.assertEqual(bp.why("OBEX Connect failed with 0x41")[0], "denied")
        self.assertEqual(bp.why("Host is down")[0], "unreachable")
        self.assertEqual(bp.why("weird")[0], "failed")


if __name__ == "__main__":
    unittest.main()
