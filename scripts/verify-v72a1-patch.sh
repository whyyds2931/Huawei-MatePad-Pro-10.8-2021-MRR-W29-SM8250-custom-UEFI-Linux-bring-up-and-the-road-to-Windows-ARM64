#!/usr/bin/env bash
# Verify that the v72a1 diagnostic patch applies forward to a pristine net/qrtr
# and reproduces the exact same source state that was built.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
P="$ROOT/patches/diag/0016-qrtr-hello-on-register-DIAG.patch"
FILES=(net/qrtr/af_qrtr.c net/qrtr/smd.c net/qrtr/qrtr.h)

( cd "$KERNEL_SRC" && sha256sum "${FILES[@]}" ) > /tmp/v72a1-before.sha
git -C "$KERNEL_SRC" checkout -- net/qrtr
git -C "$KERNEL_SRC" apply --check "$P" && echo "CHECK_OK"
git -C "$KERNEL_SRC" apply "$P" && echo "APPLY_OK"
( cd "$KERNEL_SRC" && sha256sum "${FILES[@]}" ) > /tmp/v72a1-after.sha
diff /tmp/v72a1-before.sha /tmp/v72a1-after.sha && echo "IDENTICAL_SOURCE_STATE"
git -C "$KERNEL_SRC" diff --stat -- net/qrtr
