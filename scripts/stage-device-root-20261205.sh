#!/bin/bash
# Prepare and check a separate root image. This never replaces the live root.
set -euo pipefail
outer=/run/android-data-rw
base=$outer/mrr-linux
archive=$base/restore-20261201.img.zst
candidate=$base/arch-root-restored-20261201.img
check=/run/mrr-restored-check
test "$(cat /sys/class/block/sda41/start)" = 26062848
test "$(cat /sys/class/block/sda41/size)" = 219480064
grep -qx PARTNAME=userdata /sys/class/block/sda41/uevent
mountpoint -q "$outer"
test "$(findmnt -n -o SOURCE "$outer")" = /dev/sda41
test ! -e "$candidate"
test "$(stat -c %s "$archive")" = 7477252995
echo 'Checking compressed backup SHA256'
echo "0eff407753d4f5f351a634e693e8a6b7664c2d5efeb24532885e34b55bc69936  $archive" | sha256sum -c -
echo 'Expanding verified device backup to separate image'
zstd -d --keep "$archive" -o "$candidate"
test "$(stat -c %s "$candidate")" = 17179869184
echo 'Checking expanded image SHA256'
echo "44264b95e82ec8dc9a18b1857e236b8bb43c042303ca1dfda6e81cbc99738b50  $candidate" | sha256sum -c -
echo 'Checking filesystem and replaying backup journal'
rc=0
e2fsck -fy "$candidate" || rc=$?
test "$rc" -le 1
e2fsck -fn "$candidate"
test "$(blkid -p -s UUID -o value "$candidate")" = 2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60
test "$(blkid -p -s LABEL -o value "$candidate")" = ARCHROOT
mkdir -p "$check"
mount -o loop,ro "$candidate" "$check"
trap 'umount "$check"' EXIT
test "$(head -n1 "$check/etc/mrr-arch-image")" = MRR_ARCH_IMAGE_V1
test "$(readlink "$check/etc/systemd/system/default.target")" = /usr/lib/systemd/system/graphical.target
test "$(readlink "$check/etc/systemd/system/sddm.service")" = /dev/null
for item in a650_zap.mdt a650_zap.b00 a650_zap.b01 a650_zap.b02; do
    test -s "$check/usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/$item"
done
for unit in mrr-touch mrr-radio-audio mrr-peripherals mrr-sensors mrr-display-backlight mrr-audio-route mrr-microphone-route mrr-usb9-phy mrr-usb9-fallback mrr-otg10 mrr-rt8979-detector mrr-usb-serial-role; do
    test -L "$check/etc/systemd/system/multi-user.target.wants/$unit.service"
done
umount "$check"
trap - EXIT
sha256sum "$candidate" > "$base/restored-20261201-post-fsck.sha256"
sync
echo RESTORED_ROOT_READY
