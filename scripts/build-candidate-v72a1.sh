#!/usr/bin/env bash
# Build-only v72a1 candidate: v70 kernel baseline + exactly one QRTR HELLO
# after endpoint registration, plus send-path instrumentation.
#
# Scope (per review):
#   * kernel baseline : v70 (7.2.0 @ 71f4068cb + persistent patches + 0015)
#   * DTS             : v57 original binary, unchanged
#   * QRTR change     : one HELLO, 3 s after qcom_smd_qrtr_probe(); no gating,
#                       no retry, no hello_sent state, no tx backlog
#   * audio           : frozen (q6afe / mrr-kona / WCD938x / SoundWire /
#                       AW88262 untouched by this candidate)
#   * FTRACE          : intentionally NOT enabled here, so that the only
#                       variable against v70 is the HELLO itself
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0016-qrtr-hello-on-register-DIAG.patch"
BASE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DTB_SRC="$ROOT/out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
OUTDIR="$ROOT/out/candidate-v72a1-qrtr-hello"
LOG="${BUILD_LOG:-$ROOT/logs/build-v72a1-qrtr-hello.log}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

[[ -s "$DIAG_PATCH" ]] || { echo "missing diagnostic patch: $DIAG_PATCH" >&2; exit 1; }
[[ -s "$BASE_CONFIG" ]] || { echo "missing v61 kernel config: $BASE_CONFIG" >&2; exit 1; }
[[ -s "$DTB_SRC" ]] || { echo "missing v57 DTB: $DTB_SRC" >&2; exit 1; }

echo "==> baseline source: $(git -C "$KERNEL_SRC" rev-parse --short HEAD) on branch $(git -C "$KERNEL_SRC" branch --show-current)"

# v70 baseline: persistent non-audio patches + 0015 vote fix.
SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

if git -C "$KERNEL_SRC" apply --reverse --check "$DIAG_PATCH" 2>/dev/null; then
  echo "==> already applied: $(basename "$DIAG_PATCH")"
else
  git -C "$KERNEL_SRC" apply "$DIAG_PATCH"
  echo "==> applied: $(basename "$DIAG_PATCH")"
fi

# ---- static audit: this candidate must not change QRTR send policy ----------
Q="$KERNEL_SRC/net/qrtr"

grep -q "qrtr_endpoint_send_hello" "$Q/af_qrtr.c" || { echo 'hello helper missing' >&2; exit 1; }
grep -q "qcom_smd_qrtr_hello_work" "$Q/smd.c" || { echo 'one-shot work missing' >&2; exit 1; }

# The reverted upstream patch (544d85de4dc2) added all of these.  None may
# appear: they are what caused the suspend/resume regressions.
for marker in "hello_sent" "tx_backlog" "QRTR_TX_BACKLOG_MAX"; do
  if grep -rq "$marker" "$Q"; then
    echo "error: reverted-upstream marker present in net/qrtr: $marker" >&2
    exit 1
  fi
done

# No retry of any kind, and no per-node delayed work (upstream put the latter
# in af_qrtr.c as qrtr_hello_work).
if grep -q "say_hello\|qrtr_hello_work" "$Q/af_qrtr.c"; then
  echo "error: a per-node say_hello work was added; that is the reverted design" >&2
  exit 1
fi
if grep -q "msecs_to_jiffies" "$Q/smd.c"; then
  echo "error: retry delay found in smd.c; this candidate must send once" >&2
  exit 1
fi

# The diff must be additions only, and only in these three files.
changed=$(git -C "$KERNEL_SRC" diff --name-only -- net/qrtr | wc -l)
[[ "$changed" == "3" ]] || { echo "error: net/qrtr diff touches $changed files, expected 3" >&2; exit 1; }
removed=$(git -C "$KERNEL_SRC" diff -- net/qrtr | grep -c '^-[^-]' || true)
[[ "$removed" == "0" ]] || { echo "error: net/qrtr diff removes $removed lines; must be additive only" >&2; exit 1; }

# Sanity: the audio tree is still the v70 state.
grep -q "afe->vote_result" "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" || {
	echo "error: 0015 vote fix is not applied; this is not the v70 baseline" >&2; exit 1;
}

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUTDIR"
cd "$KERNEL_SRC"

# Start from the exact v61 config so the boot comparison stays meaningful.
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
[[ -s "$IMAGE" ]] || { echo 'v72a1 build did not produce Image' >&2; exit 1; }

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
cp -f "$Q/af_qrtr.c" "$Q/smd.c" "$Q/qrtr.h" "$OUTDIR/"
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
          "$OUTDIR/0016-qrtr-hello-on-register-DIAG.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v72a1: one-shot QRTR HELLO after endpoint register (build only; NOT flashed).

Kernel = v70 baseline (7.2.0 @ 71f4068cb + persistent patches + 0015) plus
patches/diag/0016-qrtr-hello-on-register-DIAG.patch.  DTB = v57, byte for byte.

What the patch does (85 added lines, 0 removed, 3 files):
  - net/qrtr/af_qrtr.c: new qrtr_endpoint_send_hello(), builds one HELLO and
    hands it to qrtr_node_enqueue(); logs the enqueue parameters and the xmit
    return value.
  - net/qrtr/smd.c: schedules it once, 3 s after probe (not inline, because a
    channel without remote rx intents makes qcom_glink_request_intent() wait up
    to 10 s); logs every xmit with length and return code (first 16 packets).
  - net/qrtr/qrtr.h: prototype.

What it deliberately does NOT do:
  - no hello_sent state, no tx_backlog, no -EAGAIN gating of non-HELLO packets
    (these are the parts of reverted upstream 544d85de4dc2 that caused
    suspend/resume regressions);
  - no retry, no periodic re-send, no change to qrtr_sendmsg()/ns.c;
  - no DTS change, no PDR/protection-domain, no FTRACE (kept out of this build
    so the HELLO is the only variable against v70).

Expected serial observations (three fixed checkpoints):
  1. "qrtr: HELLO enqueue node=-1 ..." -> node is AUTO, dst is broadcast
  2. "qrtr-smd: xmit len=20 rc=0"      -> packet really reached ep->xmit()
  3. "qrtr: HELLO xmit returned 0" + "qrtr-smd: one-shot HELLO done, rc=0"
  then: glink-smem IRQ growth, and any qrtrprobe result change.

Failure signatures worth reading literally:
  - rc=-ETIMEDOUT with "glink ...: intent request timed out" -> the DSP does
    not even answer an rx-intent request (H2 territory);
  - rc=-ENODEV -> endpoint already gone;
  - rc=0 but IRQ flat -> TX left the AP, remote stayed silent.
EOF

echo "v72a1 build-only candidate ready: $OUTDIR"
