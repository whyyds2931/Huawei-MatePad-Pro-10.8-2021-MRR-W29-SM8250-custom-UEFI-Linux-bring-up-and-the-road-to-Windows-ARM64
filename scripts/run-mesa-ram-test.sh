#!/bin/sh
# Device-side GPU validation; requires the archive uploaded into /run.
set -eu
root=/run/mrr-desktop
[ ! -e "$root" ] || { echo 'Refusing to overwrite an existing desktop root'; exit 1; }
[ -c /dev/dri/renderD128 ]
mkdir "$root"
tar -xzf /run/alpine-mesa-test.tar.gz -C "$root"
mkdir -p "$root/dev" "$root/proc" "$root/sys" "$root/run" "$root/tmp"
chmod 1777 "$root/tmp"
mount --bind /dev "$root/dev"
mount -t proc proc "$root/proc"
mount -t sysfs sysfs "$root/sys"
mount -t tmpfs -o size=64m tmpfs "$root/run"
mkdir -p "$root/run/user/0"
chmod 700 "$root/run/user/0"
timeout 60 /bin/busybox chroot "$root" /usr/bin/env XDG_RUNTIME_DIR=/run/user/0 \
    /usr/local/bin/mrr-gpu-render-test 600 > /run/mrr-mesa-render.log 2>&1
cat /run/mrr-mesa-render.log
