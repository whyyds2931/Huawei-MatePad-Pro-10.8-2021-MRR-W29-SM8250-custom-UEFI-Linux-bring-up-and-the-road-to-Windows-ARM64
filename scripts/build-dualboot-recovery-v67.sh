#!/usr/bin/env bash
# Build-only recovery FIT: stable-v1 kernel + audio DTB + LPASS-LPI modules.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dualboot-mrr-w29-v67"
WORK="$(mktemp -d)"
TMP="$(mktemp)"
trap 'rm -rf "$WORK" "$TMP"' EXIT
mkdir -p "$OUT"

for f in "$ROOT/out/stable-v1/initramfs.img" \
         "$ROOT/out/no-audio-patch-Image-mrr-w29.gz" \
         "$ROOT/out/candidate-v60-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb" \
         "$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin" \
         "/home/whyyds/matepad-linux-kernel/drivers/pinctrl/qcom/pinctrl-lpass-lpi.ko" \
         "/home/whyyds/matepad-linux-kernel/drivers/pinctrl/qcom/pinctrl-sm8250-lpass-lpi.ko" \
         "/tmp/watchdog-keepalive"; do
  [[ -s "$f" ]] || { echo "missing v67 input: $f" >&2; exit 1; }
done

echo '=== Refresh stable initramfs with LPASS-LPI modules ==='
mkdir -p "$WORK/root"
(cd "$WORK/root" && gzip -dc "$ROOT/out/stable-v1/initramfs.img" | cpio -idmu --quiet)
mkdir -p "$WORK/root/lib/modules"
cp -f /home/whyyds/matepad-linux-kernel/drivers/pinctrl/qcom/pinctrl-lpass-lpi.ko "$WORK/root/lib/modules/pinctrl-lpass-lpi.ko"
cp -f /home/whyyds/matepad-linux-kernel/drivers/pinctrl/qcom/pinctrl-sm8250-lpass-lpi.ko "$WORK/root/lib/modules/pinctrl-sm8250-lpass-lpi.ko"
cp -f /tmp/watchdog-keepalive "$WORK/root/bin/mrr-watchdog-keepalive"
chmod 0755 "$WORK/root/bin/mrr-watchdog-keepalive"
# Use framebuffer while the unstable GPU userspace path is isolated.
sed -i 's/MRR_DESKTOP_RENDERER=gpu-full/MRR_DESKTOP_RENDERER=fbdev/' "$WORK/root/bin/mrr-start-persistent"
python3 - "$WORK/root/init" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
needle = 'echo "MRR-W29 Linux bring-up initramfs"\n'
insert = '''echo "MRR-W29 Linux bring-up initramfs"\n# Recovery leaves the Qualcomm watchdog armed with a short timeout. Keep it
# alive before any audio, storage, or desktop probe can block.
/bin/mrr-watchdog-keepalive > /run/watchdog-keepalive.log 2>&1 &
# LPASS-LPI is modular in stable-v1. Load the provider before audio/SoundWire\n# probes so rxmacro/txmacro do not remain deferred forever.\ninsmod /lib/modules/pinctrl-lpass-lpi.ko > /run/lpass-pinctrl.log 2>&1 || true\ninsmod /lib/modules/pinctrl-sm8250-lpass-lpi.ko >> /run/lpass-pinctrl.log 2>&1 || true\n'''
if needle not in s:
    raise SystemExit('init insertion point not found')
p.write_text(s.replace(needle, insert, 1))
PY
(cd "$WORK/root" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"
cp -f "$ROOT/out/no-audio-patch-Image-mrr-w29.gz" "$OUT/Image-mrr-w29.gz"
cp -f "$ROOT/out/candidate-v60-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb" "$OUT/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb"
cp -f "$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin" "$OUT/u-boot-mrr-w29.bin"

python3 - "$ROOT/scripts/build-dualboot-recovery-mrr-w29.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = src.read_text()
text = text.replace('root=$(cd "$(dirname "$0")/.." && pwd)', f'root="{root}"')
text = text.replace('out/dualboot-mrr-w29"', 'out/dualboot-mrr-w29-v67"')
text = text.replace('$root/out/no-audio-patch-Image-mrr-w29.gz', '$root/out/dualboot-mrr-w29-v67/Image-mrr-w29.gz')
text = text.replace('$root/out/stable-v1/initramfs.img', '$root/out/dualboot-mrr-w29-v67/initramfs.img')
text = text.replace('$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb', '$root/out/dualboot-mrr-w29-v67/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb')
dst.write_text(text)
PY
bash "$TMP"
cat > "$OUT/V64-STATUS.txt" <<'EOF'
Recovery FIT v67 (build only; not flashed).

Uses the known-booting stable-v1 kernel and initramfs, the v59 audio-enabled
MRR DTB, and loads the stable kernel's modular LPASS-LPI pinctrl providers
from initramfs before the audio/SoundWire probes. Only recovery and
recovery_vbmeta are intended to be flashed.
EOF
echo "built recovery FIT v67: $OUT"
