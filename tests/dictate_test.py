#!/usr/bin/env python3
"""bin/bead-dictate's typing (python3 tests/dictate_test.py, make test): which
tool types what, with the commands recorded instead of run."""
import importlib.machinery
import importlib.util
import os
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_loader = importlib.machinery.SourceFileLoader("bead_dictate", os.path.join(HERE, "..", "bin", "bead-dictate"))
_spec = importlib.util.spec_from_loader("bead_dictate", _loader)
bd = importlib.util.module_from_spec(_spec)
_loader.exec_module(bd)


class Typing(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.real = bd.subprocess.run
        bd.subprocess.run = lambda cmd, **kw: self.calls.append(cmd)

    def tearDown(self):
        bd.subprocess.run = self.real

    def test_runs_split_what_a_us_keyboard_has_no_key_for(self):
        self.assertEqual(bd.runs("café, ok"), [(True, "caf"), (False, "é"), (True, ", ok")])
        self.assertEqual(bd.runs("It's \"ok\" (1+2=3) #tag @me"), [(True, "It's \"ok\" (1+2=3) #tag @me")])
        self.assertEqual(bd.runs(""), [])

    def test_ydotool_types_and_backspaces(self):
        t = bd.Typer(ydotool=True)
        t.to("hello wor")
        t.to("hello world.")
        t.to("hello there")
        self.assertEqual(self.calls, [
            ["ydotool", "type", "-d", "2", "-H", "2", "--", "hello wor"],
            ["ydotool", "type", "-d", "2", "-H", "2", "--", "ld."],
            ["ydotool", "key", "-d", "2"] + ["14:1", "14:0"] * 6,
            ["ydotool", "type", "-d", "2", "-H", "2", "--", "there"],
        ])
        self.assertEqual(t.typed, "hello there")

    def test_ydotool_hands_wtype_the_rest(self):
        bd.Typer(ydotool=True).to("naïve 👍")
        self.assertEqual(self.calls, [
            ["ydotool", "type", "-d", "2", "-H", "2", "--", "na"],
            ["wtype", "--", "ï"],
            ["ydotool", "type", "-d", "2", "-H", "2", "--", "ve "],
            ["wtype", "--", "👍"],
        ])

    def test_wtype_without_ydotool(self):
        t = bd.Typer(ydotool=False)
        t.to("abc")
        t.to("ab")
        self.assertEqual(self.calls, [["wtype", "--", "abc"], ["wtype", "-k", "BackSpace"]])

    def test_no_socket_means_wtype(self):
        os.environ["YDOTOOL_SOCKET"] = "/nonexistent/bead-ydotool.sock"
        try:
            t = bd.Typer()
            t.to("x")
        finally:
            del os.environ["YDOTOOL_SOCKET"]
        self.assertFalse(t.ydotool)
        self.assertEqual(self.calls, [["wtype", "--", "x"]])


class Commands(unittest.TestCase):
    """the helper run for real, with a pw-record that records silence"""
    def run_helper(self, stdin: bytes):
        import subprocess, tempfile
        d = tempfile.mkdtemp()
        fake = os.path.join(d, "pw-record")
        with open(fake, "w") as f:
            f.write("#!/bin/sh\nexec cat /dev/zero\n")  # silence, until it's stopped
        os.chmod(fake, 0o755)
        model = os.path.join(d, "model.bin")
        open(model, "w").close()
        env = dict(os.environ, PATH=d + ":" + os.environ["PATH"], BEAD_DICTATE_DRY="1")
        return subprocess.run([os.path.join(HERE, "..", "bin", "bead-dictate"), "--live", "--partials",
                               "--server", "http://127.0.0.1:9", "--model", model],
                              input=stdin, env=env, capture_output=True, timeout=10)

    def test_a_tap_before_it_has_started_still_stops(self):
        # a quick tap writes "free" while the helper is still starting up; it
        # killed the command reader, so the second tap's "stop" went unheard
        # and the island said "listening" until bead restarted
        r = self.run_helper(b"free\nstop\n")
        self.assertEqual(r.returncode, 0, r.stderr.decode())
        self.assertNotIn(b"Traceback", r.stderr)


if __name__ == "__main__":
    unittest.main()
