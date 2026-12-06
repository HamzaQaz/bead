#!/usr/bin/env python3
"""bin/bead-models and data/speech-models.json: python3 tests/models_test.py (make test)."""
import hashlib
import importlib.machinery
import importlib.util
import io
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_loader = importlib.machinery.SourceFileLoader("bead_models", os.path.join(HERE, "..", "bin", "bead-models"))
_spec = importlib.util.spec_from_loader("bead_models", _loader)
bm = importlib.util.module_from_spec(_spec)
_loader.exec_module(bm)

REG = os.path.join(HERE, "..", "data", "speech-models.json")


def model(data, **kw):
    m = dict(id="x", name="X", engine="whisper", file="x.bin", url="https://example.invalid/x.bin",
             bytes=len(data), sha256=hashlib.sha256(data).hexdigest(), lang="en", note="")
    m.update(kw)
    return m


def serving(data):
    """An opener that serves DATA, the way urlopen would."""
    def opener(url, timeout=None):
        return io.BytesIO(data)
    return opener


class TheList(unittest.TestCase):
    def test_the_shipped_list_is_sound(self):
        self.assertEqual(bm.problems(bm.load(REG)), [])

    def test_it_offers_some_recommended_ones(self):
        self.assertGreaterEqual(sum(1 for m in bm.load(REG)["models"] if m.get("recommended")), 2)

    def test_the_default_is_the_model_strand_installs(self):
        reg = bm.load(REG)
        self.assertEqual(bm.find(reg, reg["default"])["file"], "ggml-base.en.bin")

    def test_a_file_with_a_path_in_it_is_refused(self):
        reg = {"default": "x", "models": [model(b"a", file="../../.bashrc")]}
        self.assertIn("x: file must be a plain name", bm.problems(reg))

    def test_plain_http_is_refused(self):
        reg = {"default": "x", "models": [model(b"a", url="http://example.invalid/x")]}
        self.assertIn("x: url isn't https", bm.problems(reg))

    def test_listing_says_which_are_downloaded(self):
        with tempfile.TemporaryDirectory() as d:
            open(os.path.join(d, "x.bin"), "w").close()
            reg = {"default": "x", "models": [model(b"a"), model(b"b", id="y", file="y.bin")]}
            self.assertEqual([m["present"] for m in bm.listing(reg, d)["models"]], [True, False])


class Fetching(unittest.TestCase):
    def test_a_good_download_lands_under_its_name(self):
        with tempfile.TemporaryDirectory() as d:
            got = bm.fetch(model(b"speech" * 1000), d, serving(b"speech" * 1000), report=lambda **k: None)
            self.assertEqual(open(got, "rb").read(), b"speech" * 1000)
            self.assertEqual(os.listdir(d), ["x.bin"])

    def test_a_bad_checksum_leaves_nothing_behind(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError):
                bm.fetch(model(b"speech"), d, serving(b"tampered"), report=lambda **k: None)
            self.assertEqual(os.listdir(d), [])

    def test_a_short_download_leaves_nothing_behind(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(ValueError):
                bm.fetch(model(b"speech"), d, serving(b"spe"), report=lambda **k: None)
            self.assertEqual(os.listdir(d), [])

    def test_it_reports_progress_up_to_one(self):
        seen = []
        with tempfile.TemporaryDirectory() as d:
            bm.fetch(model(b"z" * (3 << 20)), d, serving(b"z" * (3 << 20)), report=lambda **k: seen.append(k["progress"]))
        self.assertEqual(seen[-1], 1)
        self.assertEqual(seen, sorted(seen))


if __name__ == "__main__":
    unittest.main()
