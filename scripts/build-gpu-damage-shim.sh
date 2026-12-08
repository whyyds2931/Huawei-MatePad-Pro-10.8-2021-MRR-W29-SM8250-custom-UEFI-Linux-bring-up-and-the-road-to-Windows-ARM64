#!/usr/bin/env bash
# Build the ARM64/musl Xorg simpledrm damage workaround in WSL.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYSROOT="${MRR_GPU_SYSROOT:-/home/whyyds/mrr-gpu-userspace}"
CC="${AARCH64_MUSL_CC:-aarch64-linux-gnu-gcc}"
OUT="${GPU_DAMAGE_OUT:-$ROOT/out/gpu-damage-shim}"
[[ -d "$SYSROOT/usr/include/libdrm" && -f "$SYSROOT/lib/libc.musl-aarch64.so.1" ]] || {
    echo "Alpine ARM64 sysroot is missing: $SYSROOT" >&2
    exit 1
}
mkdir -p "$OUT"
"$CC" -shared -fPIC -O2 -Wall -Wextra -Werror -nostdinc \
    -isystem "$SYSROOT/usr/include" \
    -isystem "$SYSROOT/usr/include/libdrm" \
    -isystem /usr/lib/gcc-cross/aarch64-linux-gnu/11/include \
    -L"$SYSROOT/usr/lib" -L"$SYSROOT/lib" \
    -Wl,-soname,libmrr-simpledrm-atomic.so -Wl,-rpath,/usr/lib \
    -Wl,--no-as-needed -o "$OUT/libmrr-simpledrm-atomic.so" \
    "$ROOT/scripts/xorg-simpledrm-atomic-damage.c" \
    -ldrm -ldl "$SYSROOT/lib/libc.musl-aarch64.so.1"
file "$OUT/libmrr-simpledrm-atomic.so"
sha256sum "$OUT/libmrr-simpledrm-atomic.so" > "$OUT/SHA256SUMS"
