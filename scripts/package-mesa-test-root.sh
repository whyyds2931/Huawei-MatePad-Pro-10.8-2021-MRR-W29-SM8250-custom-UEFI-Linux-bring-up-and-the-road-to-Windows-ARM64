#!/usr/bin/env bash
# Package the dedicated WSL test root after installing Mesa/build dependencies.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
root=/home/whyyds/mrr-gpu-userspace
out=$repo/out/mesa-userspace
test "$EUID" = 0
test -x "$root/usr/bin/gcc"
mkdir -p "$out" "$root/usr/local/bin"
cp "$repo/scripts/gpu-render-test.c" "$root/tmp/mrr-gpu-render-test.c"
chroot "$root" /usr/bin/gcc -O2 -Wall -Wextra -Werror /tmp/mrr-gpu-render-test.c \
    -o /usr/local/bin/mrr-gpu-render-test -lEGL -lGLESv2 -lgbm
cp "$root/usr/local/bin/mrr-gpu-render-test" "$out/"
chroot "$root" /sbin/apk info -v > "$out/packages-build-root.txt"
# This is a disposable copy of the desktop root. Drop development packages
# after compiling; apk retains the explicitly installed runtime Mesa packages.
chroot "$root" /sbin/apk del build-base mesa-dev
chroot "$root" /sbin/apk info -v > "$out/packages-runtime.txt"
tar --one-file-system --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
    --exclude='./run/*' --exclude='./tmp/*' --exclude='./usr/include' \
    --exclude='./usr/lib/gcc' --exclude='./usr/libexec/gcc' \
    --exclude='./usr/aarch64-alpine-linux-musl' --exclude='./var/cache/apk/*' \
    -C "$root" -czf "$out/alpine-mesa-test.tar.gz" .
sha256sum "$out/alpine-mesa-test.tar.gz" "$out/mrr-gpu-render-test" > "$out/SHA256SUMS"
du -h "$out/alpine-mesa-test.tar.gz"
