#!/usr/bin/env bash
# Incremental module-only repack of v15. Replaces stale g71 modules with
# modules strictly built against the running g9814 kernel ABI.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v15-rpr0521rs-qrd"
OUT="$ROOT/out/gravity-v16-pmic-hid-modules"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
TOUCH="$ROOT/out/mrr_gt7382-g9814.ko"
RTC="$ROOT/out/rtc-pm8xxx-g9814.ko"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v16.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
for f in "$BASE/recovery-gravity-v15-rpr0521rs-qrd.img" \
         "$BASE/recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img" \
         "$BASE/Image-mrr-w29" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
         "$BASE/initramfs-gravity-v15-rpr0521rs-qrd.img" "$TOUCH" "$RTC"; do
  test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT" "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v15-rpr0521rs-qrd.img" |
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -m 0644 "$TOUCH" "$WORK/root/lib/modules/mrr_gt7382.ko"
install -m 0644 "$RTC" "$WORK/root/lib/modules/rtc-pm8xxx.ko"
cmp "$WORK/root/lib/modules/mrr_gt7382.ko" "$TOUCH"
cmp "$WORK/root/lib/modules/rtc-pm8xxx.ko" "$RTC"
for f in "$WORK/root/lib/modules/mrr_gt7382.ko" "$WORK/root/lib/modules/rtc-pm8xxx.ko"; do
  strings "$f" | grep -F 'vermagic=7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64' >/dev/null || {
    echo "wrong vermagic in $f" >&2; exit 1;
  }
done
(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null |
  gzip -9 > "$WORK/initramfs-gravity-v16-pmic-hid-modules.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v16-pmic-hid-modules.gz"
cat > "$WORK/linux-gravity-v16-pmic-hid-modules.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v16 PMIC/HID module ABI repair";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v16-pmic-hid-modules.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v16-pmic-hid-modules.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v16-pmic-hid-modules.its" "$WORK/linux-gravity-v16-pmic-hid-modules.fit" >/dev/null
cp -f "$BASE/recovery-gravity-v15-rpr0521rs-qrd.img" "$OUT/recovery-gravity-v16-pmic-hid-modules.img"
dd if="$WORK/linux-gravity-v16-pmic-hid-modules.fit" of="$OUT/recovery-gravity-v16-pmic-hid-modules.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img" "$OUT/recovery_vbmeta-gravity-v16-pmic-hid-modules-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v16-pmic-hid-modules.img" "$OUT/"
cp -f "$TOUCH" "$OUT/mrr_gt7382-g9814.ko"
cp -f "$RTC" "$OUT/rtc-pm8xxx-g9814.ko"
(cd "$OUT" && sha256sum recovery-gravity-v16-pmic-hid-modules.img recovery_vbmeta-gravity-v16-pmic-hid-modules-unlocked.img Image-mrr-w29 sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb initramfs-gravity-v16-pmic-hid-modules.img mrr_gt7382-g9814.ko rtc-pm8xxx-g9814.ko > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v16-pmic-hid-modules is an incremental repack of v15.
Only initramfs module payloads changed: mrr_gt7382.ko and rtc-pm8xxx.ko were
rebuilt with strict modpost against kernel vermagic 7.2.0-g9814fb2a88ea-dirty.
Image, DTB, RPR0521RS registry, ALS, gravity, audio, microphone, speaker,
SmartPA/TDM, vibrator, and all other modules are unchanged. This candidate is
not flashed; v15 is the rollback/current baseline.
EOF
echo "built $OUT"
