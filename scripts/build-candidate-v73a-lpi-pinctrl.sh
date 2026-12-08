#!/usr/bin/env bash
# Build-only v73a candidate: v72b kernel source UNCHANGED, with exactly two
# Kconfig symbols flipped from =m to =y:
#
#   CONFIG_PINCTRL_LPASS_LPI=y          (shared LPI pinctrl library)
#   CONFIG_PINCTRL_SM8250_LPASS_LPI=y   (SM8250 LPI pinctrl driver)
#
# Reason: this tablet has no /lib/modules/$(uname -r) and no working module
# loader for the shipped .ko files, so anything built as =m is effectively
# absent.  33c0000.pinctrl therefore has no driver, rxmacro/txmacro cannot
# resolve rx-swr-active-state / tx-swr-active-state, and both SoundWire
# controllers stay deferred forever.
#
# Nothing else changes: DTB is the v71 protection-domain DTB byte for byte,
# q6afe keeps only the 0015 vote fix, 0017 (QRTR/PDR tracing) stays applied so
# the observation points are identical to v72b.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0017-qrtr-pdr-v72b.patch"
BASE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DTB_SRC="$ROOT/out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
OUTDIR="$ROOT/out/candidate-v73a-lpi-pinctrl"
LOG="${BUILD_LOG:-$ROOT/logs/build-v73a-lpi-pinctrl.log}"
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

