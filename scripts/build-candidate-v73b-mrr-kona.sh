#!/usr/bin/env bash
# Build-only v73b candidate: restore the MRR-Kona ASoC machine driver.
#
# v73a left the tablet with every audio component probed but no card at all:
#   /sys/bus/platform/devices/sound/compatible = "huawei,mrr-kona-snd"
# and the kernel only carried snd-sm8250 ("qcom,sm8250-sndcard").  Nothing
# matched, so no card, no DAI links, no codec .probe.
#
# Change set (deliberately tiny, see docs/v73b-preflight-audit.md):
#   1  sound/soc/qcom/mrr-kona.c        new file, 319 lines, byte-identical to
#                                       H:\matepad-linux\linux\sound\soc\qcom\
#                                       mrr-kona.c (sha256 a9b7d02a..3e68)
#   2  sound/soc/qcom/Kconfig           +config SND_SOC_MRR_KONA
#   3  sound/soc/qcom/Makefile          +2 lines, composite is mrr-kona.o ONLY
#   4  net/qrtr/smd.c                   HELLO_SHOTS 1 -> 0 plus the guard that
#                                       actually stops the send
#   5  kernel.config                    CONFIG_SND_SOC_MRR_KONA=y, asserted
#                                       after olddefconfig
#
# Why the Makefile must NOT list common.o/sdw.o:
#   the historical apply-mrr-kona-driver.py wrote
#       snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o
#   which only works for =m (one .ko resolves its own symbols).  With =y those
#   two objects are already inside snd-soc-qcom-common.o, so vmlinux would fail
#   with "multiple definition of 'qcom_snd_parse_of'".  This is a link error,
#   not a warning.
#
# Why HELLO_SHOTS = 0 alone is not enough:
#   qcom_smd_qrtr_hello_work() increments the counter and sends FIRST, then
#   tests the counter, and probe() schedules the work unconditionally.  So the
#   single shot fires no matter what the macro says.  The guard in probe() is
#   the actual switch; being a compile-time constant it disappears entirely.
#
# Untouched on purpose: DTB, PDR, APR, q6afe (beyond the 0015 vote fix),
# q6asm, q6adm, SoundWire, WCD938x, txmacro/rxmacro, AW88262, LPASS clocks.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0017-qrtr-pdr-v72b.patch"
# Adopt the config that v73a actually booted, so the only delta is MRR_KONA.
BASE_CONFIG="$ROOT/out/candidate-v73a-lpi-pinctrl/kernel.config"
STABLE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DRIVER_SRC="$ROOT/linux/sound/soc/qcom/mrr-kona.c"
DRIVER_SHA="99f1cbbd3503bb9da83e0348805beb1aac2672d6755afb27d1f97a7dfb7202be"
DTB_SRC="$ROOT/out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
OUTDIR="$ROOT/out/candidate-v73b-mrr-kona"
LOG="${BUILD_LOG:-$ROOT/logs/build-v73b-mrr-kona.log}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

[[ -s "$DIAG_PATCH" ]]   || { echo "missing diagnostic patch: $DIAG_PATCH" >&2; exit 1; }
[[ -s "$BASE_CONFIG" ]]  || { echo "missing v73a config: $BASE_CONFIG" >&2; exit 1; }
[[ -s "$STABLE_CONFIG" ]]|| { echo "missing v61 config: $STABLE_CONFIG" >&2; exit 1; }
[[ -s "$DRIVER_SRC" ]]   || { echo "missing MRR driver source: $DRIVER_SRC" >&2; exit 1; }
[[ -s "$DTB_SRC" ]]      || { echo "missing v71 DTB: $DTB_SRC" >&2; exit 1; }

echo "==> source: $(git -C "$KERNEL_SRC" rev-parse --short HEAD) on $(git -C "$KERNEL_SRC" branch --show-current)"

SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

if git -C "$KERNEL_SRC" apply --reverse --check "$DIAG_PATCH" 2>/dev/null; then
  echo "==> already applied: $(basename "$DIAG_PATCH")"
else
  git -C "$KERNEL_SRC" apply "$DIAG_PATCH"
  echo "==> applied: $(basename "$DIAG_PATCH")"
fi

