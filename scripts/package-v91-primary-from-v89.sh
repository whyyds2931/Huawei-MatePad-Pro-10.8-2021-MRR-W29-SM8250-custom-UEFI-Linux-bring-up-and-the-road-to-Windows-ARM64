#!/usr/bin/env bash
# Build-only speaker candidate: v89 kernel/ACF baseline plus a Primary TDM DTB.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/v90-primary/retry-primary-from-v89"
WORK="$OUT/work"
KERNEL="$ROOT/out/candidate-v89-tdm-backend/Image-mrr-w29"
RAMDISK="$ROOT/out/candidate-v87-acf/initramfs.img"
DTB="$OUT/sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb"
BASE="$ROOT/out/dualboot-mrr-w29-v89-tdm-backend/recovery-mrr-w29.img"
VBMETA="$ROOT/out/dualboot-mrr-w29-v89-tdm-backend/recovery_vbmeta-mrr-w29-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"

for f in "$KERNEL" "$RAMDISK" "$DTB" "$BASE" "$VBMETA" "$MKIMAGE"; do
	 test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done

rm -rf "$WORK"
mkdir -p "$WORK"
gzip -9 -c "$KERNEL" > "$WORK/Image-v89.gz"
cat > "$WORK/linux-v91.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 v91 Primary speaker on v89 microphone baseline";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-v89.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$RAMDISK"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-v91.its" "$WORK/linux-v91.fit" >/dev/null

cp -f "$BASE" "$OUT/recovery-v91-primary-from-v89.img"
dd if="$WORK/linux-v91.fit" of="$OUT/recovery-v91-primary-from-v89.img" \
	bs=1M seek=32 conv=notrunc status=none
cp -f "$VBMETA" "$OUT/recovery_vbmeta-v91-primary-from-v89-unlocked.img"

(cd "$OUT" && sha256sum recovery-v91-primary-from-v89.img \
	recovery_vbmeta-v91-primary-from-v89-unlocked.img \
	sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb > SHA256SUMS)
cat > "$OUT/MANIFEST.txt" <<EOF
v91 Primary speaker candidate built from v89 microphone baseline.
kernel=$KERNEL
ramdisk=$RAMDISK
dtb=$DTB
fit_offset=0x02000000
build-only; no flash or reboot performed
EOF
echo "built $OUT/recovery-v91-primary-from-v89.img"
