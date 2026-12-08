#!/usr/bin/env bash
# Build-only v70 recovery FIT package. This script never flashes a device.
#
# Kernel  : out/candidate-v70-q6afe-vote/Image-mrr-w29.gz (v61 baseline + 0015)
# Ramdisk : out/stable-v1/initramfs.img, used byte-identical (v61's own)
# DTB     : v57 original capture DTB (only DT that enables the rx/tx/va macros)
#
# boot, patch and userdata are never touched; only the recovery and
# recovery_vbmeta images are produced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v70-q6afe-vote"
STABLE="$ROOT/out/stable-v1"
readback="$ROOT/out/dualboot-readback"
tools="$ROOT/out/research/linux-on-arm-matepad11/tools/vendor"
mkbootimg="$tools/mkbootimg/mkbootimg.py"
unpack="$tools/mkbootimg/unpack_bootimg.py"
avbtool="$tools/avbtool/avbtool.py"
mkimage="$ROOT/build/u-boot-2026.10/tools/mkimage"
stock="$readback/recovery-current.img"
uboot="$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
dtb="$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"

for f in "$stock" "$uboot" "$mkimage" "$CANDIDATE/Image-mrr-w29.gz" \
         "$STABLE/initramfs.img" "$dtb"; do
  test -s "$f" || { echo "missing: $f (run scripts/build-audio-vote-v70.sh first)" >&2; exit 1; }
done

out="$ROOT/out/dualboot-mrr-w29-v70"
work="$out/recovery-work"
rm -rf "$out"
mkdir -p "$work/unpacked"
cp -f "$uboot" "$out/u-boot-mrr-w29.bin"

python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
gzip -9 -c "$uboot" > "$work/u-boot-mrr-w29.bin.gz"

cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT v70";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel (v70 LPASS vote fix)";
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
      description = "MRR-W29 Linux v70";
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
printf 'dtb       : %s\n' "$(sha256sum "$dtb" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'ramdisk   : %s (stable-v1, unmodified)\n' "$(sha256sum "$STABLE/initramfs.img" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"

cat > "$out/V70-STATUS.txt" <<'EOF'
Recovery FIT v70 (build only; NOT flashed).

Single change versus the v61 kernel: the LPASS clock vote response is parsed
as one u32 client handle (upstream f3c7bee984aa) and the handle is handed to
unvote.  Payload length and a NULL handle argument are checked.  No readiness
gate, no basic-response vote branch, no DTS/SoundWire/WCD938x/AW88262 change.

DTB is the v57 capture graph because it is the only DT that enables the
rx/tx/va macros, and the macros are what issue the LPASS vote at boot.  Its
hash is recorded in DUALBOOT-MANIFEST.txt.

Bring the serial console up BEFORE flashing.  Rollback target is
out/dualboot-mrr-w29-v61/ (recovery SHA256 8f90b669...).
EOF
echo "built recovery FIT v70: $out"
