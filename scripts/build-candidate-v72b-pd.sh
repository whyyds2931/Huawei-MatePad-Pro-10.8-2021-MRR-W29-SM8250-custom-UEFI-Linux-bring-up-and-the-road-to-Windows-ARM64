#!/usr/bin/env bash
# Build-only v72b candidate: v72a1b kernel baseline + protection-domain DTB
# (4 x qcom,protection-domain, byte-identical to the v71 build) plus:
#   * HELLO reduced to a single control shot (unicast to node 5 was proven
#     to be ignored, so more shots only add noise)
#   * NEW_SERVER announcements decoded from the wire (service/instance/node/port)
#   * bounded raw hexdump of the first 8 accepted packets
#   * PDR registration/notification tracing in pdr_interface.c
#
# Audio tree stays frozen (q6afe keeps the v70 vote fix and nothing else).
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0017-qrtr-pdr-v72b.patch"
BASE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DTB_SRC="$ROOT/out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
OUTDIR="$ROOT/out/candidate-v72b-pd"
LOG="${BUILD_LOG:-$ROOT/logs/build-v72b-pd.log}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

[[ -s "$DIAG_PATCH" ]] || { echo "missing diagnostic patch: $DIAG_PATCH" >&2; exit 1; }
[[ -s "$BASE_CONFIG" ]] || { echo "missing v61 kernel config: $BASE_CONFIG" >&2; exit 1; }
[[ -s "$DTB_SRC" ]] || { echo "missing v71 DTB: $DTB_SRC" >&2; exit 1; }

echo "==> source: $(git -C "$KERNEL_SRC" rev-parse --short HEAD) on $(git -C "$KERNEL_SRC" branch --show-current)"

SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

if git -C "$KERNEL_SRC" apply --reverse --check "$DIAG_PATCH" 2>/dev/null; then
  echo "==> already applied: $(basename "$DIAG_PATCH")"
else
  git -C "$KERNEL_SRC" apply "$DIAG_PATCH"
  echo "==> applied: $(basename "$DIAG_PATCH")"
fi

Q="$KERNEL_SRC/net/qrtr"

# ---- assertions -------------------------------------------------------------
grep -q "qrtr_endpoint_send_hello" "$Q/af_qrtr.c" || { echo 'hello helper missing' >&2; exit 1; }
grep -q "qrtr: RX new-server svc=" "$Q/af_qrtr.c" || { echo 'NEW_SERVER decode missing' >&2; exit 1; }
grep -q "print_hex_dump(KERN_INFO, \"qrtr: RX \"" "$Q/af_qrtr.c" || { echo 'hexdump missing' >&2; exit 1; }

for marker in "hello_sent" "tx_backlog" "QRTR_TX_BACKLOG_MAX"; do
  if grep -rq "$marker" "$Q"; then
    echo "error: reverted-upstream marker present: $marker" >&2; exit 1
  fi
done
if grep -q "say_hello\|qrtr_hello_work" "$Q/af_qrtr.c"; then
  echo "error: per-node say_hello work present (reverted design)'" >&2; exit 1
fi

shots=$(grep -E '^#define QRTR_DIAG_HELLO_SHOTS' "$Q/smd.c" | awk '{print $3}')
[[ "$shots" == "1" ]] || { echo "error: HELLO shot count is '$shots', expected 1" >&2; exit 1; }

grep -q "qdev->removing = true;" "$Q/smd.c" || { echo 'error: remove() lacks removing flag' >&2; exit 1; }

removed=$(git -C "$KERNEL_SRC" diff -- net/qrtr drivers/soc/qcom/pdr_interface.c | grep -c '^-[^-]' || true)
[[ "$removed" == "0" ]] || { echo "error: diagnostic diff removes $removed lines; must be additive" >&2; exit 1; }

grep -q "PDR: v72b locator announced" "$KERNEL_SRC/drivers/soc/qcom/pdr_interface.c" || {
	echo 'error: PDR tracing missing' >&2; exit 1
}
grep -q "PDR: v72b lookup added" "$KERNEL_SRC/drivers/soc/qcom/pdr_interface.c" || {
	echo 'error: PDR lookup tracing missing' >&2; exit 1
}

# Audio tree must still be the v70 state (frozen for this experiment).
grep -q "afe->vote_result" "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" || {
	echo "error: 0015 vote fix is not applied" >&2; exit 1
}

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUTDIR"
cd "$KERNEL_SRC"

cp -f "$BASE_CONFIG" "$KBUILD_OUTPUT/.config"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig >/dev/null
cp -f "$KBUILD_OUTPUT/.config" "$OUTDIR/kernel.config"
diff -u "$BASE_CONFIG" "$OUTDIR/kernel.config" > "$OUTDIR/kernel.config.diff" || true

cfg="$KBUILD_OUTPUT/.config"
grep -q '^CONFIG_QRTR=y$' "$cfg" || { echo 'QRTR is not built in' >&2; exit 1; }
grep -q '^CONFIG_QRTR_SMD=y$' "$cfg" || { echo 'QRTR SMD transport is not built in' >&2; exit 1; }

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image 2>&1 | tee "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
[[ -s "$IMAGE" ]] || { echo 'v72b build did not produce Image' >&2; exit 1; }

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
cp -f "$Q/af_qrtr.c" "$Q/smd.c" "$Q/qrtr.h" "$OUTDIR/"
cp -f "$KERNEL_SRC/drivers/soc/qcom/pdr_interface.c" "$OUTDIR/"
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
          "$OUTDIR/0017-qrtr-pdr-v72b.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v72b: protection-domain DTB + PDR tracing + wire-level service decode.
Build only, NOT flashed.

Kernel: v72a1b lineage (7.2.0 @ 71f4068cb + persistent patches + 0015 vote fix)
        + patches/diag/0017-qrtr-pdr-v72b.patch (additive, 156 lines, 4 files).
DTB   : out/candidate-v71-pd/*.dtb byte for byte -- the only functional change
        against v72a1b is the 4 x qcom,protection-domain properties.

Patch contents:
  - net/qrtr/smd.c    : HELLO 3 shots -> 1 (control point only)
  - net/qrtr/af_qrtr.c: decode NEW_SERVER (service/instance/node/port) and
                        hexdump the first 8 accepted packets (<= 64 B each)
  - pdr_interface.c   : pr_info on locator announced/gone, lookup added,
                        handle allocated; the indication log already existed

Not touched: q6afe.c, mrr-kona.c, WCD938x, SoundWire, AW88262, remoteproc,
             ADSP firmware.

What to read on the wire:
  "PDR: v72b handle allocated ..."      -> apr probe reached pdr_handle_alloc
  "PDR: v72b lookup added service=..."  -> the avs/audio lookup was registered
  "PDR: v72b locator announced node=.." -> QMI locator found (expected node 1)
  "PDR: Indication received from ..."   -> STATE_UPDATED arrived (UP or DOWN)
  "PDR: v72b locator gone"              -> locator disappeared
  "qrtr: RX new-server svc=..."         -> wire-level announcement decode
EOF

echo "v72b build-only candidate ready: $OUTDIR"
