#!/usr/bin/env python3
"""bin/bead-root (one password per system update): python3 tests/root_test.py (make test).

Runs the real server and client against each other, as you, with a stand-in
for pacman, so no root is needed."""
import importlib.machinery
import importlib.util
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_loader = importlib.machinery.SourceFileLoader("bead_root", os.path.join(HERE, "..", "bin", "bead-root"))
_spec = importlib.util.spec_from_loader("bead_root", _loader)
br = importlib.util.module_from_spec(_spec)
_loader.exec_module(br)


class Allowed(unittest.TestCase):
    def test_only_pacman(self):
        self.assertTrue(br.allowed(["pacman", "-Syu"]))
        self.assertTrue(br.allowed(["/usr/bin/pacman", "-U", "/tmp/x.pkg.tar.zst"]))
        for bad in ([], ["sh", "-c", "id"], ["/tmp/pacman"], ["pacman\0", "-S"], "pacman", [1], ["pacman", None]):
            self.assertFalse(br.allowed(bad), bad)


class Served(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        os.chmod(self.dir, 0o700)
        self.fake = os.path.join(self.dir, "fake-pacman")
        with open(self.fake, "w") as f:
            f.write('#!/bin/sh\necho "ran: $*"; pwd; echo oops >&2; exit 3\n')
        os.chmod(self.fake, 0o755)
        self.saved = (br.PACMAN, os.geteuid, os.environ.get("PKEXEC_UID"))
        br.PACMAN = self.fake
        os.geteuid = lambda: 0
        os.environ["PKEXEC_UID"] = str(os.getuid())
        self.server = threading.Thread(target=br.serve, args=(self.dir,), daemon=True)
        self.server.start()
        self.sock = os.path.join(self.dir, "sock")
        for _ in range(50):
            if os.path.exists(self.sock):
                break
            time.sleep(0.05)

    def tearDown(self):
        br.PACMAN, os.geteuid, uid = self.saved
        if uid is None:
            os.environ.pop("PKEXEC_UID", None)
        os.unlink(self.sock)     # the server ends when its socket goes
        self.server.join(7)
        self.assertFalse(self.server.is_alive())
        for n in os.listdir(self.dir):
            os.unlink(os.path.join(self.dir, n))
        os.rmdir(self.dir)

    def client(self, *argv, cwd=None):
        env = dict(os.environ, BEAD_ROOT_SOCK=self.sock)
        return subprocess.run([sys.executable, os.path.join(HERE, "..", "bin", "bead-root"), *argv],
                              capture_output=True, text=True, env=env, cwd=cwd, timeout=10)

    def test_runs_pacman_with_your_output_and_code(self):
        p = self.client("pacman", "-S", "--noconfirm", "a b", cwd="/usr")
        self.assertEqual(p.returncode, 3)
        self.assertEqual(p.stdout, "ran: -S --noconfirm a b\n/usr\n")
        self.assertEqual(p.stderr, "oops\n")
        self.assertEqual(stat_mode(self.sock), 0o600)

    def test_many_calls_one_server(self):
        for i in range(3):
            self.assertEqual(self.client("pacman", "-D", str(i)).stdout.splitlines()[0], "ran: -D %d" % i)

    def test_refuses_anything_else(self):
        p = self.client("sh", "-c", "id")
        self.assertEqual(p.returncode, 126)
        self.assertEqual(p.stdout, "")


def stat_mode(path):
    return os.stat(path).st_mode & 0o777


class Folder(unittest.TestCase):
    def test_refuses_a_shared_folder(self):
        d = tempfile.mkdtemp()
        os.chmod(d, 0o755)
        saved = os.geteuid
        os.geteuid = lambda: 0
        os.environ["PKEXEC_UID"] = str(os.getuid())
        try:
            with self.assertRaises(SystemExit):
                br.serve(d)
        finally:
            os.geteuid = saved
            os.rmdir(d)


if __name__ == "__main__":
    unittest.main()
