#!/usr/bin/env bash
# Build-only v73a recovery FIT package. This script never flashes a device.
#
# Kernel  : out/candidate-v73a-lpi-pinctrl/Image-mrr-w29.gz
#           (v70 baseline + bounded QRTR HELLO schedule + RX trace)
# Ramdisk : out/stable-v1/initramfs.img, used byte-identical (v61's own)
# DTB     : v71 protection-domain DTB, byte-identical to out/candidate-v71-pd
#
# boot, patch and userdata are never touched; only recovery and
# recovery_vbmeta images are produced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v73a-lpi-pinctrl"
STABLE="$ROOT/out/stable-v1"
readback="$ROOT/out/dualboot-readback"
tools="$ROOT/out/research/linux-on-arm-matepad11/tools/vendor"
mkbootimg="$tools/mkbootimg/mkbootimg.py"
unpack="$tools/mkbootimg/unpack_bootimg.py"
avbtool="$tools/avbtool/avbtool.py"
mkimage="$ROOT/build/u-boot-2026.10/tools/mkimage"
stock="$readback/recovery-current.img"
uboot="$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
dtb="$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"

for f in "$stock" "$uboot" "$mkimage" "$CANDIDATE/Image-mrr-w29.gz" \
         "$STABLE/initramfs.img" "$dtb"; do
  test -s "$f" || { echo "missing: $f (run scripts/build-candidate-v73a-lpi-pinctrl.sh first)" >&2; exit 1; }
done

out="$ROOT/out/dualboot-mrr-w29-v73a"
work="$out/recovery-work"
rm -rf "$out"
mkdir -p "$work/unpacked"
cp -f "$uboot" "$out/u-boot-mrr-w29.bin"

python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
gzip -9 -c "$uboot" > "$work/u-boot-mrr-w29.bin.gz"

cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT v73a";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel (v73a LPASS LPI pinctrl built-in)";
      data = /incbin/("$CANDIDATE/Image-mrr-w29.gz");
      type = "kernel";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* 0x91000000 sits inside MRR-W29's cdsp-secure-heap reservation
       * (0x8e100000..0x926fffff); bootm would overwrite that carveout while
       * decompressing, which produced "reserved memory failed" plus an RCU
       * stall in earlier candidates. */
      load = <0xa0000000>;
      entry = <0xa0000000>;
      hash-1 { algo = "sha256"; };
    };
    ramdisk {
      description = "MRR-W29 Linux initramfs (stable-v1, unmodified)";
      data = /incbin/("$STABLE/initramfs.img");
      type = "ramdisk";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* The first DRAM bank holds the continuous splash reservation. */
      load = <0xc0000000>;
      hash-1 { algo = "sha256"; };
    };
    fdt {
      description = "MRR-W29 Linux device tree (v57 capture graph)";
      data = /incbin/("$dtb");
      type = "flat_dt";
      arch = "arm64";
      compression = "none";
      load = <0x96000000>;
      hash-1 { algo = "sha256"; };
    };
  };

  configurations {
    default = "conf-1";
    conf-1 {
      description = "MRR-W29 Linux v73a";
      kernel = "kernel";
      ramdisk = "ramdisk";
      fdt = "fdt";
      hash-1 { algo = "sha256"; };
    };
  };
};
EOF
"$mkimage" -f "$work/linux.its" "$work/linux.fit" >/dev/null

fit_size=$(stat -c %s "$work/linux.fit")
fit_offset=$((0x02000000))
recovery_size=$((96*1024*1024))
test "$((fit_offset + fit_size))" -lt "$recovery_size" || {
  echo "FIT exceeds recovery partition: offset=$fit_offset size=$fit_size" >&2; exit 1;
}
test "$fit_size" -le "$((0x4000 * 4096))" || {
  echo "FIT exceeds U-Boot recovery read window: size=$fit_size" >&2; exit 1;
}

cp "$stock" "$out/recovery-mrr-w29.img"

python3 "$mkbootimg" \
  --kernel "$work/u-boot-mrr-w29.bin.gz" \
  --ramdisk "$work/unpacked/ramdisk" \
  --dtb "$work/unpacked/dtb" \
  --recovery_dtbo "$work/unpacked/recovery_dtbo" \
  --pagesize 4096 --header_version 2 --base 0 \
  --kernel_offset 0x00008000 --ramdisk_offset 0x02000000 \
  --dtb_offset 0x01f00000 --tags_offset 0x00000100 \
  --os_version 11.0.0 --os_patch_level 2020-11 \
  --cmdline 'earlycon=msm_geni_serial,0x998000 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm androidboot.selinux=enforce unmovable_isolate1=2:256M,3:312M,4:348M buildvariant=user' \
  --output "$work/recovery-header.img"
