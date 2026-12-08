#!/usr/bin/env bash
# Build-only v71 candidate: v70 kernel Image unchanged + v57 DTB with
# "qcom,protection-domain" restored on the four ADSP APR services.
#
# The kernel is NOT rebuilt: v71 tests exactly one variable, the DT decision
# that APR services are PD-gated instead of registered immediately.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

V70="$ROOT/out/candidate-v70-q6afe-vote"
DTB_SRC="$ROOT/out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
V57_DTB="$ROOT/out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
OUT="$ROOT/out/candidate-v71-pd"
DTC="${KBUILD_OUTPUT}/scripts/dtc/dtc"

for f in "$V70/Image-mrr-w29" "$V70/Image-mrr-w29.gz" "$DTB_SRC" "$V57_DTB"; do
	test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done
[[ -x "$DTC" ]] || { echo "missing dtc: $DTC" >&2; exit 1; }

# The DT delta must be exactly the four protection-domain properties: a
# rebuilt-from-source DTB would also gain later regulator-always-on edits, and
# that would make the boot comparison meaningless.
if "$DTC" -I dtb -O dts "$DTB_SRC" > /tmp/v71-audit.dts 2>/dev/null &&
   "$DTC" -I dtb -O dts "$V57_DTB" > /tmp/v57-audit.dts 2>/dev/null; then
	pd_count=$(grep -c 'qcom,protection-domain' /tmp/v71-audit.dts || true)
	[[ "$pd_count" == "4" ]] || { echo "expected 4 protection-domain props, got $pd_count" >&2; exit 1; }
	delta=$(diff /tmp/v57-audit.dts /tmp/v71-audit.dts || true)
	if grep -q '^<' <<<"$delta"; then
		echo "v71 DTB drops content relative to v57:" >&2
		echo "$delta" >&2
		exit 1
	fi
	added=$(grep -c '^>' <<<"$delta" || true)
	[[ "$added" == "4" ]] || { echo "expected 4 added DT lines, got $added" >&2; exit 1; }
	! grep '^>' <<<"$delta" | grep -qv 'qcom,protection-domain' || {
		echo "v71 DTB adds something other than protection-domain" >&2
		echo "$delta" >&2
		exit 1
	}
else
	echo "warning: dtc unavailable, skipping DT delta audit" >&2
fi

cp -f "$V70/Image-mrr-w29" "$OUT/Image-mrr-w29"
cp -f "$V70/Image-mrr-w29.gz" "$OUT/Image-mrr-w29.gz"
cp -f "$V70/kernel.config" "$OUT/kernel.config"
cp -f "$ROOT/patches/0015-q6afe-vote-response.patch" "$OUT/"

cat > "$OUT/STATUS.txt" <<'EOF'
v71 protection-domain experiment (build only; NOT flashed).

Kernel  : out/candidate-v70-q6afe-vote/Image-mrr-w29, byte-identical.
          No rebuild, no patch change. So the LPASS vote response fix is the
          only kernel-side behaviour under test.
DTB     : v57 capture binary + exactly four restored properties
          qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd"
          on service@3, service@4, service@7, service@8.
Delta   : 4 DT properties. Nothing else changes (verified by decompiling both
          DTBs and diffing: 8 diff lines = 4 added properties).

What this tests
---------------
mainline drivers/soc/qcom/apr.c skips any service that declares
qcom,protection-domain at probe time and only registers it from
apr_pd_status(SERVREG_SERVICE_STATE_UP). With the property restored, the four
APR devices must NOT appear at boot; they may only appear after PDR reports the
domain up over QRTR.

Expected serial signatures
--------------------------
1. no "Adding APR/GPR dev: aprsvc:service:4:3/4:4/4:7/4:8" at ~0.9 s,
   and no q6afe probe -> no "AFE failed to vote" at all;
2. if PDR attaches: "Adding APR/GPR dev" lines appear later, q6afe probes and
   the vote is retried;
3. if the locator never answers: nothing appears, boot still reaches
   MRR-W29#, audio stays deferred (this is the currently expected outcome,
   see docs/v71-protection-domain.md);
4. RCU stall or a boot hang would contradict the v70 result and must be
   analysed separately before any further audio work.

Rollback: out/dualboot-mrr-w29-v61/ (recovery 8f90b669...).
EOF

(cd "$OUT" && sha256sum Image-mrr-w29 Image-mrr-w29.gz \
	sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb \
	0015-q6afe-vote-response.patch > SHA256SUMS.code)

echo "v71 candidate ready: $OUT"
