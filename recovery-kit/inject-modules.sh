#!/bin/bash
# Offline module injection for an MRR Arch ext4 root image.
set -euo pipefail

usage() {
    echo "usage: $0 INPUT.img OUTPUT.img KERNEL_RELEASE MODULE_DIR [FIRMWARE_DIR]" >&2
    exit 2
}

[[ $# -ge 4 && $# -le 5 ]] || usage
input=$(readlink -f "$1")
output=$(readlink -m "$2")
release=$3
modules=$(readlink -f "$4")
firmware=${5:-}
[[ -f "$input" && -d "$modules" && "$input" != "$output" ]] || usage
[[ ! -e "$output" ]] || { echo "refusing to overwrite $output" >&2; exit 1; }
[[ "$release" =~ ^[A-Za-z0-9._+-]+$ ]] || { echo "invalid kernel release" >&2; exit 1; }

for tool in e2fsck losetup mount umount sha256sum modinfo depmod findmnt; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done

mapfile -d '' module_files < <(find "$modules" -type f -name '*.ko' -print0 | sort -z)
((${#module_files[@]})) || { echo "no .ko files under $modules" >&2; exit 1; }

for ko in "${module_files[@]}"; do
    vermagic=$(modinfo -F vermagic "$ko" 2>/dev/null || true)
    [[ -n "$vermagic" ]] || { echo "cannot read vermagic: $ko" >&2; exit 1; }
    [[ "${vermagic%% *}" == "$release" ]] || {
        echo "vermagic mismatch: $ko has '${vermagic%% *}', expected '$release'" >&2
        exit 1
    }
done

e2fsck -fn "$input"
cp --reflink=auto --sparse=always "$input" "$output.partial"

mount_dir=$(mktemp -d /tmp/mrr-inject.XXXXXX)
loop=
cleanup() {
    status=$?
    if [[ -n "$loop" ]] && findmnt -rn "$mount_dir" >/dev/null 2>&1; then umount "$mount_dir" || true; fi
    [[ -z "$loop" ]] || losetup -d "$loop" 2>/dev/null || true
    rmdir "$mount_dir" 2>/dev/null || true
    if ((status != 0)); then rm -f "$output.partial"; fi
    exit "$status"
}
trap cleanup EXIT INT TERM

loop=$(losetup --find --show "$output.partial")
mount -t ext4 -o rw,nodiscard "$loop" "$mount_dir"
[[ "$(head -n1 "$mount_dir/etc/mrr-arch-image" 2>/dev/null)" == MRR_ARCH_IMAGE_V1 ]] || {
    echo "input is not an MRR Arch root image" >&2
    exit 1
}

target="$mount_dir/usr/lib/modules/$release/extra/mrr-injected"
install -d -m 0755 "$target"
for ko in "${module_files[@]}"; do install -m 0644 "$ko" "$target/$(basename "$ko")"; done
if [[ -n "$firmware" ]]; then
    firmware=$(readlink -f "$firmware")
    [[ -d "$firmware" ]] || { echo "firmware directory missing: $firmware" >&2; exit 1; }
    install -d -m 0755 "$mount_dir/usr/lib/firmware"
    cp -a "$firmware/." "$mount_dir/usr/lib/firmware/"
fi

depmod -b "$mount_dir" "$release"
manifest_dir="$mount_dir/var/lib/mrr-injection"
install -d -m 0755 "$manifest_dir"
manifest="$manifest_dir/$(date -u +%Y%m%dT%H%M%SZ)-$release.sha256"
(
    cd "$mount_dir"
    find "usr/lib/modules/$release/extra/mrr-injected" -type f -name '*.ko' -print0 |
        sort -z | xargs -0 sha256sum
) > "$manifest"
sync
umount "$mount_dir"
losetup -d "$loop"
loop=

e2fsck -fy "$output.partial"
e2fsck -fn "$output.partial"
mv "$output.partial" "$output"
sha256sum "$input" "$output" > "$output.sha256"
echo "MODULE_IMAGE_READY $output"

