#!/bin/sh
# Runs AFTER systemd pivots into /run/initramfs. All dependencies are in RAM.
# Move userdata outside oldroot, unmount ext4, detach loop, then unmount userdata.
export PATH=/bin:/usr/bin:/sbin:/usr/sbin
bb=/bin/busybox
loader=/opt/mrr-tools/lib/ld-linux-aarch64.so.1
tools=/opt/mrr-tools
umount_safe() { "$loader" --library-path "$tools/lib" "$tools/bin/umount" "$@"; }
rescue() {
    echo "MRR_STORAGE_SHUTDOWN_FAILED: $*" >/dev/console
    # Never automatically force reboot after a failed unmount.
    while :; do
        if [ -c /dev/ttyGS0 ]; then
            "$bb" sh </dev/ttyGS0 >/dev/ttyGS0 2>&1
        else
            "$bb" sh </dev/console >/dev/console 2>&1
        fi
        "$bb" sleep 1
    done
}
oldroot_loop=$("$bb" awk '$2=="/oldroot" {print $1}' /proc/mounts)
case "$oldroot_loop" in
    /dev/loop*) index=${oldroot_loop#/dev/loop}; case "$index" in ''|*[!0-9]*) rescue 'bad root device';; esac ;;
    '') rescue 'oldroot not found; refusing uncertain teardown' ;;
    *) rescue 'oldroot is not the expected loop device' ;;
esac
outer=
for candidate in /userdata-anchor /run/mrr-storage/userdata /oldroot/run/mrr-storage/userdata; do
    if "$bb" mountpoint -q "$candidate"; then outer=$candidate; break; fi
done
[ -n "$outer" ] || rescue 'userdata mount unavailable'
recorded_loop=$("$bb" cat /etc/mrr-storage-loop)
[ "$recorded_loop" = "$oldroot_loop" ] || rescue 'loop identity changed'
device=$("$bb" cat /etc/mrr-storage-device)
case "$device" in /dev/sd*[0-9]) ;; *) rescue 'bad userdata device';; esac
name=${device#/dev/}
[ "$("$bb" cat "/sys/class/block/$name/start")" = 26062848 ] || rescue 'userdata geometry changed'
[ "$("$bb" cat "/sys/class/block/$name/size")" = 219480064 ] || rescue 'userdata length changed'
devnum=$("$bb" cat "/sys/class/block/$name/dev")
# systemd may move busy mounts to /oldroot/run/shutdown/mounts/<random>.
# The loop backing file pins its ORIGINAL mount, not merely the bind anchor.
# Move every alias of this exact block filesystem outside oldroot first.
"$bb" mkdir -p /mrr-storage-mounts
"$bb" awk -v dev="$devnum" '$3==dev {print $1, $5}' /proc/self/mountinfo >/mrr-outer-mounts
[ -s /mrr-outer-mounts ] || rescue 'no userdata mount identities'
while read -r id point; do
    case "$id" in ''|*[!0-9]*) rescue 'bad mount ID';; esac
    case "$point" in /userdata-anchor|/oldroot/run/*|/run/*) ;; *) rescue 'unexpected userdata mount path';; esac
    "$bb" mkdir -p "/mrr-storage-mounts/$id"
    "$bb" mount --move "$point" "/mrr-storage-mounts/$id" || rescue 'cannot preserve userdata alias'
done </mrr-outer-mounts
"$bb" sync
umount_safe --recursive /oldroot || rescue 'oldroot still busy'
"$bb" losetup -d "$oldroot_loop" || rescue 'loop detach failed'
[ ! -e "/sys/class/block/loop$index/loop/backing_file" ] || rescue 'loop backing still referenced'
"$bb" sync
while read -r id point; do
    umount_safe "/mrr-storage-mounts/$id" || rescue 'userdata still busy'
done </mrr-outer-mounts
if "$bb" awk -v dev="$devnum" '$3==dev {found=1} END {exit !found}' /proc/self/mountinfo; then
    rescue 'userdata remains mounted'
fi
echo MRR_STORAGE_SHUTDOWN_CLEAN >/dev/console
exec "$loader" --library-path "$tools/lib" "$tools/bin/systemd-shutdown" "$@"
