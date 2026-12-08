#!/usr/bin/env bash
# Build-only v74f recovery FIT package. This script never flashes a device.
#
# Kernel  : out/candidate-v74f-hclk-settle/Image-mrr-w29.gz
#           (v73b + 1 ms hclk settle delay in swrm_runtime_resume)
# Ramdisk : out/stable-v1/initramfs.img, used byte-identical (v61's own)
# DTB     : v71 protection-domain DTB, byte-identical to out/candidate-v71-pd
#
# boot, patch and userdata are never touched; only recovery and
# recovery_vbmeta images are produced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v74f-hclk-settle"
# Keep the audited stable-v1 ramdisk as the default.  Speaker candidates can
# point this at a derived, explicitly named initramfs (for example one that
# carries the generated AW882xx ACF) without changing the baseline in place.
STABLE="${STABLE_INITRAMFS_ROOT:-$ROOT/out/stable-v1}"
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
  test -s "$f" || { echo "missing: $f (run scripts/build-candidate-v74f-hclk-settle.sh first)" >&2; exit 1; }
done

out="$ROOT/out/dualboot-mrr-w29-v74f"
work="$out/recovery-work"
rm -rf "$out"
mkdir -p "$work/unpacked"
cp -f "$uboot" "$out/u-boot-mrr-w29.bin"

python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
gzip -9 -c "$uboot" > "$work/u-boot-mrr-w29.bin.gz"

cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT v74f";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel (v74f hclk settle 1ms)";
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
      description = "MRR-W29 Linux initramfs (selected build input)";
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
      description = "MRR-W29 Linux v74f";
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
printf 'ramdisk   : %s (%s)\n' "$(sha256sum "$STABLE/initramfs.img" | awk '{print $1}')" \
  "$(basename "$STABLE") selected ramdisk" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"

cat > "$out/V74F-STATUS.txt" <<'EOF'
Recovery FIT v74f (build only; NOT flashed).

ONE functional variable versus v73b - the image that is currently booted:
  drivers/soundwire/qcom.c  swrm_runtime_resume():
      clk_prepare_enable(ctrl->hclk);
  +   usleep_range(1000, 1100);        <- the entire candidate
      if (ctrl->clock_stop_not_supported) { ... }

Config, DTB, ramdisk, bootargs, IRQ trigger, COMP_CFG order, FIFO depth and
the five init-only writes are all byte-identical to v73b.

Hypothesis (T-1): suspend gates hclk (qcom.c:1798), resume re-enables it
(qcom.c:1714) and issues the self-clearing CLK_START pulse (qcom.c:1744) with
no delay in between.  If the pulse races the un-gating of the clock domain it
is dropped, COMP_STATUS bit0 never sets, and wait_for_frame_gen times out ->
"link failed to connect".  Same boot, same binary, 12 resumes: 7 connected,
5 failed.  Dwell time, FIFO occupancy and lost configuration are ruled out.

Pass criterion, agreed before the build, no reinterpretation:
  8 consecutive real suspend->resume cycles, "link failed to connect" +0.
  ANY single failure = T-1 rejected: revert and stop, do not try T-2.

One cycle, no dump / no register read / no clk_summary:
  D=/sys/devices/platform/soc@0/3230000.soundwire
  cat $D/power/runtime_status                  # expect suspended
  dmesg | grep -c "link failed to connect"     # L0
  echo on > $D/power/control; sleep 0.2
  cat $D/power/runtime_status                  # expect active
  dmesg | grep -c "link failed to connect"     # L1, must equal L0
  echo auto > $D/power/control
  while [ "$(cat $D/power/runtime_status)" != suspended ]; do sleep 0.2; done

Do not also open the mixer, play audio or probe the card during the 8 cycles:
each of those takes its own runtime-PM reference and changes the resume count.

Rollback: out/dualboot-mrr-w29-v73b/ (currently booted).  Nothing else on the
device was written by this package.
EOF
echo "built recovery FIT v74f: $out"