test "$(stat -c %s "$work/recovery-header.img")" -le "$recovery_size"
dd if="$work/recovery-header.img" of="$out/recovery-mrr-w29.img" bs=1M count=96 conv=notrunc status=none

dd if="$work/linux.fit" of="$out/recovery-mrr-w29.img" bs=1M seek=$((fit_offset / 1048576)) conv=notrunc status=none
cmp -n "$fit_size" <(dd if="$out/recovery-mrr-w29.img" bs=1M skip=$((fit_offset / 1048576)) count=$(((fit_size + 1048575) / 1048576)) 2>/dev/null) "$work/linux.fit" || {
  echo "embedded FIT verification failed" >&2
  exit 1
}

python3 "$avbtool" make_vbmeta_image --flags 2 --padding_size 1048576 \
  --output "$out/recovery_vbmeta-mrr-w29-unlocked.img" >/dev/null

(cd "$out" && sha256sum recovery-mrr-w29.img recovery_vbmeta-mrr-w29-unlocked.img \
  > DUALBOOT-SHA256SUMS)
printf 'FIT offset: 0x%x (%d) size: %d bytes\n' "$fit_offset" "$fit_offset" "$fit_size" > "$out/DUALBOOT-MANIFEST.txt"
printf 'kernel    : %s\n' "$(sha256sum "$CANDIDATE/Image-mrr-w29.gz" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'dtb       : %s (v71-pd, unmodified)\n' "$(sha256sum "$dtb" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'ramdisk   : %s (stable-v1, unmodified)\n' "$(sha256sum "$STABLE/initramfs.img" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"

cat > "$out/V73A-STATUS.txt" <<'EOF'
Recovery FIT v73a (build only; NOT flashed).

Exactly one functional variable versus v72b, and it is a CONFIG variable:
  CONFIG_PINCTRL_LPASS_LPI          m -> y
  CONFIG_PINCTRL_SM8250_LPASS_LPI   m -> y
Kernel source, DTB, ramdisk and bootargs are unchanged.

Why: this tablet has no /lib/modules/$(uname -r) and its nine shipped .ko
files are from an older vermagic and none of them load.  Anything built as
=m is therefore absent at runtime.  33c0000.pinctrl had no driver, so
rxmacro/txmacro could not resolve rx-swr-active-state / tx-swr-active-state
and both SoundWire controllers stayed in devices_deferred.

Acceptance is layered, do not collapse the layers:
  L1  33c0000.pinctrl binds a driver (success is silent; check that it is
      gone from /sys/kernel/debug/devices_deferred and that
      /sys/bus/platform/devices/33c0000.pinctrl/driver exists)
  L2  3210000/3230000 leave devices_deferred; rxmacro/txmacro probe
  L3  wcd9380 appears under /sys/bus/sdw/devices  <- bonus, NOT a precondition

Expected new coupling (read this before judging a failure):
  the LPI pinctrl node takes "core"/"audio" from q6afe-clocks
  (102 = LPASS_HW_MACRO_VOTE, 103 = LPASS_HW_DCODEC_VOTE).  Any mux write
  goes pm_runtime_resume -> clk_prepare_enable -> q6afe_vote_lpass_core_hw().
  txmacro enables the same two clocks in its own probe.  So v73a is the first
  build that actually exercises the AFE vote path.

Log signatures:
  "AFE failed to vote (3)" or "(4)"  MACRO/DCODEC vote rejected or timed out
                                     (TIMEOUT_MS = 3000, serialised on
                                     afe->lock); pinctrl mux will fail with it
  "Invalid clk specifier"            q6afe-clocks rejected the 2-cell spec
  pinctrl probe defers silently      q6afe-clocks not up yet (it only appears
                                     after audio_pd reaches UP)
  no "PDR: Indication" line          the v72b PDR chain regressed; stop here

Still untouched: q6afe.c beyond the 0015 vote fix, mrr-kona.c, WCD938x
driver, SoundWire driver source, AW88262, DTB, remoteproc, ADSP firmware.

Collect: dmesg (console=tty0 loglevel=4 means pr_info never reaches the
serial port, so dump to /tmp first), /sys/kernel/debug/devices_deferred,
/proc/asound/cards.  Rollback: out/dualboot-mrr-w29-v61/.
EOF
echo "built recovery FIT v73a: $out"
