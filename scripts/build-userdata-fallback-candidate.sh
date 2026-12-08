#!/usr/bin/env bash
# Build a persistent-desktop candidate that safely falls back to a read-only
# userdata mount plus a RAM overlay when writable Huawei F2FS rejects the CP.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=/home/whyyds/mrr-userdata-fallback-initramfs-v1
OUT="$ROOT/out/candidate-v37-userdata-fallback"
test ! -e "$WORK"
rm -rf "$OUT"
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$ROOT/out/candidate-v13/initramfs.img" | cpio -idmu --quiet)

cp "$ROOT/out/f2fs_mrr_userdata-r4.ko" "$WORK/lib/modules/f2fs_mrr_userdata.ko"
cp "$ROOT/out/f2fs_mrr_ro-r3.ko" "$WORK/lib/modules/f2fs_mrr_ro.ko"
cp /home/whyyds/matepad-linux-kernel/fs/overlayfs/overlay.ko "$WORK/lib/modules/overlay.ko"
cp "$ROOT/out/desktop-v2/rtc-pm8xxx.ko" "$WORK/lib/modules/"
cp "$ROOT/out/candidate-v13/mrr-serial-receive" "$WORK/bin/mrr-serial-receive"
chmod 755 "$WORK/bin/mrr-serial-receive"
cp /home/whyyds/matepad-linux-kernel/fs/quota/{quota_tree,quota_v2}.ko "$WORK/lib/modules/"
cp "$ROOT/out/candidate-v13/mrr_backlight_bus-r2.ko" "$WORK/lib/modules/mrr_backlight_bus.ko"
cp "$ROOT/out/candidate-v13/mrr_rt8555.ko" "$WORK/lib/modules/"

for pair in \
    mount-desktop-image.sh:mrr-mount-desktop start-desktop-ram.sh:mrr-start-desktop \
    stop-desktop-session.sh:mrr-stop-desktop unmount-desktop-image.sh:mrr-unmount-desktop \
    return-harmonyos.sh:mrr-return-harmonyos desktop-control-loop.sh:mrr-desktop-control \
    desktop-rtc-time.sh:mrr-desktop-time initramfs-start-backlight.sh:mrr-start-backlight \
    start-persistent-desktop.sh:mrr-start-persistent; do
    cp "$ROOT/scripts/${pair%:*}" "$WORK/bin/${pair#*:}"
    chmod 755 "$WORK/bin/${pair#*:}"
done

python3 - "$WORK/init" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
needle = 'while :; do\n  /bin/sh </dev/console'
assert s.count(needle) == 1
startup = '''(
  insmod /lib/modules/overlay.ko
  insmod /lib/modules/quota_tree.ko
  insmod /lib/modules/quota_v2.ko
  insmod /lib/modules/rtc-pm8xxx.ko
  /bin/mrr-start-backlight > /run/backlight-start.log 2>&1 &
  /bin/mrr-start-persistent
) > /run/desktop-start.log 2>&1 &
'''
p.write_text(s.replace(needle, startup + needle))
PY

for name in Image-mrr-w29 sm8250-huawei-mrr-w29-bringup.dtb mrr_gt7382.ko boot-uefi-v2.img kernel.config; do
    cp "$ROOT/out/candidate-v13/$name" "$OUT/"
done
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -9 > "$OUT/initramfs.img"
OUT="$OUT" bash "$ROOT/scripts/pack-esp.sh"
OUT="$OUT" INITRD="$OUT/initramfs.img" bash "$ROOT/scripts/verify-payload.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" \
  "$ROOT/out/preflash-v2/boot.img" "$OUT/mrr-w29-patch-v2.img"
sha256sum "$OUT"/mrr-w29-patch-v2.img "$OUT"/boot-uefi-v2.img "$OUT"/initramfs.img > "$OUT/sha256.txt"
echo "Candidate v37 userdata fallback prepared: $OUT"
