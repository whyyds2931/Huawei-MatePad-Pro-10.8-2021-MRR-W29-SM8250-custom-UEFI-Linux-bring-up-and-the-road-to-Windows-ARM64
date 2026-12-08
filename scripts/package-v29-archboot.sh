#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="arch-disp-v29-archboot"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="$ROOT/out/kernel-v90-primary/arch/arm64/boot/Image"
RAMDISK="/home/whyyds/v29-initramfs.img"
DTB="/home/whyyds/v26-speaker.dtb"
RECOVERY_BASE="$BASE/recovery-arch-disp-v17.img"
VBMETA_BASE="$BASE/recovery_vbmeta-arch-disp-v17-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
FIT_OFFSET=33554432
RECOVERY_SIZE=100663296
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for f in "$NEW_IMAGE" "$RAMDISK" "$DTB" "$RECOVERY_BASE" "$VBMETA_BASE"; do
  [ -s "$f" ] || { echo "missing $f" >&2; exit 1; }
done
[ -x "$MKIMAGE" ] || { echo "mkimage missing $MKIMAGE" >&2; exit 1; }
[ -e "$OUT" ] && { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT"

gzip -n -c "$NEW_IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;

/ {
  description = "MRR-W29 $PKG_NAME arch-v6 arch boot plus 7.2.0 modules plus rt8555 910";
  #address-cells = <1>;

  images {
    kernel {
      data = /incbin/("$WORK/Image.gz");
      type = "kernel";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      load = <0xa0000000>;
      entry = <0xa0000000>;
    };
    ramdisk {
      data = /incbin/("$RAMDISK");
      type = "ramdisk";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      load = <0xc0000000>;
    };
    fdt {
      data = /incbin/("$DTB");
      type = "flat_dt";
      arch = "arm64";
      compression = "none";
      load = <0x96000000>;
    };
  };

  configurations {
    default = "conf-1";
    conf-1 {
      kernel = "kernel";
      ramdisk = "ramdisk";
      fdt = "fdt";
    };
  };
};
EOF
"$MKIMAGE" -f "$WORK/$PKG_NAME.its" "$WORK/fit.img" >/dev/null
fit_size=$(stat -c%s "$WORK/fit.img")
capacity=$((RECOVERY_SIZE - FIT_OFFSET))
[ "$fit_size" -le "$capacity" ] || { echo "FIT $fit_size > $capacity" >&2; exit 1; }

head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"
head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$WORK/head-base"
head -c "$FIT_OFFSET" "$OUT/recovery-$PKG_NAME.img" > "$WORK/head-out"
cmp -s "$WORK/head-base" "$WORK/head-out" || { echo "first 32MiB changed" >&2; exit 1; }

cp -f "$VBMETA_BASE" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp -f "$NEW_IMAGE" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/v29-speaker.dtb"
cp -f "$RAMDISK" "$OUT/v29-initramfs.img"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"
cp -f /home/whyyds/mrr-f2fs-userdata-v29/f2fs_mrr_userdata.ko "$OUT/f2fs_mrr_userdata-v29.ko"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: boots the installed Arch root image, one flash for everything.

Why the previous bundles could never show a desktop:
- disp-v17..v28 initramfs run /bin/mrr-start-desktop, which needs
  /data/mrr-linux/desktop.img. The device only has arch-root.img (16 GiB,
  Arch Linux ARM + Plasma, marker stage=desktop, built 2026-11-19).
- Every initramfs module carried vermagic 7.2.0-g71f4068cb254-dirty, so all
  five insmod calls failed before the mount was even attempted.

This bundle:
1) ramdisk = out/arch-v6/initramfs-arch-v6.img (has mrr-start-arch,
   mrr-mount-arch with the head -1 marker fix, gate already ignored as
   primary system, mrr-switch-to-arch), with:
     mrr_gt7382, f2fs_mrr_userdata, f2fs_mrr_ro, overlay, rtc-pm8xxx rebuilt
     against this exact Image (vermagic 7.2.0+ SMP preempt mod_unload aarch64);
     mrr_backlight_bus/quota_tree/quota_v2 removed (CONFIG_QUOTA=y makes the
     quota pair dead weight);
     /bin/mrr-start-backlight = the v26 script (insmod i2c-qcom-geni.ko,
     wait for i2c-11/i2c-2, insmod paired rt8555) so the panel is adjustable
     before systemd starts.
2) f2fs dirty-checkpoint fix: mrr_restore_append_journal() returned
   -EFSCORRUPTED whenever CP_UMOUNT_FLAG was clear, which made every rw
   userdata mount fail (dmesg: Failed to initialize F2FS segment manager
   (-117)). Huawei only appends NAT/SIT journals on a clean unmount, so there
   is nothing to append on a dirty checkpoint; the patch logs the flags and
   lets upstream roll-forward recovery proceed instead of demanding fsck
   (this initramfs has no fsck.f2fs).
3) backlight ceiling 910 (module param brightness_limit, boot level 74).

  kernel  Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)   (v102, not rebuilt)
  dtb     v29-speaker.dtb  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk v29-initramfs.img  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  f2fs    f2fs_mrr_userdata-v29.ko  $(sha256sum /home/whyyds/mrr-f2fs-userdata-v29/f2fs_mrr_userdata.ko | cut -d' ' -f1)
  fit     $fit_size bytes at offset $FIT_OFFSET

Rollback: out/arch-flash-arch-disp-v28-ceil910-desktop (brightness 910, initramfs shell),
out/arch-flash-arch-disp-v26-i2cprobe, or out/v102-speaker-fixed.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 v29-speaker.dtb v29-initramfs.img f2fs_mrr_userdata-v29.ko > SHA256SUMS )
echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
