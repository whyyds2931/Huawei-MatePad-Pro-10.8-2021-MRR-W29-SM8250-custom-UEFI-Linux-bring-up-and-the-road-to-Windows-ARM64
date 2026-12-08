#!/usr/bin/env bash
# Build-only v69 recovery FIT packages. This script never flashes a device.
#
# Two packages from the same v69 kernel and initramfs, differing only in DTB:
#   v69a  audio-disabled DTB (v60 graph)  -> kernel/initramfs stability check
#   v69b  v57 capture-only DTB            -> q6afe ready/vote audio diagnosis
#
# boot, patch and userdata are never touched; only recovery + recovery_vbmeta
# images are produced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v69-q6afe-ready"
STABLE="$ROOT/out/stable-v1"
readback="$ROOT/out/dualboot-readback"
tools="$ROOT/out/research/linux-on-arm-matepad11/tools/vendor"
mkbootimg="$tools/mkbootimg/mkbootimg.py"
unpack="$tools/mkbootimg/unpack_bootimg.py"
avbtool="$tools/avbtool/avbtool.py"
mkimage="$ROOT/build/u-boot-2026.10/tools/mkimage"
stock="$readback/recovery-current.img"
uboot="$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
dtb_disabled="$ROOT/out/candidate-v60-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb"
dtb_capture="$ROOT/out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"

for f in "$stock" "$uboot" "$mkimage" \
  "$CANDIDATE/Image-mrr-w29.gz" "$CANDIDATE/snd-soc-mrr-kona.ko" \
  "$STABLE/initramfs.img" "$dtb_disabled" "$dtb_capture" \
  "$ROOT/scripts/load-kona-audio.sh"; do
  test -s "$f" || { echo "missing: $f (run scripts/build-audio-capture-v69.sh first)" >&2; exit 1; }
done

# v69 initramfs: the known-good stable-v1 initramfs plus the MRR machine
# module, deliberately NOT auto-loaded (probe via /bin/load-kona-audio).
WORK_INITRAMFS="$(mktemp -d)"
trap 'rm -rf "$WORK_INITRAMFS"' EXIT
(cd "$WORK_INITRAMFS" && gzip -dc "$STABLE/initramfs.img" | cpio -idmu --quiet)
mkdir -p "$WORK_INITRAMFS/lib/modules" "$WORK_INITRAMFS/bin"
cp -f "$CANDIDATE/snd-soc-mrr-kona.ko" "$WORK_INITRAMFS/lib/modules/"
cp -f "$ROOT/scripts/load-kona-audio.sh" "$WORK_INITRAMFS/bin/load-kona-audio"
chmod 0755 "$WORK_INITRAMFS/bin/load-kona-audio"
cat > "$WORK_INITRAMFS/etc/mrr-v69-audio.txt" <<'EOF'
v69 q6afe ready/vote diagnostic. The module is intentionally not auto-loaded.
After the shell is stable, run: /bin/load-kona-audio /run/mrr-kona-audio
EOF
INITRAMFS_V69="$CANDIDATE/initramfs-v69.img"
(cd "$WORK_INITRAMFS" && find . -print0 | sort -z | cpio --null -o --format=newc) \
  | gzip -n -9 > "$INITRAMFS_V69"

