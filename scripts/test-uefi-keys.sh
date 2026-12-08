#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EDK2_SRC="${EDK2_SRC:-/home/whyyds/edk2-msm}"
MRR_TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$MRR_TEST_DIR"' EXIT
for variant in firmware preload; do
FLAGS=()
if [[ "$variant" == preload ]]; then FLAGS+=(-DMRR_PRELOAD_UPDATE=1); fi
aarch64-linux-gnu-gcc -static -DMDEPKG_NDEBUG -fshort-wchar "${FLAGS[@]}" \
  -I"$EDK2_SRC/Common/edk2/MdePkg/Include" \
  -I"$EDK2_SRC/Common/edk2/MdePkg/Include/AArch64" \
  -I"$EDK2_SRC/Common/edk2/MdeModulePkg/Include" \
  "$ROOT/tests/uefi-keys-test.c" -o "$MRR_TEST_DIR/key-test"
qemu-aarch64-static "$MRR_TEST_DIR/key-test"
done
