#!/usr/bin/env bash
# Build-only v74f candidate: one 1 ms delay in the SoundWire runtime-resume.
#
# Single functional variable versus v73b, exactly one hunk:
#   drivers/soundwire/qcom.c  swrm_runtime_resume(): after
#                             clk_prepare_enable(ctrl->hclk) and before the
#                             self-clearing MCP_BUS_CTRL = CLK_START pulse,
#                             insert usleep_range(1000, 1100).
#
# Why this one (see docs/v74e-e3a2-dwell-alternation.md):
#   same boot, same binary, 12 resumes -> 7 connected / 5 "link failed to
#   connect".  Dwell time, FIFO occupancy and lost configuration are all ruled
#   out, so the failure is a timing race, not a missing recovery step.  The only
#   place where the driver gives the hardware no time at all is this one:
#   suspend gates hclk (qcom.c:1798), resume re-enables it (qcom.c:1714) and
#   writes the start pulse (qcom.c:1744) with zero delay in between.
#
# Untouched on purpose: DTS, IRQ trigger, COMP_CFG ordering, FIFO depth, the
# five init-only writes, T-2, the q6afe/PDR/QRTR diagnostics.  This build tests
# one hypothesis and is expected to be reverted if any resume still fails.
#
# This script never calls fastboot and never writes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DIAG_PATCH="$ROOT/patches/diag/0017-qrtr-pdr-v72b.patch"
SETTLE_PATCH="$ROOT/patches/diag/0018-swrm-resume-hclk-settle-v74f.patch"
# Adopt the config v73b actually booted, so the config delta of this candidate
# is provably EMPTY - the only variable must be the one hunk below.
BASE_CONFIG="$ROOT/out/candidate-v73b-mrr-kona/kernel.config"
STABLE_CONFIG="$ROOT/out/stable-v1/kernel.config"
DRIVER_SRC="$ROOT/linux/sound/soc/qcom/mrr-kona.c"
DRIVER_SHA="99f1cbbd3503bb9da83e0348805beb1aac2672d6755afb27d1f97a7dfb7202be"
DTB_SRC="$ROOT/out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
OUTDIR="$ROOT/out/candidate-v74f-hclk-settle"
LOG="${BUILD_LOG:-$ROOT/logs/build-v74f-hclk-settle.log}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

[[ -s "$DIAG_PATCH" ]]   || { echo "missing diagnostic patch: $DIAG_PATCH" >&2; exit 1; }
[[ -s "$BASE_CONFIG" ]]  || { echo "missing v73a config: $BASE_CONFIG" >&2; exit 1; }
[[ -s "$STABLE_CONFIG" ]]|| { echo "missing v61 config: $STABLE_CONFIG" >&2; exit 1; }
[[ -s "$DRIVER_SRC" ]]   || { echo "missing MRR driver source: $DRIVER_SRC" >&2; exit 1; }
[[ -s "$DTB_SRC" ]]      || { echo "missing v71 DTB: $DTB_SRC" >&2; exit 1; }

echo "==> source: $(git -C "$KERNEL_SRC" rev-parse --short HEAD) on $(git -C "$KERNEL_SRC" branch --show-current)"

# ---- normalise the tree back to the 0017 baseline --------------------------
# v73b rewrote HELLO_SHOTS 1 -> 0 and wrapped schedule_delayed_work() in a
# compile-time guard.  Both edits sit inside the context of 0017's hunks, so
# `git apply --reverse --check` no longer recognises the patch, the forward
# check fails too, and the build aborts with "patch does not apply".  Undo
# exactly those two edits here; the v73b step further down re-applies them, so
# the end state is byte-identical either way.  This is a normalisation, not a
# functional change.
python3 - "$KERNEL_SRC/net/qrtr/smd.c" <<'PY'
import re
import sys

path = sys.argv[1]
lines = open(path).readlines()
orig = list(lines)

for i, line in enumerate(lines):
    if re.match(r"^#define QRTR_DIAG_HELLO_SHOTS\s+0$", line):
        lines[i] = re.sub(r"0(\s*)$", r"1\1", line)

# Unwrap the v73b guard by line, not by regex: the comment block it inserted
# starts *after* INIT_DELAYED_WORK(), so a single-pass substitution that emits
# both lines duplicates INIT_DELAYED_WORK().  Keep the existing line, drop the
# comment + if, and leave exactly one schedule_delayed_work().
out = []
i = 0
hit = 0
while i < len(lines):
    if lines[i].startswith("\t/* v73b:"):
        j = i
        while j < len(lines) and "schedule_delayed_work(&qdev->hello_work" not in lines[j]:
            j += 1
        if j >= len(lines):
            raise SystemExit("guarded HELLO block is not terminated")
        out.append("\tschedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);\n")
        i = j + 1
        hit += 1
        continue
    out.append(lines[i])
    i += 1