# ---- v73a source state must be intact --------------------------------------
Q="$KERNEL_SRC/net/qrtr"
grep -q "qrtr_endpoint_send_hello" "$Q/af_qrtr.c" || { echo 'hello helper missing' >&2; exit 1; }
grep -q "PDR: v72b lookup added" "$KERNEL_SRC/drivers/soc/qcom/pdr_interface.c" || {
	echo 'error: PDR tracing missing' >&2; exit 1
}
grep -q "afe->vote_result" "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" || {
	echo "error: 0015 vote fix is not applied" >&2; exit 1
}
# Only deletions allowed in the diagnostic surface: this candidate adds code,
# it never removes an observation point.
removed=$(git -C "$KERNEL_SRC" diff -- net/qrtr drivers/soc/qcom/pdr_interface.c \
	| grep -c '^-[^-]' || true)
[[ "$removed" == "0" ]] || {
	echo "error: diagnostic diff removes $removed lines; expected v72b/v73a tracing intact" >&2
	git -C "$KERNEL_SRC" diff -- net/qrtr drivers/soc/qcom/pdr_interface.c >&2
	exit 1
}

# ---- 1..4: install driver, Kconfig, Makefile, QRTR guard -------------------
python3 - "$KERNEL_SRC" "$DRIVER_SRC" "$DRIVER_SHA" <<'PY'
import hashlib
import sys
from pathlib import Path

kernel = Path(sys.argv[1])
driver_src = Path(sys.argv[2])
driver_sha = sys.argv[3]

# ---- 1: machine driver, byte-identical copy -------------------------------
dst = kernel / "sound/soc/qcom/mrr-kona.c"
dst.write_bytes(driver_src.read_bytes())
got = hashlib.sha256(dst.read_bytes()).hexdigest()
if got != driver_sha:
    raise SystemExit(f"MRR driver copy mismatch: {got} != {driver_sha}")
print(f"==> installed mrr-kona.c ({dst.stat().st_size} bytes, sha256 {got[:8]}..)")

# ---- 2: Kconfig -----------------------------------------------------------
kconfig = kernel / "sound/soc/qcom/Kconfig"
text = kconfig.read_text()
block = """config SND_SOC_MRR_KONA
\ttristate "Huawei MRR-W29 Kona audio machine driver"
\tdepends on QCOM_APR && SOUNDWIRE
\tdepends on COMMON_CLK
\tselect SND_SOC_QDSP6
\tselect SND_SOC_QCOM_COMMON
\tselect SND_SOC_QCOM_SDW
\thelp
\t  MRR-W29 machine parameters for the mainline Q6/ASoC transport.

"""
if "config SND_SOC_MRR_KONA" in text:
    print("==> Kconfig: SND_SOC_MRR_KONA already present")
else:
    anchor = "config SND_SOC_X1E80100\n"
    if anchor not in text:
        raise SystemExit("Kconfig anchor 'config SND_SOC_X1E80100' not found")
    kconfig.write_text(text.replace(anchor, block + anchor, 1))
    print("==> Kconfig: inserted SND_SOC_MRR_KONA before SND_SOC_X1E80100")

# ---- 3: Makefile, composite must be mrr-kona.o alone ----------------------
makefile = kernel / "sound/soc/qcom/Makefile"
text = makefile.read_text()
composite = "snd-soc-mrr-kona-y := mrr-kona.o\n"
if "snd-soc-mrr-kona-y" in text:
    # Rewrite in place: a leftover "common.o sdw.o" from the =m era would make
    # vmlinux fail to link, so never trust what is already there.
    out = []
    for line in text.splitlines(keepends=True):
        if line.lstrip().startswith("snd-soc-mrr-kona-y"):
            continue
        if line.lstrip().startswith("# Keep the shared helpers"):
            continue
        out.append(line)
    text = "".join(out)
    text = text.replace("snd-soc-sm8250-y := sm8250.o\n",
                        "snd-soc-sm8250-y := sm8250.o\n" + composite, 1)
    makefile.write_text(text)
    print("==> Makefile: replaced existing snd-soc-mrr-kona-y with mrr-kona.o only")
else:
    if "snd-soc-sm8250-y := sm8250.o\n" not in text:
        raise SystemExit("Makefile anchor 'snd-soc-sm8250-y := sm8250.o' not found")
    text = text.replace("snd-soc-sm8250-y := sm8250.o\n",
                        "snd-soc-sm8250-y := sm8250.o\n" + composite, 1)
    makefile.write_text(text)
    print("==> Makefile: added " + composite.strip())

