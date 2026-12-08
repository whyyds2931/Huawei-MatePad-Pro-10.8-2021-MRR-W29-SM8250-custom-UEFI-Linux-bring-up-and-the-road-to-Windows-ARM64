#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG="${1:-$ROOT/out/candidate-v49-kona-audio-package}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/root"
gzip -dc "$PKG/test-initramfs-stack.img" |
  (cd "$TMP/root" && cpio -idm --no-absolute-filenames >/dev/null 2>&1)
cp "$ROOT/scripts/load-kona-audio-stack.sh" "$TMP/root/bin/load-kona-audio-stack.sh"
chmod 0755 "$TMP/root/bin/load-kona-audio-stack.sh"
MODULES="$PKG/stack-modules-v38"
[[ -d "$MODULES" ]] || { echo "missing rebuilt module directory: $MODULES" >&2; exit 1; }
mkdir -p "$TMP/root/lib/modules/mrr-kona"
rm -f "$TMP/root/lib/modules/mrr-kona"/*.ko
cp -f "$MODULES"/*.ko "$TMP/root/lib/modules/mrr-kona/"
(cd "$TMP/root" && find . -print0 | sort -z | cpio --null -o --format=newc 2>/dev/null) |
  gzip -9 > "$TMP/test-initramfs-stack.img"
mv "$TMP/test-initramfs-stack.img" "$PKG/test-initramfs-stack.img"

cp "$ROOT/scripts/load-kona-audio-stack.sh" "$PKG/stack-modules/load-kona-audio-stack.sh"
cp "$ROOT/scripts/load-kona-audio-stack.sh" "$PKG/offline-module/load-kona-audio-stack.sh"
chmod 0755 "$PKG/stack-modules/load-kona-audio-stack.sh" "$PKG/offline-module/load-kona-audio-stack.sh"

mcopy -i "$PKG/mrr-w29-esp-v49-stack.img" -o "$PKG/test-initramfs-stack.img" ::/linux/initrd.img >/dev/null
python3 - "$PKG/mrr-w29-esp-v49-stack.img" "$PKG/mrr-w29-patch-v49-stack.img" <<'PY'
import hashlib
import pathlib
import sys

esp = pathlib.Path(sys.argv[1])
patch = pathlib.Path(sys.argv[2])
size = 64 * 1024 * 1024
with esp.open("rb") as src, patch.open("r+b") as dst:
    data = src.read(size)
    if len(data) != size:
        raise SystemExit("ESP is not 64 MiB")
    dst.seek(0)
    dst.write(data)
    dst.flush()
print(hashlib.sha256(esp.read_bytes()).hexdigest())
PY
python3 - "$PKG/mrr-w29-esp-v49-stack.img" "$PKG/mrr-w29-patch-v49-stack.json" <<'PY'
import hashlib
import json
import pathlib
import sys

esp = pathlib.Path(sys.argv[1])
manifest = pathlib.Path(sys.argv[2])
data = json.loads(manifest.read_text())
data["esp_sha256"] = hashlib.sha256(esp.read_bytes()).hexdigest()
data["hardware_validated"] = False
manifest.write_text(json.dumps(data, indent=2) + "\n")
PY

(cd "$PKG" && sha256sum offline-module/* baseline/* stack-modules/* \
  test-initramfs.img test-initramfs-stack.img \
  mrr-w29-esp-v49-stack.img mrr-w29-patch-v49-stack.img > SHA256SUMS)

gzip -dc "$PKG/test-initramfs-stack.img" | cpio -i -t 2>/dev/null |
  grep -q '^bin/load-kona-audio-stack.sh$'
echo "refreshed: $PKG"