if out != orig:
    open(path, "w").writelines(out)
    print(f"==> normalised smd.c to the 0017 baseline ({hit} guarded block(s) unwrapped)")
else:
    print("==> smd.c already at the 0017 baseline")
PY

SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

if git -C "$KERNEL_SRC" apply --reverse --check "$DIAG_PATCH" 2>/dev/null; then
  echo "==> already applied: $(basename "$DIAG_PATCH")"
else
  git -C "$KERNEL_SRC" apply "$DIAG_PATCH"
  echo "==> applied: $(basename "$DIAG_PATCH")"
fi

# ---- the one functional variable of v74f -----------------------------------
[[ -s "$SETTLE_PATCH" ]] || { echo "missing settle patch: $SETTLE_PATCH" >&2; exit 1; }
if git -C "$KERNEL_SRC" apply --reverse --check "$SETTLE_PATCH" 2>/dev/null; then
  echo "==> already applied: $(basename "$SETTLE_PATCH")"
else
  git -C "$KERNEL_SRC" apply "$SETTLE_PATCH"
  echo "==> applied: $(basename "$SETTLE_PATCH")"
fi

# Assert the hunk is the ONLY change in the whole soundwire driver: +10 lines,
# zero deletions, exactly one usleep_range, and it landed at the resume site.
SWSRC="$KERNEL_SRC/drivers/soundwire/qcom.c"
swdiff=$(git -C "$KERNEL_SRC" diff -- drivers/soundwire/qcom.c)
[[ -n "$swdiff" ]] || { echo 'error: qcom.c unchanged; settle patch did not land' >&2; exit 1; }
# numstat counts the blank line inside the added block; a `grep -c '^+[^+]'`
# does not, and silently reports 9.  Use the machine-readable count.
read -r sw_add sw_del _sw_file < <(git -C "$KERNEL_SRC" diff --numstat -- drivers/soundwire/qcom.c)
[[ "$sw_add" == "10" && "$sw_del" == "0" ]] || {
	echo "error: qcom.c diff is +$sw_add/-$sw_del, expected exactly +10/-0" >&2
	printf '%s\n' "$swdiff" >&2; exit 1
}
[[ $(printf '%s\n' "$swdiff" | grep -c '^@@') == "1" ]] || {
	echo 'error: more than one hunk in qcom.c; this candidate must be a single edit' >&2; exit 1
}
hunk=$(printf '%s\n' "$swdiff" | grep '^@@')
case "$hunk" in
	*"-1713,6 +1713,16"*) : ;;
	*) echo "error: hunk landed at unexpected offset: $hunk" >&2; exit 1 ;;
esac
[[ $(printf '%s\n' "$swdiff" | grep -c '^+.*usleep_range(1000, 1100);$') == "1" ]] || {
	echo 'error: expected exactly one added usleep_range(1000, 1100);' >&2; exit 1
}
[[ $(grep -c 'DIAG(v74f/T-1)' "$SWSRC") == "1" ]] || {
	echo 'error: v74f marker missing from qcom.c' >&2; exit 1
}
# Order check: the delay must be between the clock enable and the branch that
# issues the start pulse.  Compare source positions, do not trust line numbers.
en=$(grep -n 'clk_prepare_enable(ctrl->hclk);' "$SWSRC" | cut -d: -f1 | tail -1)
dl=$(grep -n 'usleep_range(1000, 1100);' "$SWSRC" | cut -d: -f1 | tail -1)
pulse=$(grep -n 'SWRM_MCP_BUS_CLK_START);' "$SWSRC" | cut -d: -f1 | tail -1)
[[ "$en" -lt "$dl" && "$dl" -lt "$pulse" ]] || {
	echo "error: wrong order clk=$en settle=$dl pulse=$pulse (need clk < settle < pulse)" >&2; exit 1
}
echo "==> settle hunk verified: +10/-0, clk@$en < settle@$dl < pulse@$pulse"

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

echo "==> config delta vs v73b:"
grep -E '^[+-]CONFIG_' "$OUTDIR/kernel.config.diff" || echo '  (none)'

