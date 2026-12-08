import importlib.util
from pathlib import Path
import re
import struct
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("pack_patch", ROOT / "scripts/pack_patch.py")
pack_patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pack_patch)


class PatchImageTests(unittest.TestCase):
    def make_stock(self, path):
        with path.open("wb") as stream:
            stream.truncate(pack_patch.STOCK_BYTES)
            stream.write(b"ANDROID!")
            stream.seek(24 * pack_patch.MIB + 1024)
            stream.write(b"tail data must survive rollback")
            stream.seek(25 * pack_patch.MIB)
            stream.write(b"AVB0")
            stream.seek(-64, 2)
            stream.write(struct.pack(">4sIIQQQ", b"AVBf", 1, 0,
                                     25 * pack_patch.MIB, 25 * pack_patch.MIB, 1024))

    def test_full_backup_roundtrip_including_footer_and_old_cutoff(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            stock, esp, image = (root / x for x in ("stock.img", "esp.img", "patch.img"))
            self.make_stock(stock)
            with esp.open("wb") as stream:
                stream.truncate(pack_patch.ESP_BYTES)
            pack_patch.pack(esp, stock, image)
            with stock.open("rb") as a, image.open("rb") as b:
                b.seek(pack_patch.STOCK_OFFSET)
                self.assertEqual(b.read(len(pack_patch.MARKER)), pack_patch.MARKER)
                self.assertEqual(pack_patch.digest_region(a, pack_patch.STOCK_BYTES),
                                 pack_patch.digest_region(b, pack_patch.STOCK_BYTES))
            self.assertEqual(image.stat().st_size, pack_patch.PATCH_BYTES)

    def test_rejects_old_truncated_backup(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "stock.img"
            with path.open("wb") as stream:
                stream.truncate(24 * pack_patch.MIB)
            with self.assertRaisesRegex(ValueError, "complete 96 MiB"):
                pack_patch.validate_stock(path)

    def test_rejects_footer_pointing_outside_partition(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "stock.img"
            self.make_stock(path)
            with path.open("r+b") as stream:
                stream.seek(-44, 2)
                stream.write(struct.pack(">Q", pack_patch.STOCK_BYTES))
            with self.assertRaisesRegex(ValueError, "outside"):
                pack_patch.validate_stock(path)

    def test_c_driver_layout_agrees_with_packer_and_has_no_overlap(self):
        source = (ROOT / "edk2-src/AutoReturnDxe.c").read_text(encoding="utf-8")
        for macro, value in (
            ("STOCK_IMAGE_BYTES", pack_patch.STOCK_BYTES),
            ("STOCK_OFFSET", pack_patch.STOCK_OFFSET),
            ("FB_DUMP_OFFSET", pack_patch.FB_OFFSET),
            ("DIAG_OFFSET", pack_patch.DIAG_OFFSET),
        ):
            matched = re.search(r"#define AUTO_RETURN_" + macro + r"\s+(0x[0-9a-fA-F]+)", source)
            self.assertIsNotNone(matched)
            self.assertEqual(int(matched.group(1), 16), value)
        self.assertLess(pack_patch.STOCK_OFFSET + len(pack_patch.MARKER) + pack_patch.STOCK_BYTES,
                        pack_patch.FB_OFFSET)
        self.assertLess(pack_patch.FB_OFFSET + 4096 + 1600 * 2560 * 4, pack_patch.DIAG_OFFSET)


if __name__ == "__main__":
    unittest.main()
