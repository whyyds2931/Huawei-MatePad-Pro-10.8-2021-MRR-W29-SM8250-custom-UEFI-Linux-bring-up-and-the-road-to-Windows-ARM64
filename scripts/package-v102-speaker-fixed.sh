#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/v97-routing-fallback"
OUT="$ROOT/out/v102-speaker-fixed"
WORK="$OUT/work"
AW="$ROOT/out/kernel-v90-primary/sound/soc/codecs/snd-soc-aw882xx.ko"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
test -s "$BASE/recovery-v97-routing-fallback.img"
test -s "$BASE/recovery_vbmeta-v97-routing-fallback-unlocked.img"
test -s "$AW"
rm -rf "$WORK"
mkdir -p "$WORK/root"
gzip -dc "$BASE/work/initramfs-v97.img" | (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
cp -f "$AW" "$WORK/root/lib/modules/v90/snd-soc-aw882xx.ko"
ACF="$ROOT/out/radio-audio/stock-aw88262/aw882xx_acf.bin"
test -s "$ACF"
cp -f "$ACF" "$WORK/root/lib/firmware/aw882xx_acf.bin"
install -m 0755 "$ROOT/scripts/load-v90-audio.sh" "$WORK/root/bin/load-v90-audio"
install -m 0755 "$ROOT/out/v90-primary/pcm-play-auto-v101.aarch64" "$WORK/root/bin/pcm-play-auto-v102"
install -m 0755 "$ROOT/scripts/run-v102-speaker-test.sh" "$WORK/root/bin/run-v102-speaker-test"
(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-v102.img")
cp -f "$BASE/work/Image-v97.gz" "$WORK/Image-v102.gz"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb" "$WORK/speaker.dtb"
cat > "$WORK/linux-v102.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 v102 AW882xx debug";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-v102.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-v102.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$WORK/speaker.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-v102.its" "$WORK/linux-v102.fit" >/dev/null
mkdir -p "$OUT"
cp -f "$BASE/recovery-v97-routing-fallback.img" "$OUT/recovery-v102-speaker-fixed.img"
dd if="$WORK/linux-v102.fit" of="$OUT/recovery-v102-speaker-fixed.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-v97-routing-fallback-unlocked.img" "$OUT/recovery_vbmeta-v102-speaker-fixed-unlocked.img"
cp -f "$AW" "$OUT/snd-soc-aw882xx.ko"
(cd "$OUT" && sha256sum recovery-v102-speaker-fixed.img recovery_vbmeta-v102-speaker-fixed-unlocked.img snd-soc-aw882xx.ko > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
v102 AW882xx diagnostic build. Only snd-soc-aw882xx.ko differs from v97;
the kernel Image, DTB, AFE/TDM payload, q6routing fallback and microphone
TX_CODEC_DMA_TX_3 path are unchanged. DEBUG logging is enabled in the AW882xx
driver to expose ACF load, mute_stream and PA start results.
EOF
echo "built $OUT/recovery-v102-speaker-fixed.img"