# ---- v72b source state must be intact (v73a changes CONFIG only) ------------
grep -q "qrtr_endpoint_send_hello" "$Q/af_qrtr.c" || { echo 'hello helper missing' >&2; exit 1; }
shots=$(grep -E '^#define QRTR_DIAG_HELLO_SHOTS' "$Q/smd.c" | awk '{print $3}')
[[ "$shots" == "1" ]] || { echo "error: HELLO shot count is '$shots', expected 1" >&2; exit 1; }
grep -q "PDR: v72b lookup added" "$KERNEL_SRC/drivers/soc/qcom/pdr_interface.c" || {
	echo 'error: PDR tracing missing' >&2; exit 1
}
grep -q "afe->vote_result" "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" || {
	echo "error: 0015 vote fix is not applied" >&2; exit 1
}
removed=$(git -C "$KERNEL_SRC" diff -- net/qrtr drivers/soc/qcom/pdr_interface.c | grep -c '^-[^-]' || true)
[[ "$removed" == "0" ]] || { echo "error: diagnostic diff removes $removed lines" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUTDIR"
cd "$KERNEL_SRC"

# ---- the only functional change: two symbols =m -> =y ----------------------
cp -f "$BASE_CONFIG" "$KBUILD_OUTPUT/.config"
cfg="$KBUILD_OUTPUT/.config"

set_cfg_y() {
	local sym="$1"
	if grep -q "^CONFIG_${sym}=" "$cfg"; then
		sed -i "s/^CONFIG_${sym}=.*/CONFIG_${sym}=y/" "$cfg"
	elif grep -q "^# CONFIG_${sym} is not set" "$cfg"; then
		sed -i "s/^# CONFIG_${sym} is not set/CONFIG_${sym}=y/" "$cfg"
	else
		echo "CONFIG_${sym}=y" >> "$cfg"
	fi
}
set_cfg_y PINCTRL_LPASS_LPI
set_cfg_y PINCTRL_SM8250_LPASS_LPI

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig >/dev/null

# ---- post-olddefconfig assertions (never trust the input file) -------------
grep -q '^CONFIG_PINCTRL_LPASS_LPI=y$' "$cfg" || {
	echo 'error: PINCTRL_LPASS_LPI did not survive olddefconfig as =y' >&2
	grep -n 'PINCTRL_LPASS_LPI' "$cfg" >&2 || true
	exit 1
}
grep -q '^CONFIG_PINCTRL_SM8250_LPASS_LPI=y$' "$cfg" || {
	echo 'error: PINCTRL_SM8250_LPASS_LPI did not survive olddefconfig as =y' >&2
	grep -n 'PINCTRL_SM8250_LPASS_LPI' "$cfg" >&2 || true
	exit 1
}
for sym in PINCTRL_LPASS_LPI PINCTRL_SM8250_LPASS_LPI; do
	if grep -qE "^CONFIG_${sym}=m$" "$cfg"; then
		echo "error: ${sym} is still =m" >&2; exit 1
	fi
done
# A device with no module loader cannot use =m; the whole point is =y.
grep -q '^CONFIG_SND_SOC_WCD938X=y$' "$cfg" || { echo 'error: WCD938X baseline changed' >&2; exit 1; }
grep -q '^CONFIG_SOUNDWIRE_QCOM=y$' "$cfg" || { echo 'error: SOUNDWIRE_QCOM baseline changed' >&2; exit 1; }
if grep -q '^CONFIG_SND_SOC_MRR_KONA=y$' "$cfg"; then
	echo 'error: MRR_KONA crept into v73a; that belongs to v73b' >&2; exit 1
fi

cp -f "$cfg" "$OUTDIR/kernel.config"
diff -u "$BASE_CONFIG" "$OUTDIR/kernel.config" > "$OUTDIR/kernel.config.diff" || true

echo "==> config delta:"
grep -E '^[+-]CONFIG_PINCTRL_(SM8250_)?LPASS_LPI' "$OUTDIR/kernel.config.diff" || true

# A stale .ko from the previous =m build would make the post-build assertion
# lie about what this config actually produced.
rm -f "$KBUILD_OUTPUT/drivers/pinctrl/qcom/pinctrl-lpass-lpi.ko" \
      "$KBUILD_OUTPUT/drivers/pinctrl/qcom/pinctrl-sm8250-lpass-lpi.ko"

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image 2>&1 | tee "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
[[ -s "$IMAGE" ]] || { echo 'v73a build did not produce Image' >&2; exit 1; }

# ---- link assertion: the driver must be inside vmlinux, not a module -------
# vmlinux is objcopy-stripped, so query System.map instead of nm on vmlinux.
SYSMAP="$KBUILD_OUTPUT/System.map"
[[ -s "$SYSMAP" ]] || { echo "missing $SYSMAP" >&2; exit 1; }
grep -q " T lpi_pinctrl_probe$" "$SYSMAP" || {
	echo 'error: lpi_pinctrl_probe is not linked into vmlinux' >&2; exit 1
}
grep -q " [dDrR] sm8250_lpi_data$" "$SYSMAP" || {
	echo 'error: sm8250 LPI variant data not linked into vmlinux' >&2; exit 1
}
grep -q " [dDrR] sm8250_lpi_pins$" "$SYSMAP" || {
	echo 'error: sm8250 pin table not linked into vmlinux' >&2; exit 1
}
if compgen -G "$KBUILD_OUTPUT/drivers/pinctrl/qcom/*lpass-lpi*.ko" >/dev/null; then
	echo 'error: LPASS LPI pinctrl is still built as a module' >&2; exit 1
fi
echo "==> link check: lpi_pinctrl_probe + sm8250_lpi_data are built-in"

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
          "$OUTDIR/0017-qrtr-pdr-v72b.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v73a: LPASS LPI pinctrl built in (=y) on top of v72b. Build only, NOT flashed.

Single functional variable versus v72b:
  CONFIG_PINCTRL_LPASS_LPI          = m -> y
  CONFIG_PINCTRL_SM8250_LPASS_LPI   = m -> y
Everything else identical: same DTB (v71 protection-domain, byte for byte),
same 0015 vote fix, same 0017 QRTR/PDR tracing, same ramdisk.

Why: no /lib/modules/$(uname -r) on this tablet, so =m drivers never load.
33c0000.pinctrl had no driver -> rxmacro/txmacro could not resolve
rx-swr-active-state/tx-swr-active-state -> 3210000/3230000 deferred forever.

Known coupling, must be read carefully:
  the LPI pinctrl node takes its "core"/"audio" clocks from q6afe-clocks
  (ids 102 = LPASS_HW_MACRO_VOTE, 103 = LPASS_HW_DCODEC_VOTE).  Any mux write
  does pm_runtime_resume -> clk_prepare_enable -> q6afe_vote_lpass_core_hw().
  So v73a unavoidably exercises the AFE vote path for the first time.

Read on the wire (in order):
  "PDR: Indication received ... state: 0x1fffffff"  -> PD UP (v72b behaviour kept)
  q6afe-clock binds                                  -> no log, look at clk_summary
  pinctrl@33c0000 probe                              -> success is silent; absence
                                                         from devices_deferred is
                                                         the signal
  "AFE failed to vote (3)" / "(4)"                   -> MACRO/DCODEC vote failed,
                                                         pinctrl mux will fail too
  3210000/3230000 leaving devices_deferred           -> the actual acceptance test
  "wcd9380" under /sys/bus/sdw/devices               -> bonus, NOT required
EOF

echo "v73a build-only candidate ready: $OUTDIR"
