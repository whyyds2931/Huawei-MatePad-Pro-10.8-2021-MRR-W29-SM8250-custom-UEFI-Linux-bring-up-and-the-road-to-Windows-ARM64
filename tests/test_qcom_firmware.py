"""Regression checks for refusing incomplete or inconsistent stock GPU bundles."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'scripts'))
from validate_qcom_firmware import validate


class FirmwareValidation(unittest.TestCase):
    def setUp(self):
        source = ROOT/'out/firmware-source/gpu-stock'
        if not (source/'a650_zap.mdt').exists():
            self.skipTest('local stock firmware fixture not extracted')
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.work = Path(self.tmp.name)
        for p in source.glob('a650_zap.*'):
            shutil.copyfile(p,self.work/p.name)

    def check(self):
        return validate(self.work/'a650_zap.mdt', self.work/'a650_zap.elf')

    def test_stock_bundle(self):
        self.assertEqual(self.check()['memory_bytes'],4096)

    def test_missing_segment(self):
        (self.work/'a650_zap.b02').unlink()
        with self.assertRaises(ValueError): self.check()

    def test_truncated_segment(self):
        p=self.work/'a650_zap.b02'
        p.write_bytes(p.read_bytes()[:-1])
        with self.assertRaises(ValueError): self.check()

    def test_same_size_corruption(self):
        p=self.work/'a650_zap.b02'
        b=bytearray(p.read_bytes()); b[-1]^=1; p.write_bytes(b)
        with self.assertRaises(ValueError): self.check()

    def test_bad_header(self):
        (self.work/'a650_zap.mdt').write_bytes(b'not ELF')
        with self.assertRaises(ValueError): self.check()


if __name__ == '__main__': unittest.main()
