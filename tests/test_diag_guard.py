"""Exercise the initramfs write guard in its read-only mode, with BusyBox."""
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest
import os

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/initramfs-save-diag.sh"


@unittest.skipUnless(shutil.which("busybox"), "requires Linux BusyBox")
class DiagnosticGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.image = root / "test.img"
        self.busybox = shutil.which("busybox")
        bindir = root / "bin"
        bindir.mkdir()
        for name in ("dd", "od", "tr"):
            (bindir / name).symlink_to(self.busybox)
        self.env = dict(os.environ, PATH=str(bindir))
        with self.image.open("wb") as f:
            f.truncate(67108881)
            for offset, data in (
                (11, struct.pack("<H", 512)),
                (32, struct.pack("<I", 131072)),
                (71, b"MRR_ESP    "), (82, b"FAT32   "),
                (67108864, b"STOCKB02!ANDROID!"),
            ):
                f.seek(offset)
                f.write(data)

    def check(self):
        return subprocess.run(
            [self.busybox, "sh", str(SCRIPT), "--check-image", str(self.image)],
            env=self.env, capture_output=True, timeout=10,
        ).returncode

    def test_accepts_matching_identity_without_writing(self):
        before = self.image.stat()
        self.assertEqual(self.check(), 0)
        after = self.image.stat()
        self.assertEqual(before.st_mtime_ns, after.st_mtime_ns)
        self.assertEqual(before.st_size, after.st_size)

    def test_rejects_each_invalid_identity_or_bound(self):
        for offset, size in ((11, 2), (19, 2), (32, 4), (71, 11),
                             (82, 8), (67108864, 9), (67108873, 8)):
            with self.subTest(offset=offset):
                with self.image.open("r+b") as f:
                    f.seek(offset)
                    original = f.read(size)
                    f.seek(offset)
                    f.write(b"X" * size)
                self.assertNotEqual(self.check(), 0)
                with self.image.open("r+b") as f:
                    f.seek(offset)
                    f.write(original)

    def test_rejects_truncated_image(self):
        with self.image.open("r+b") as f:
            f.truncate(512)
        self.assertNotEqual(self.check(), 0)

    def test_rejects_non_fat_original(self):
        self.image.write_bytes(b"\x00" * 1024 + b"\xe2\xe1\xf5\xe0")
        self.assertNotEqual(self.check(), 0)
