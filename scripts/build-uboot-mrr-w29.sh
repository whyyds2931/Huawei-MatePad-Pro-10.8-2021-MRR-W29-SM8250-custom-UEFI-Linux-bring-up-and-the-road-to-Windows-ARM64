#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
src="$root/build/u-boot-2026.10"
cross=${CROSS_COMPILE:-aarch64-linux-gnu-}
jobs=${JOBS:-$(nproc)}
test -d "$src"
install -Dm644 "$root/uboot/mrr-w29.dts" "$src/dts/upstream/src/arm64/qcom/sm8250-huawei-mrr-w29.dts"
install -Dm644 "$root/uboot/mrr-w29.env" "$src/board/qualcomm/mrr-w29.env"
install -Dm644 "$root/uboot/mrr-w29_defconfig" "$src/configs/mrr-w29_defconfig"
make -C "$src" CROSS_COMPILE="$cross" mrr-w29_defconfig
make -C "$src" CROSS_COMPILE="$cross" -j"$jobs"
mkdir -p "$root/out/dualboot-mrr-w29"
install -m644 "$src/u-boot.bin" "$root/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
cp -f "$src/u-boot.dtb" "$root/out/dualboot-mrr-w29/u-boot-mrr-w29.dtb" 2>/dev/null || true
sha256sum "$root/out/dualboot-mrr-w29/u-boot-mrr-w29.bin" > "$root/out/dualboot-mrr-w29/SHA256SUMS"
echo "built $root/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
