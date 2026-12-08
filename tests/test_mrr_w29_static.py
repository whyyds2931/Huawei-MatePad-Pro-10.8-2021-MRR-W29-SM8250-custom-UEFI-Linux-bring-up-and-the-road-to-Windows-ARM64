import importlib.util
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("gen_memmap", ROOT / "scripts/gen_memmap.py")
gen_memmap = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen_memmap)


class MrrW29StaticTests(unittest.TestCase):
    def test_runtime_map_is_64k_aligned_and_non_overlapping(self):
        entries = [
            ("HLOS", 0x9FFD0000, 0x27000, "AddMem", "SYS_MEM", "SYS_MEM_CAP", "Conv", "WRITE_BACK_XN"),
            ("Log Buffer", 0x9FFF7000, 0x8000, "AddMem", "SYS_MEM", "SYS_MEM_CAP", "RtData", "WRITE_BACK_XN"),
            ("Info Blk", 0x9FFFF000, 0x1000, "AddMem", "SYS_MEM", "SYS_MEM_CAP", "RtData", "WRITE_BACK_XN"),
        ]
        normalized = gen_memmap.normalize_runtime_entries(entries)
        rt = next(e for e in normalized if e[6] == "RtData")
        self.assertEqual(rt[1] % 0x10000, 0)
        self.assertEqual((rt[1] + rt[2]) % 0x10000, 0)
        for left, right in zip(sorted(normalized, key=lambda e: e[1]),
                               sorted(normalized, key=lambda e: e[1])[1:]):
            self.assertLessEqual(left[1] + left[2], right[1])

    def test_dts_has_no_reference_board_firmware(self):
        common = (ROOT / "dts/sm8250-huawei-mrr-w29-common.dtsi").read_text()
        self.assertNotIn("xiaomi/pipa", common)

    def test_dts_matches_huawei_mrr_va_hardware(self):
        common = (ROOT / "dts/sm8250-huawei-mrr-w29-common.dtsi").read_text()
        board = (ROOT / "dts/sm8250-huawei-mrr-w29.dts").read_text()
        self.assertIn("qcom,board-id = <8304 0>", common)
        self.assertIn('compatible = "huawei,mrr-w29-va"', board)
        self.assertNotIn("nt36532_tianma", board)
        self.assertIn('status = "disabled"', board)

    def test_payload_layout_matches_uefi_rollback(self):
        uefi = (ROOT / "edk2-src/AutoReturnDxe.c").read_text(encoding="utf-8")
        pack = (ROOT / "scripts/pack-esp.sh").read_text(encoding="utf-8")
        patch = (ROOT / "scripts/pack_patch.py").read_text(encoding="utf-8")
        self.assertIn("AUTO_RETURN_STOCK_OFFSET        0x0000000004000000ULL", uefi)
        self.assertIn('ESP_SIZE_MB="${ESP_SIZE_MB:-64}"', pack)
        self.assertIn("STOCK_OFFSET = 64 * MIB", patch)
        self.assertIn("STOCKB02!", patch)
        self.assertIn("CompareMem (mChunkA, AUTO_RETURN_STOCK_MARKER, AUTO_RETURN_STOCK_MARKER_BYTES)", uefi)

    def test_initrd_support_is_built_in(self):
        fragment = (ROOT / "config/mrr-w29.fragment").read_text(encoding="utf-8")
        self.assertIn("CONFIG_BLK_DEV_INITRD=y", fragment)
        self.assertIn("CONFIG_RD_GZIP=y", fragment)

    def test_first_boot_avoids_reset_loops(self):
        fragment = (ROOT / "config/mrr-w29.fragment").read_text(encoding="utf-8")
        bringup = (ROOT / "dts/sm8250-huawei-mrr-w29-bringup.dts").read_text(encoding="utf-8")
        self.assertIn("CONFIG_QCOM_WDT=y", fragment)
        self.assertIn("CONFIG_WATCHDOG_HANDLE_BOOT_ENABLED=y", fragment)
        self.assertIn("CONFIG_WATCHDOG_OPEN_TIMEOUT=0", fragment)
        self.assertIn("&pcie0 { status = \"disabled\"; }", bringup)
        self.assertIn("bluetooth { status = \"disabled\"; }", bringup)


if __name__ == "__main__":
    unittest.main()
