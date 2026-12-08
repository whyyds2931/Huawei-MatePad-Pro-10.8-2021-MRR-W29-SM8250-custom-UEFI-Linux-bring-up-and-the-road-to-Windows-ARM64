#!/usr/bin/env bash
# Build-only v72a1b candidate: v70 kernel baseline + a bounded QRTR HELLO
# schedule, now with RX-side observation.
#
# Scope (per review):
#   * kernel baseline : v70 (7.2.0 @ 71f4068cb + persistent patches + 0015)
#   * DTS             : v57 original binary, unchanged
#   * QRTR change     : 3 HELLOs, 3 s / 13 s / 23 s after probe, plus a
#                       bounded RX trace of the first 32 accepted packets.
#                       No gating of other traffic, no tx backlog, no
#                       per-node hello state.
#   * audio           : frozen (q6afe / mrr-kona / WCD938x / SoundWire /
#                       AW88262 untouched by this candidate)
#   * FTRACE          : intentionally NOT enabled here, so that the only
#                       variable against v70 is the QRTR handle.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0016-qrtr-hello-on-register-DIAG.patch"
BASE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DTB_SRC="$ROOT/out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
OUTDIR="$ROOT/out/candidate-v72a1b-qrtr-hello"
LOG="${BUILD_LOG:-$ROOT/logs/build-v72a1b-qrtr-hello.log}"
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
grep -q "qcom_smd_qrtr_hello_work" "$Q/smd.c" || { echo 'hello work missing' >&2; exit 1; }

# Observation point 3 must be measurable: an RX trace has to exist.
grep -q "qrtr: RX len=" "$Q/af_qrtr.c" || {
	echo 'error: no RX trace in af_qrtr.c; the remote-answer checkpoint would be unobservable' >&2
	exit 1
}
# The RX trace must stay bounded (no unbounded printk under traffic).
grep -q "atomic_inc_return(&qrtr_diag_rx) <= 32" "$Q/af_qrtr.c" || {
	echo 'error: RX trace is not bounded to the first 32 packets' >&2
	exit 1
}

# The reverted upstream patch (544d85de4dc2) added all of these.  None may
# appear: they are what caused the suspend/resume regressions.
for marker in "hello_sent" "tx_backlog" "QRTR_TX_BACKLOG_MAX"; do
  if grep -rq "$marker" "$Q"; then
    echo "error: reverted-upstream marker present in net/qrtr: $marker" >&2
    exit 1
  fi
done

# No per-node delayed work in af_qrtr.c (upstream put say_hello there).
if grep -q "say_hello\|qrtr_hello_work" "$Q/af_qrtr.c"; then
  echo "error: a per-node say_hello work was added; that is the reverted design" >&2
  exit 1
fi

# The HELLO schedule must stay bounded and explicit.
shots=$(grep -E '^#define QRTR_DIAG_HELLO_SHOTS' "$Q/smd.c" | awk '{print $3}')
[[ "$shots" == "3" ]] || { echo "error: HELLO shot count is '$shots', expected 3" >&2; exit 1; }

# remove() must stop re-arming before it waits and unregisters.
grep -q "qdev->removing = true;" "$Q/smd.c" || { echo 'error: remove() does not set the removing flag' >&2; exit 1; }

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
[[ -s "$IMAGE" ]] || { echo 'v72a1b build did not produce Image' >&2; exit 1; }

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
cp -f "$Q/af_qrtr.c" "$Q/smd.c" "$Q/qrtr.h" "$OUTDIR/"
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
          "$OUTDIR/0016-qrtr-hello-on-register-DIAG.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v72a1b: bounded QRTR HELLO schedule + bounded RX trace (build only; NOT flashed).

Kernel = v70 baseline (7.2.0 @ 71f4068cb + persistent patches + 0015) plus
patches/diag/0016-qrtr-hello-on-register-DIAG.patch.  DTB = v57, byte for byte.

What the patch does (126 added lines, 0 removed, 3 files):
  - net/qrtr/af_qrtr.c: new qrtr_endpoint_send_hello(); logs the enqueue
    parameters (node id in decimal and hex) and the xmit return value.  Also a
    bounded RX trace in qrtr_endpoint_post() for the first 32 accepted packets,
    printing type/src/dst and the node id that was just assigned.
  - net/qrtr/smd.c: schedules the HELLO three times, 3 s / 13 s / 23 s after
    probe (never inline, because a channel without remote rx intents makes
    qcom_glink_request_intent() wait up to 10 s); logs every xmit with length
    and return code (first 16 packets); remove() sets a removing flag, then
    cancel_delayed_work_sync(), then unregisters the endpoint.
  - net/qrtr/qrtr.h: prototype.

What it deliberately does NOT do:
  - no hello_sent state, no tx_backlog, no -EAGAIN gating of non-HELLO packets
    (these are the parts of reverted upstream 544d85de4dc2 that caused
    suspend/resume regressions);
  - no unbounded retry, no change to qrtr_sendmsg()/ns.c;
  - no DTS change, no PDR/protection-domain, no FTRACE (kept out of this build
    so the QRTR handle is the only variable against v70).

Expected serial observations:
  1. "qrtr: HELLO enqueue node=-1(0xffffffff) ..." -> AUTO node, broadcast dst
  2. "qrtr-smd: xmit len=20 rc=0"                 -> packet reached ep->xmit()
  3. "qrtr: HELLO xmit returned 0" + "qrtr-smd: HELLO 1/3 done, rc=0"
  4. any "qrtr: RX ..." line                      -> remote really answered
  5. "qrtr: RX ... node_nid=2" (or similar)       -> node table got populated

Interpretation rules (do not over-read a single line):
  rc=0                     -> local glink accepted; says nothing about the DSP
  -ETIMEDOUT               -> rx intent request timed out; H1/H2 not separable
  IRQ growth, no RX line   -> inbound arrived but was rejected before the trace
  RX line with node_nid>=0 -> a remote packet was accepted and a node assigned
  RX line absent, 3 shots  -> still not proof of H2; needs the a2 (net-id) run
EOF

echo "v72a1b build-only candidate ready: $OUTDIR"