text = makefile.read_text()
if "obj-$(CONFIG_SND_SOC_MRR_KONA)" not in text:
    anchor = "obj-$(CONFIG_SND_SOC_SM8250) += snd-soc-sm8250.o\n"
    if anchor not in text:
        raise SystemExit("Makefile anchor 'obj-$(CONFIG_SND_SOC_SM8250)' not found")
    text = text.replace(anchor, anchor + "obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o\n", 1)
    makefile.write_text(text)
    print("==> Makefile: added obj-$(CONFIG_SND_SOC_MRR_KONA)")

# ---- 4: stop the diagnostic HELLO ----------------------------------------
smd = kernel / "net/qrtr/smd.c"
text = smd.read_text()
before = text
text = text.replace('#define QRTR_DIAG_HELLO_SHOTS\t\t1\n',
                    '#define QRTR_DIAG_HELLO_SHOTS\t\t0\n', 1)
if text == before:
    if '#define QRTR_DIAG_HELLO_SHOTS\t\t0\n' in text:
        print("==> smd.c: HELLO_SHOTS already 0")
    else:
        raise SystemExit("could not set QRTR_DIAG_HELLO_SHOTS to 0")

old_probe = (
    "\tINIT_DELAYED_WORK(&qdev->hello_work, qcom_smd_qrtr_hello_work);\n"
    "\tschedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);\n"
)
new_probe = (
    "\tINIT_DELAYED_WORK(&qdev->hello_work, qcom_smd_qrtr_hello_work);\n"
    "\t/* v73b: the counter in qcom_smd_qrtr_hello_work() is only tested\n"
    "\t * after a send, so this guard is the real switch.  With SHOTS == 0\n"
    "\t * the compiler drops the whole block and no work is ever queued;\n"
    "\t * scheduling first and returning inside the work would still emit\n"
    "\t * one HELLO and make the DSP replay all eight NEW_SERVER packets.\n"
    "\t */\n"
    "\tif (QRTR_DIAG_HELLO_SHOTS)\n"
    "\t\tschedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);\n"
)
if old_probe in text:
    text = text.replace(old_probe, new_probe, 1)
    print("==> smd.c: HELLO scheduling guarded by QRTR_DIAG_HELLO_SHOTS")
elif "if (QRTR_DIAG_HELLO_SHOTS)\n\t\tschedule_delayed_work" in text:
    print("==> smd.c: HELLO guard already present")
else:
    raise SystemExit("could not guard schedule_delayed_work() in qcom_smd_qrtr_probe")
smd.write_text(text)
PY

# ---- source-level assertions on the four edits -----------------------------
K="$KERNEL_SRC/sound/soc/qcom"
grep -qx 'snd-soc-mrr-kona-y := mrr-kona.o' "$K/Makefile" || {
	echo 'error: composite line is not exactly "snd-soc-mrr-kona-y := mrr-kona.o"' >&2
	grep -n 'mrr-kona' "$K/Makefile" >&2; exit 1
}
if grep -E '^snd-soc-mrr-kona-y.*(common\.o|sdw\.o)' "$K/Makefile"; then
	echo 'error: composite pulls in common.o/sdw.o; =y would hit "multiple definition"' >&2
	exit 1
fi
grep -q '^obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o$' "$K/Makefile" || {
	echo 'error: obj-$(CONFIG_SND_SOC_MRR_KONA) line missing' >&2; exit 1
}
[[ $(grep -c '^config SND_SOC_MRR_KONA$' "$K/Kconfig") == "1" ]] || {
	echo 'error: SND_SOC_MRR_KONA must appear exactly once in Kconfig' >&2; exit 1
}
[[ $(sha256sum "$K/mrr-kona.c" | awk '{print $1}') == "$DRIVER_SHA" ]] || {
	echo 'error: installed mrr-kona.c checksum drifted' >&2; exit 1
}
shots=$(grep -E '^#define QRTR_DIAG_HELLO_SHOTS' "$Q/smd.c" | awk '{print $3}')
[[ "$shots" == "0" ]] || { echo "error: HELLO shot count is '$shots', expected 0" >&2; exit 1; }

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUTDIR"
cd "$KERNEL_SRC"

# ---- 5: config ------------------------------------------------------------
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
set_cfg_y SND_SOC_MRR_KONA

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig >/dev/null

