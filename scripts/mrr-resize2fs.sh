#!/bin/sh
# Keep the Arch glibc tool closure separate from the Alpine/musl initramfs.
exec /opt/mrr-tools/lib/ld-linux-aarch64.so.1 \
    --library-path /opt/mrr-tools/lib /opt/mrr-tools/bin/resize2fs "$@"