pack_variant() {
  local variant="$1" dtb="$2" note="$3"
  local out="$ROOT/out/dualboot-mrr-w29-v69$variant"
  local work="$out/recovery-work"
  rm -rf "$out"
  mkdir -p "$work/unpacked"
  cp -f "$uboot" "$out/u-boot-mrr-w29.bin"

  python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
  gzip -9 -c "$uboot" > "$work/u-boot-mrr-w29.bin.gz"

  cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT v69$variant";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel (v69 q6afe ready/vote)";
      data = /incbin/("$CANDIDATE/Image-mrr-w29.gz");
      type = "kernel";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* 0x91000000 is inside MRR-W29's cdsp-secure-heap reservation
       * (0x8e100000..0x926fffff).  bootm would overwrite that carveout while
       * decompressing the Image, producing "reserved memory failed" followed
       * by an RCU stall.  Use the first unreserved high DRAM window instead. */
      load = <0xa0000000>;
      entry = <0xa0000000>;
      hash-1 { algo = "sha256"; };
    };
    ramdisk {
      description = "MRR-W29 Linux initramfs (stable-v1 + kona module)";
      data = /incbin/("$INITRAMFS_V69");
      type = "ramdisk";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* The first DRAM bank contains the continuous splash reservation;
       * place the initramfs at the second-bank boundary instead. */
      load = <0xc0000000>;
      hash-1 { algo = "sha256"; };
    };
    fdt {
      description = "MRR-W29 Linux device tree (v69$variant)";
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
      description = "MRR-W29 Linux v69$variant";
      kernel = "kernel";
      ramdisk = "ramdisk";
      fdt = "fdt";
      hash-1 { algo = "sha256"; };
    };
  };
};
EOF
  "$mkimage" -f "$work/linux.its" "$work/linux.fit" >/dev/null
  local fit_size fit_offset recovery_size
  fit_size=$(stat -c %s "$work/linux.fit")
  fit_offset=$((0x02000000))
  recovery_size=$((96*1024*1024))
  test "$((fit_offset + fit_size))" -lt "$recovery_size" || {
    echo "FIT exceeds recovery partition: offset=$fit_offset size=$fit_size" >&2; exit 1;
  }
  test "$fit_size" -le "$((0x4000 * 4096))" || {
    echo "FIT exceeds U-Boot recovery read window: size=$fit_size" >&2; exit 1;
  }

  # Start from the stock recovery and replace only its Android kernel payload
  # with U-Boot.  The FIT is embedded after the complete Android image is
  # assembled; writing it earlier would be overwritten by the header write.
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

  # Device is unlocked, so provide a separate opt-in vbmeta with verification
  # disabled. Do not overwrite the read-back stock vbmeta automatically.
  python3 "$avbtool" make_vbmeta_image --flags 2 --padding_size 1048576 \
    --output "$out/recovery_vbmeta-mrr-w29-unlocked.img" >/dev/null

  python3 "$ROOT/scripts/audit-recovery-dualboot.py" \
    --recovery "$out/recovery-mrr-w29.img" \
    --recovery-vbmeta "$out/recovery_vbmeta-mrr-w29-unlocked.img" \
    --avbtool "$avbtool" \
    "$ROOT/out/opensource/Code_Opensource/device/qcom/kona/rawprogram0.xml" 2>/dev/null || true

  (cd "$out" && sha256sum recovery-mrr-w29.img recovery_vbmeta-mrr-w29-unlocked.img \
    > DUALBOOT-SHA256SUMS)
  printf 'FIT offset: 0x%x (%d) size: %d bytes\n' "$fit_offset" "$fit_offset" "$fit_size" > "$out/DUALBOOT-MANIFEST.txt"
  printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"
  cat > "$out/V69-STATUS.txt" <<EOF
Recovery FIT v69$variant (build only; not flashed).

$note

Kernel: v69 q6afe ready/vote diagnostic (0013 patch, no swallow-hacks).
Rollback target remains out/dualboot-mrr-w29-v61/ (SHA256 8f90b669...).
EOF
  echo "built recovery FIT v69$variant: $out"
}

pack_variant a "$dtb_disabled" \
  "Variant A: audio-disabled DTB (v60 graph). Boot this FIRST. It must stay in
the diagnostics shell without resets; that proves the v69 kernel itself is
stable before any audio hardware is touched."

pack_variant b "$dtb_capture" \
  "Variant B: v57 capture-only audio DTB. Boot only after v69a is stable.
Watch the serial log: q6afe must not print 'rejected; continuing'; LPASS
votes either succeed with a client handle or fail fast with the real DSP
status (no 3 s timeout, no -110 masking)."