# ---- the config must not move at all ---------------------------------------
# v74f tests one timing hypothesis.  If olddefconfig moved any symbol, the
# build would carry a second variable and the 8-cycle verdict would be void.
if [[ -s "$OUTDIR/kernel.config.diff" ]]; then
	echo 'error: kernel config drifted from v73b; v74f must change one hunk only' >&2
	cat "$OUTDIR/kernel.config.diff" >&2
	exit 1
fi
echo "==> config is byte-identical to v73b"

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
[[ -s "$IMAGE" ]] || { echo 'v74f build did not produce Image' >&2; exit 1; }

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
	echo "### the one functional variable of v74f ###"
	git -C "$KERNEL_SRC" diff -- drivers/soundwire/qcom.c
	echo
	echo "### v73b baseline state, unchanged ###"
	git -C "$KERNEL_SRC" diff -- sound/soc/qcom/Kconfig sound/soc/qcom/Makefile \
		net/qrtr/smd.c
	git -C "$KERNEL_SRC" status --porcelain -- sound/soc/qcom/mrr-kona.c
	echo "---"
	echo "mrr-kona.c: $(wc -l < "$K/mrr-kona.c") lines, $(stat -c %s "$K/mrr-kona.c") bytes"
	echo "mrr-kona.c: $(sha256sum "$K/mrr-kona.c" | awk '{print $1}')"
	echo "qcom.c:     $(sha256sum "$SWSRC" | awk '{print $1}')"
	echo "qcom.c:     $(wc -l < "$SWSRC") lines"
} > "$OUTDIR/v74f-source.diff"

cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB_SRC" "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
cp -f "$DIAG_PATCH" "$OUTDIR/"
cp -f "$SETTLE_PATCH" "$OUTDIR/"
cp -f "$LOG" "$OUTDIR/build.log" 2>/dev/null || true
sha256sum "$OUTDIR/Image-mrr-w29" \
          "$OUTDIR/Image-mrr-w29.gz" \
          "$OUTDIR/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
          "$OUTDIR/0017-qrtr-pdr-v72b.patch" \
          "$OUTDIR/0018-swrm-resume-hclk-settle-v74f.patch" > "$OUTDIR/SHA256SUMS"

cat > "$OUTDIR/STATUS.txt" <<'EOF'
v74f: ONE 1 ms delay before the SoundWire CLK_START pulse.
Build only, NOT flashed.

Single functional variable versus v73b, exactly one hunk in one file:
  drivers/soundwire/qcom.c  swrm_runtime_resume():
      clk_prepare_enable(ctrl->hclk);
  +   usleep_range(1000, 1100);          <- the entire candidate
      if (ctrl->clock_stop_not_supported) { ... }

Config is byte-identical to v73b, asserted: kernel.config.diff must be empty.
DTB, ramdisk, bootargs, IRQ trigger, COMP_CFG order, FIFO depth untouched.

Hypothesis under test (T-1):
  suspend gates hclk on every cycle (qcom.c:1798); resume re-enables it
  (qcom.c:1714) and writes the self-clearing CLK_START pulse (qcom.c:1744)
  with zero delay in between.  If that pulse races the un-gating of the clock
  domain it is dropped, COMP_STATUS bit0 never sets, and
  swrm_wait_for_frame_gen_enabled() times out -> "link failed to connect".
  Evidence: same boot, same binary, 12 resumes -> 7 connected / 5 failed.
  Dwell time, FIFO occupancy and lost configuration are already ruled out.

Pass criterion (agreed up front, no reinterpretation):
  8 consecutive real suspend->resume cycles, "link failed to connect" +0.
  ANY single failure = T-1 rejected, revert this candidate and stop.

One cycle, no dump / no register read / no clk_summary:
  D=/sys/devices/platform/soc@0/3230000.soundwire
  cat $D/power/runtime_status                  # expect suspended
  dmesg | grep -c "link failed to connect"     # L0
  echo on > $D/power/control; sleep 0.2
  cat $D/power/runtime_status                  # expect active
  dmesg | grep -c "link failed to connect"     # L1, must equal L0
  echo auto > $D/power/control
  while [ "$(cat $D/power/runtime_status)" != suspended ]; do sleep 0.2; done

Rollback (image): out/candidate-v73b-mrr-kona/Image-mrr-w29   (currently booted)
Rollback (source): git -C ~/matepad-linux-kernel apply -R \
    /mnt/h/matepad-linux/patches/diag/0018-swrm-resume-hclk-settle-v74f.patch
EOF

echo "v74f build-only candidate ready: $OUTDIR"