# ---- post-olddefconfig assertions (never trust the input file) -------------
grep -q '^CONFIG_SND_SOC_MRR_KONA=y$' "$cfg" || {
	echo 'error: SND_SOC_MRR_KONA did not survive olddefconfig as =y' >&2
	grep -n 'MRR_KONA' "$cfg" >&2 || echo '  (symbol absent: Kconfig entry not visible)' >&2
	exit 1
}
if grep -qE '^CONFIG_SND_SOC_MRR_KONA=m$' "$cfg"; then
	echo 'error: SND_SOC_MRR_KONA is =m; this tablet has no module loader' >&2; exit 1
fi
for sym in SND_SOC_QCOM_COMMON SND_SOC_QCOM_SDW SND_SOC_QDSP6 QCOM_APR \
           SOUNDWIRE SND_SOC_WCD938X SOUNDWIRE_QCOM SND_SOC_QCOM_OFFLOAD_UTILS \
           PINCTRL_LPASS_LPI PINCTRL_SM8250_LPASS_LPI; do
	grep -q "^CONFIG_${sym}=y$" "$cfg" || {
		echo "error: ${sym} is not =y; the MRR composite assumed the built-in build" >&2
		grep -n "${sym}" "$cfg" >&2 || true
		exit 1
	}
done

cp -f "$cfg" "$OUTDIR/kernel.config"
diff -u "$BASE_CONFIG" "$OUTDIR/kernel.config" > "$OUTDIR/kernel.config.diff" || true
diff -u "$STABLE_CONFIG" "$OUTDIR/kernel.config" > "$OUTDIR/kernel.config.vs-stable.diff" || true

echo "==> config delta vs v73a:"
grep -E '^[+-]CONFIG_' "$OUTDIR/kernel.config.diff" || echo '  (none)'

# ---- stale artefacts from the v69 =m build -------------------------------
# ~/matepad-linux-build/sound/soc/qcom still holds snd-soc-mrr-kona.ko/.o from
# the module era.  They do not participate in this build, but a surviving .ko
# would make the "no module was produced" assertion below lie.
rm -f "$KBUILD_OUTPUT/sound/soc/qcom/snd-soc-mrr-kona.ko" \
      "$KBUILD_OUTPUT/sound/soc/qcom/snd-soc-mrr-kona.o" \
      "$KBUILD_OUTPUT/sound/soc/qcom/snd-soc-mrr-kona.mod" \
      "$KBUILD_OUTPUT/sound/soc/qcom/snd-soc-mrr-kona.mod.c" \
      "$KBUILD_OUTPUT/sound/soc/qcom/snd-soc-mrr-kona.mod.o" \
      "$KBUILD_OUTPUT/sound/soc/qcom/.snd-soc-mrr-kona.ko.cmd" \
      "$KBUILD_OUTPUT/sound/soc/qcom/.snd-soc-mrr-kona.mod.cmd" \
      "$KBUILD_OUTPUT/sound/soc/qcom/.snd-soc-mrr-kona.mod.o.cmd" \
      "$KBUILD_OUTPUT/sound/soc/qcom/mrr-kona.o" \
      "$KBUILD_OUTPUT/sound/soc/qcom/.mrr-kona.o.cmd"

rm -rf "$OUTDIR/Image-mrr-w29" "$OUTDIR/Image-mrr-w29.gz"

make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image 2>&1 | tee "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
[[ -s "$IMAGE" ]] || { echo 'v73b build did not produce Image' >&2; exit 1; }

# ---- link assertions ------------------------------------------------------
# vmlinux is objcopy-stripped, so query System.map instead of nm on vmlinux.
SYSMAP="$KBUILD_OUTPUT/System.map"
[[ -s "$SYSMAP" ]] || { echo "missing $SYSMAP" >&2; exit 1; }
grep -q " t mrr_kona_platform_probe$" "$SYSMAP" || {
	echo 'error: mrr_kona_platform_probe is not linked into vmlinux' >&2; exit 1
}
grep -q " [dDrR] snd_mrr_kona_dt_match$" "$SYSMAP" || {
	echo 'error: snd_mrr_kona_dt_match is not linked into vmlinux' >&2; exit 1
}
grep -q " [dDbB] snd_mrr_kona_driver$" "$SYSMAP" || {
	echo 'error: snd_mrr_kona_driver is not linked into vmlinux' >&2; exit 1
}
# The exact failure mode the audit predicted: a composite that swallowed the
# shared helpers shows up as a duplicate qcom_snd_parse_of.
dup=$(grep -c " [tT] qcom_snd_parse_of$" "$SYSMAP" || true)
[[ "$dup" == "1" ]] || {
	echo "error: qcom_snd_parse_of defined $dup times in vmlinux (expected 1)" >&2
	grep -n " [tT] qcom_snd_parse_of$" "$SYSMAP" >&2; exit 1
}
if compgen -G "$KBUILD_OUTPUT/sound/soc/qcom/*mrr-kona*.ko" >/dev/null; then
	echo 'error: mrr-kona is still built as a module' >&2; exit 1
