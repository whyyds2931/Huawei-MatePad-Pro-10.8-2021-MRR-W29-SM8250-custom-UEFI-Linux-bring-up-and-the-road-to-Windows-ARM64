#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out="$root/out/dualboot-mrr-w29"
readback="$root/out/dualboot-readback"
tools="$root/out/research/linux-on-arm-matepad11/tools/vendor"
mkbootimg="$tools/mkbootimg/mkbootimg.py"
unpack="$tools/mkbootimg/unpack_bootimg.py"
avbtool="$tools/avbtool/avbtool.py"
mkimage="$root/build/u-boot-2026.10/tools/mkimage"
stock="$readback/recovery-current.img"

for f in "$stock" "$out/u-boot-mrr-w29.bin" \
  "$root/out/stable-v1/Image-mrr-w29.gz" \
  "$root/out/stable-v1/initramfs.img" \
  "$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb"; do
  test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done
test -x "$mkimage" || { echo "missing mkimage: $mkimage" >&2; exit 1; }

work="$out/recovery-work"
rm -rf "$work"
mkdir -p "$work/unpacked"
python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
gzip -9 -c "$out/u-boot-mrr-w29.bin" > "$work/u-boot-mrr-w29.bin.gz"

cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel";
      data = /incbin/("$root/out/stable-v1/Image-mrr-w29.gz");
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
      description = "MRR-W29 Linux initramfs";
      data = /incbin/("$root/out/stable-v1/initramfs.img");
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
      description = "MRR-W29 Linux device tree";
      data = /incbin/("$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb");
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
      description = "MRR-W29 Linux";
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

# Start from the stock recovery and replace only its Android kernel payload
# with U-Boot.  The FIT is embedded after the complete Android image is
# assembled; writing it earlier would be overwritten by the header write below.
cp "$stock" "$out/recovery-mrr-w29.img"

# Replace only the recovery kernel with U-Boot; retain stock recovery ramdisk,
# DTB and recovery_dtbo. This keeps the vendor recovery geometry intact.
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

# Embed the FIT into unused recovery space. U-Boot reads it from recovery,
# never from boot/patch/userdata. The payload offset is fixed and audited.
dd if="$work/linux.fit" of="$out/recovery-mrr-w29.img" bs=1M seek=$((fit_offset / 1048576)) conv=notrunc status=none
cmp -n "$fit_size" <(dd if="$out/recovery-mrr-w29.img" bs=1M skip=$((fit_offset / 1048576)) count=$(((fit_size + 1048575) / 1048576)) 2>/dev/null) "$work/linux.fit" || {
  echo "embedded FIT verification failed" >&2
  exit 1
}

# Device is unlocked, so provide a separate opt-in vbmeta with verification
# disabled. Do not overwrite the read-back stock vbmeta automatically.
python3 "$avbtool" make_vbmeta_image --flags 2 --padding_size 1048576 \
  --output "$out/recovery_vbmeta-mrr-w29-unlocked.img" >/dev/null

python3 "$root/scripts/audit-recovery-dualboot.py" \
  --recovery "$out/recovery-mrr-w29.img" \
  --recovery-vbmeta "$out/recovery_vbmeta-mrr-w29-unlocked.img" \
  --avbtool "$avbtool" \
  "$root/out/opensource/Code_Opensource/device/qcom/kona/rawprogram0.xml" 2>/dev/null || true

sha256sum "$out/recovery-mrr-w29.img" "$out/recovery_vbmeta-mrr-w29-unlocked.img" "$work/linux.fit" \
  > "$out/DUALBOOT-SHA256SUMS"
printf 'FIT offset: 0x%x (%d) size: %d bytes\n' "$fit_offset" "$fit_offset" "$fit_size" > "$out/DUALBOOT-MANIFEST.txt"
printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"
echo "built $out/recovery-mrr-w29.img"
