#!/usr/bin/env bash
# Build-only v70 candidate: v61 kernel baseline + LPASS vote response fix.
#
# Baseline choice (documented in docs/v70-q6afe-vote.md):
#   * kernel source  : 7.2.0 @ 71f4068cb (the commit v61's kernel was built
#                      from), sound/soc/qcom restored to pristine upstream
#   * kernel config  : out/stable-v1/kernel.config (the exact v61 config)
#   * patches        : only the four persistent non-audio patches plus
#                      0015-q6afe-vote-response.patch
#   * DTB            : v57 original binary (the only DT that enables the
#                      rx/tx/va macros, and therefore the only way the vote
#                      path is reachable).  Hash is recorded in the output.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

Q6AFE="$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c"
BASE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DTB_SRC="$ROOT/out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
OUTDIR="$ROOT/out/candidate-v70-q6afe-vote"
LOG="${BUILD_LOG:-$ROOT/logs/build-audio-vote-v70.log}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

[[ -f "$Q6AFE" ]] || { echo "missing kernel source: $Q6AFE" >&2; exit 1; }
[[ -s "$BASE_CONFIG" ]] || { echo "missing v61 kernel config: $BASE_CONFIG" >&2; exit 1; }
[[ -s "$DTB_SRC" ]] || { echo "missing v57 DTB: $DTB_SRC" >&2; exit 1; }

echo "==> baseline source: $(git -C "$KERNEL_SRC" rev-parse --short HEAD) on branch $(git -C "$KERNEL_SRC" branch --show-current)"

# The tree must not carry any of the retired/experimental vote hacks.  A stale
# leftover would make this candidate's diagnostics false.
for marker in "vote_client_handle" "rejected; continuing" "unavailable; continuing" \
              "mrr-lpass-preconfigured" "vote answered with status"; do
  if grep -q "$marker" "$Q6AFE" 2>/dev/null; then
    echo "error: q6afe.c still carries a retired hack marker: $marker" >&2
    echo "restore it first: git -C \"$KERNEL_SRC\" checkout -- sound/soc/qcom/" >&2
    exit 1
  fi
done

# Only the persistent non-audio patches plus the vote fix.
SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

grep -q "afe->vote_result" "$Q6AFE" || {
  echo "error: 0015-q6afe-vote-response.patch is not applied" >&2; exit 1;
}
grep -q "vote response too short" "$Q6AFE" || {
  echo "error: payload length check missing from q6afe.c" >&2; exit 1;
}
# The unproven basic-response vote branch must NOT be present.
if grep -q "AFE_CMD_REMOTE_LPASS_CORE_HW_VOTE_REQUEST:" <(sed -n '/case APR_BASIC_RSP_RESULT/,/^	}/p' "$Q6AFE"); then
  echo "error: an unproven vote branch was added inside APR_BASIC_RSP_RESULT" >&2; exit 1;
fi

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUTDIR"
cd "$KERNEL_SRC"

# Start from the exact v61 config so the boot comparison is meaningful.
cp -f "$BASE_CONFIG" "$KBUILD_OUTPUT/.config"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig >/dev/null
cp -f "$KBUILD_OUTPUT/.config" "$OUTDIR/kernel.config"
diff -u "$BASE_CONFIG" "$OUTDIR/kernel.config" > "$OUTDIR/kernel.config.diff" || true

cfg="$KBUILD_OUTPUT/.config"
grep -q '^CONFIG_SND_SOC_QDSP6_AFE=y$' "$cfg" || { echo 'Q6AFE is not built in' >&2; exit 1; }
grep -q '^CONFIG_SND_SOC_LPASS_VA_MACRO=y$' "$cfg" || { echo 'VA macro is not built in' >&2; exit 1; }
grep -q '^CONFIG_SND_SOC_LPASS_RX_MACRO=y$' "$cfg" || { echo 'RX macro is not built in' >&2; exit 1; }
grep -q '^CONFIG_SND_SOC_LPASS_TX_MACRO=y$' "$cfg" || { echo 'TX macro is not built in' >&2; exit 1; }

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image 2>&1 | tee "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
[[ -s "$IMAGE" ]] || { echo 'v70 build did not produce Image' >&2; exit 1; }

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
cp -f "$ROOT/patches/0015-q6afe-vote-response.patch" "$OUTDIR/"
cp -f "$Q6AFE" "$OUTDIR/q6afe.c"
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
          "$OUTDIR/0015-q6afe-vote-response.patch" > "$OUTDIR/SHA256SUMS"
cat > "$OUTDIR/STATUS.txt" <<'EOF'
v70 LPASS vote protocol fix (build only; not flashed).

Kernel = 7.2.0 (v61 baseline commit) + 0015-q6afe-vote-response.patch only.
The four persistent non-audio patches (battery, simpledrm/sysfb) still apply;
no TDM, routing, SoundWire, WCD938x or AW88262 change is included.

Patch content, aligned with upstream f3c7bee984aa
("ASoC: qcom: qdsp6: q6afe: fix clk vote response type mismatch"):
  - struct q6afe gains vote_result;
  - the dedicated vote response is parsed as one u32 client handle instead of
    an aprv2_ibasic_rsp_result_t (the old code read res->status out of bounds);
  - payload shorter than 4 bytes is reported and fails the waiter immediately
    instead of hanging until the 3 s APR timeout;
  - q6afe_vote_lpass_core_hw rejects a NULL client_handle, zeroes it up front
    and returns the handle stored by the callback.

Deliberately NOT included: ADSP readiness gating (v69's 0013, which caused the
RCU stall), the basic-response vote branch (unproven, may double-wake the
waiter), SSR cleanup, any DTS change.

Expected serial observations:
  - no "AFE failed to vote (3)" / "Failed to prepare clk 'core': -110";
    or the real DSP status is printed and probing stops there;
  - no 3 s gap between vote attempts;
  - va_macro no longer times out with -110 if the vote now succeeds.
EOF
echo "v70 build-only candidate ready: $OUTDIR"