fi
echo "==> link check: mrr_kona_platform_probe built in, qcom_snd_parse_of unique"

# ---- source diff for the record ------------------------------------------
{
	git -C "$KERNEL_SRC" diff -- sound/soc/qcom/Kconfig sound/soc/qcom/Makefile \
		net/qrtr/smd.c
	git -C "$KERNEL_SRC" status --porcelain -- sound/soc/qcom/mrr-kona.c
	echo "---"
	echo "mrr-kona.c: $(wc -l < "$K/mrr-kona.c") lines, $(stat -c %s "$K/mrr-kona.c") bytes"
	echo "mrr-kona.c: $(sha256sum "$K/mrr-kona.c" | awk '{print $1}')"
} > "$OUTDIR/v73b-source.diff"

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
cp -f "$LOG" "$OUTDIR/build.log" 2>/dev/null || true
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/Image-mrr-w29.gz" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
          "$OUTDIR/0017-qrtr-pdr-v72b.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v73b: MRR-Kona machine driver restored, diagnostic QRTR HELLO disabled.
Build only, NOT flashed.

Single functional variable versus v73a:
  sound/soc/qcom/mrr-kona.c   new, 319 lines, byte-identical (sha256 a9b7d02a..3e68)
  CONFIG_SND_SOC_MRR_KONA     absent -> =y
  net/qrtr/smd.c              HELLO_SHOTS 1 -> 0 + guarded scheduling
Everything else identical: same DTB (v71 protection-domain, byte for byte),
same 0015 vote fix, same 0017 QRTR/PDR tracing, same ramdisk, same bootargs.

Why: v73a had every audio component probed but no card, because
/sys/bus/platform/devices/sound/compatible = "huawei,mrr-kona-snd" and the
only machine driver in the tree was snd-sm8250 ("qcom,sm8250-sndcard").
No match -> no card -> no DAI links -> wcd938x_soc_codec_probe never ran.

Read on the wire, in this order (each layer independent):
  L1  "MRR Kona machine: four-slot TDM at 6144000 Hz"   probe reached the end
  L2  /proc/asound/cards contains "Huawei MatePad Pro 10.8 2021 (MRR-W29)"
  L3  /sys/kernel/debug/asoc/<card>/ has MultiMedia1/2/3 and WCD Capture
  L4  "WCD Capture" dais list: wcd938x-sdw-tx, SDW Pin0, tx_macro_tx1

Cleanliness this candidate should buy (v73a had 1 HELLO and 4 ENOSPC lines):
  dmesg | grep -c "qrtr: HELLO"          -> 0
  dmesg | grep -c "idr_alloc failed"     -> 0
  dmesg | grep -c "Adding APR/GPR dev"   -> 4   (v73a printed 8)

Most likely new failure is wcd938x_soc_codec_probe, NOT the machine driver:
this is the first build where a card is instantiated, so the codec component
.probe runs for the first time (SoundWire slave init, EFUSE, three watchdog
IRQs, mbhc init) and link->init goes on to wcd_mbhc_start.  A non -ENOTSUPP
error there aborts card registration.  Diagnose by message, do not start
patching mrr-kona.c because a codec error appeared.

Collect first (console=tty0 loglevel=4, so pr_info never reaches serial):
  dmesg > /tmp/v73b.log
  cat /proc/asound/cards
  ls /sys/kernel/debug/asoc
  cat /sys/kernel/debug/devices_deferred
Rollback: out/dualboot-mrr-w29-v61/ (recovery 8f90b669..1eb0).
EOF

echo "v73b build-only candidate ready: $OUTDIR"
