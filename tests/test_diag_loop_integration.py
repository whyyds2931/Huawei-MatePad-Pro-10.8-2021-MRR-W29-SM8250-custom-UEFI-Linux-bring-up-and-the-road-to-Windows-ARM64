"""Opt-in Linux root test. All writes target newly created temporary images.

Run: MRR_LOOP_TEST=1 python3 -m unittest discover -s tests -p '*loop*' -v
"""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
MIB = 1024 * 1024


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True)


@unittest.skipUnless(os.environ.get("MRR_LOOP_TEST") == "1" and
                     getattr(os, "geteuid", lambda: -1)() == 0,
                     "requires explicit opt-in and Linux root")
class LoopIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="mrr-loop-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.tool = self.root / "mrr-diag-loop"
        run("gcc", "-Os", "-Wall", "-Wextra", "-Werror",
            str(ROOT / "scripts/diag-loop.c"), "-o", str(self.tool))
        esp = self.root / "esp.img"
        with esp.open("wb") as f:
            f.truncate(64 * MIB)
        run("mkfs.fat", "-F", "32", "-n", "MRR_ESP", str(esp))
        self.image = self.root / "patch.img"
        with self.image.open("w+b") as f, esp.open("rb") as source:
            f.truncate(256 * MIB)
            shutil.copyfileobj(source, f)
            f.seek(64 * MIB)
            f.write(b"STOCKB02!ANDROID!" + b"backup sentinel" * 500)
        self.backing = run("losetup", "-f", "--show", "--sector-size", "4096",
                           str(self.image)).stdout.strip()
        self.addCleanup(lambda: run("losetup", "-d", self.backing))
        self.mountpoint = self.root / "mnt"
        self.mountpoint.mkdir()

    def tail_hash(self):
        h = hashlib.sha256()
        with self.image.open("rb") as f:
            f.seek(64 * MIB)
            while chunk := f.read(MIB):
                h.update(chunk)
        return h.hexdigest()

    def test_4k_backing_mount_and_writes_stay_inside_esp(self):
        # Reproduce the actual tablet failure before testing the fix.
        direct = run("mount", "-t", "vfat", self.backing,
                     str(self.mountpoint), check=False)
        if direct.returncode == 0:
            run("umount", str(self.mountpoint))
        self.assertNotEqual(direct.returncode, 0)
        before = self.tail_hash()
        view = run(str(self.tool), self.backing).stdout.strip()
        self.addCleanup(lambda: run("losetup", "-d", view))
        self.assertEqual(run("blockdev", "--getss", view).stdout.strip(), "512")
        self.assertEqual(run("blockdev", "--getsize64", view).stdout.strip(),
                         str(64 * MIB))
        run("mount", "-t", "vfat", "-o", "nodev,nosuid,noexec", view,
            str(self.mountpoint))
        try:
            payload = b"diagnostic test\n" * 70000
            (self.mountpoint / "linux-diagnostic.txt").write_bytes(payload)
            run("sync")
        finally:
            run("umount", str(self.mountpoint))
        # No access at or beyond the original boot backup boundary.
        fd = os.open(view, os.O_RDONLY)
        try:
            self.assertEqual(os.pread(fd, 512, 64 * MIB), b"")
        finally:
            os.close(fd)
        self.assertEqual(before, self.tail_hash())
        extracted = self.root / "readback.txt"
        run("mcopy", "-i", str(self.image), "::/linux-diagnostic.txt", str(extracted))
        self.assertEqual(extracted.read_bytes(), payload)

    def test_refuses_regular_file(self):
        self.assertNotEqual(run(str(self.tool), str(self.image), check=False).returncode, 0)

    def test_refuses_invalid_marker(self):
        fd = os.open(self.backing, os.O_RDWR)
        try:
            os.pwrite(fd, b"INVALID!!", 64 * MIB)
            os.fsync(fd)
        finally:
            os.close(fd)
        self.assertNotEqual(run(str(self.tool), self.backing, check=False).returncode, 0)
