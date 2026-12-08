#!/usr/bin/env bash
# Manually grow a Linux image (the ext4 file living in Huawei userdata).
#
# Deliberately conservative, per docs/linux-architecture-audit-and-roadmap.md §7:
#   * grow only, never shrink;
#   * preflight every precondition before the first write;
#   * one operation at a time, guarded by a lock, logged in full;
#   * on failure: stay unmounted, do not retry, keep the log.
#
# Works on a plain file — no loop device and no root are required, which is
# exactly how the offline self-test exercises it.
#
# Usage:
#   scripts/resize-linux-image.sh --image PATH [--size 20GiB | --step 4GiB]
#                                 [--dry-run] [--yes] [--log-dir DIR]
set -euo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF="${MRR_ARCH_CONFIG:-$ROOT/config/arch-image.conf}"
# shellcheck disable=SC1090
[ -r "$CONF" ] && . "$CONF"

ARCH_RESIZE_STEP="${ARCH_RESIZE_STEP:-4GiB}"
ARCH_IMAGE_MIN_SIZE="${ARCH_IMAGE_MIN_SIZE:-8GiB}"
ARCH_IMAGE_MAX_SIZE="${ARCH_IMAGE_MAX_SIZE:-48GiB}"
ARCH_RESIZE_USERDATA_RESERVE="${ARCH_RESIZE_USERDATA_RESERVE:-8GiB}"

IMAGE= SIZE= STEP= DRY_RUN=0 ASSUME_YES=0 LOG_DIR="${RESIZE_LOG_DIR:-$ROOT/out/resize}"

to_bytes() {
    case "$1" in
        *GiB) echo $((${1%GiB} * 1024 * 1024 * 1024)) ;;
        *GiB|*GiB) echo $((${1%GiB} * 1024 * 1024 * 1024)) ;;
        *MiB) echo $((${1%MiB} * 1024 * 1024)) ;;
        *GB)  echo $((${1%GB} * 1000 * 1000 * 1000)) ;;
        *MB)  echo $((${1%MB} * 1000 * 1000)) ;;
        *[!0-9]*) echo "error: unsupported size '$1'" >&2; exit 2 ;;
        *) echo "$1" ;;
    esac
}

usage() {
    sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --image) IMAGE=$2; shift 2 ;;
        --size)  SIZE=$2; shift 2 ;;
        --step)  STEP=$2; shift 2 ;;
        --log-dir) LOG_DIR=$2; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --yes|-y) ASSUME_YES=1; shift ;;
        -h|--help) usage 0 ;;
        *) echo "unknown argument: $1" >&2; usage 2 ;;
    esac
done

[ -n "$IMAGE" ] || { echo 'error: --image is required' >&2; usage 2; }
[ -e "$IMAGE" ] || { echo "error: image not found: $IMAGE" >&2; exit 1; }
[ ! -L "$IMAGE" ] || { echo "error: image is a symlink: $IMAGE" >&2; exit 1; }
[ -f "$IMAGE" ] || { echo "error: image is not a regular file: $IMAGE" >&2; exit 1; }

for t in e2fsck resize2fs dumpe2fs blkid truncate; do
    command -v "$t" >/dev/null || { echo "error: $t is required" >&2; exit 1; }
done

mkdir -p "$LOG_DIR"
STAMP=$(date -u '+%Y%m%dT%H%M%SZ')
LOG="$LOG_DIR/resize-$STAMP.log"
LOCK="${IMAGE}.resize.lock"

log() { echo "[$(date -u '+%H:%M:%SZ')] $*" | tee -a "$LOG"; }
die() { log "FAILED: $*"; log 'image left untouched or unmounted; no automatic retry'; exit 1; }

: > "$LOG"
log "resize request: image=$IMAGE size=${SIZE:-<default>} step=${STEP:-$ARCH_RESIZE_STEP} dry_run=$DRY_RUN"

# --- 0. single-writer lock ------------------------------------------------
if ! ( set -o noclobber; : > "$LOCK" ) 2>/dev/null; then
    die "another resize holds $LOCK (remove it only after confirming no resize is running)"
fi
trap 'rm -f "$LOCK"' EXIT

# --- 1. maintenance preconditions ----------------------------------------
case "$IMAGE" in
    /dev/*) log 'block device target: /proc/mounts and losetup are checked' ;;
esac
if grep -qF " $IMAGE " /proc/mounts 2>/dev/null; then
    die "$IMAGE is mounted; unmount it first (maintenance mode)"
fi
if command -v losetup >/dev/null && losetup -j "$IMAGE" 2>/dev/null | grep -q "$IMAGE"; then
    die "$IMAGE is attached to a loop device; detach it first"
fi
if command -v findmnt >/dev/null && findmnt -rn -S "$IMAGE" >/dev/null 2>&1; then
    die "$IMAGE is referenced by an active mount"
fi

# --- 2. record the before state ------------------------------------------
CUR_BYTES=$(stat -c %s "$IMAGE")
CUR_APPARENT=$(du -h --apparent-size "$IMAGE" | cut -f1)
CUR_ALLOC=$(du -h "$IMAGE" | cut -f1)
FS_UUID=$(blkid -o value -s UUID "$IMAGE" 2>/dev/null || echo unknown)
FS_LABEL=$(blkid -o value -s LABEL "$IMAGE" 2>/dev/null || echo unknown)
BLOCKS_BEFORE=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
BLOCK_SIZE=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Block size:[[:space:]]*//p')
FREE_BEFORE=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Free blocks:[[:space:]]*//p')
STATE=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Filesystem state:[[:space:]]*//p')
[ -n "$BLOCKS_BEFORE" ] || die "$IMAGE has no readable ext4 superblock"
[ "$STATE" = clean ] || log "warning: filesystem state is '$STATE', not 'clean'"

log "before: size=$CUR_BYTES bytes (apparent $CUR_APPARENT, allocated $CUR_ALLOC)"
log "before: uuid=$FS_UUID label=$FS_LABEL blocks=$BLOCKS_BEFORE block_size=$BLOCK_SIZE free_blocks=$FREE_BEFORE state=$STATE"

# The superblock backup is cheap insurance: resize2fs cannot be undone by
# truncating back once it has grown the filesystem.
SUPER_BACKUP="$LOG_DIR/superblock-$(basename "$IMAGE").$STAMP.bin"
dd if="$IMAGE" of="$SUPER_BACKUP" bs=1024 skip=1 count=1 status=none 2>/dev/null ||
    log 'warning: could not back up the primary superblock'

# --- 3. read-only fsck ----------------------------------------------------
log 'preflight: e2fsck -fn (read-only)'
if ! e2fsck -fn "$IMAGE" >> "$LOG" 2>&1; then
    die 'e2fsck -fn reports an unclean filesystem; run a full repair in maintenance mode first'
fi
log 'preflight: filesystem is clean'

# --- 4. target size -------------------------------------------------------
if [ -n "$SIZE" ]; then
    TARGET_BYTES=$(to_bytes "$SIZE")
else
    TARGET_BYTES=$((CUR_BYTES + $(to_bytes "${STEP:-$ARCH_RESIZE_STEP}")))
fi
MIN=$(to_bytes "$ARCH_IMAGE_MIN_SIZE")
MAX=$(to_bytes "$ARCH_IMAGE_MAX_SIZE")

[ "$TARGET_BYTES" -gt "$CUR_BYTES" ] || die "target ($TARGET_BYTES) is not larger than current ($CUR_BYTES); shrinking is not supported"
[ "$TARGET_BYTES" -le "$MAX" ] || die "target $TARGET_BYTES exceeds ARCH_IMAGE_MAX_SIZE ($ARCH_IMAGE_MAX_SIZE)"
if [ "$CUR_BYTES" -lt "$MIN" ]; then
    log "warning: current size is below ARCH_IMAGE_MIN_SIZE; continuing because the requested growth exceeds it"
fi

DELTA=$((TARGET_BYTES - CUR_BYTES))
HOST_FREE=$(df --output=avail -B1 "$(dirname "$IMAGE")" | tail -1 | tr -d ' ')
log "target: $TARGET_BYTES bytes (+$DELTA); host free: $HOST_FREE bytes"
# The growth is sparse, but resize2fs writes group metadata across the new
# area, so require real headroom rather than trusting the sparse promise.
if [ "$HOST_FREE" -lt "$DELTA" ]; then
    die "not enough free space on the host filesystem for +$DELTA bytes"
fi

if [ "$DRY_RUN" = 1 ]; then
    log 'dry run: all preconditions passed; nothing was modified'
    exit 0
fi

if [ "$ASSUME_YES" != 1 ]; then
    printf 'Grow %s from %s to %s bytes (+%s)? [y/N] ' "$IMAGE" "$CUR_BYTES" "$TARGET_BYTES" "$DELTA"
    read -r answer
    case "$answer" in y|Y|yes|YES) ;; *) log 'aborted by operator'; exit 1 ;; esac
fi

# --- 5. grow --------------------------------------------------------------
log 'step 1/4: truncate (sparse grow)'
truncate -s "$TARGET_BYTES" "$IMAGE" || die 'truncate failed'

if command -v losetup >/dev/null; then
    loop=$(losetup -j "$IMAGE" 2>/dev/null | cut -d: -f1)
    if [ -n "$loop" ]; then
        log "step 1b: losetup --set-capacity $loop"
        losetup --set-capacity "$loop" || die "losetup --set-capacity $loop failed"
    fi
fi

log 'step 2/4: e2fsck -f (mandatory after truncate)'
e2fsck -f -p "$IMAGE" >> "$LOG" 2>&1 || {
    log 'e2fsck -f -p returned non-zero; retrying with explicit output'
    e2fsck -f "$IMAGE" >> "$LOG" 2>&1 || die 'e2fsck -f failed after truncate'
}

log 'step 3/4: resize2fs'
resize2fs "$IMAGE" >> "$LOG" 2>&1 || die 'resize2fs failed; the image is grown but the filesystem is not'

log 'step 4/4: verify'
NEW_BYTES=$(stat -c %s "$IMAGE")
BLOCKS_AFTER=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
FREE_AFTER=$(dumpe2fs -h "$IMAGE" 2>/dev/null | sed -n 's/^Free blocks:[[:space:]]*//p')
UUID_AFTER=$(blkid -o value -s UUID "$IMAGE" 2>/dev/null || echo unknown)

[ "$NEW_BYTES" = "$TARGET_BYTES" ] || die "logical size is $NEW_BYTES, expected $TARGET_BYTES"
[ "$UUID_AFTER" = "$FS_UUID" ] || die "filesystem UUID changed ($FS_UUID -> $UUID_AFTER)"
[ "$BLOCKS_AFTER" -gt "$BLOCKS_BEFORE" ] || die "block count did not grow ($BLOCKS_BEFORE -> $BLOCKS_AFTER)"
e2fsck -fn "$IMAGE" >> "$LOG" 2>&1 || die 'e2fsck -fn fails after resize'

log "after: size=$NEW_BYTES blocks=$BLOCKS_AFTER free_blocks=$FREE_AFTER uuid=$UUID_AFTER"
log 'RESIZE OK'

MANIFEST="$LOG_DIR/resize-$STAMP.manifest"
{
    echo "image=$IMAGE"
    echo "time=$STAMP"
    echo "size_before=$CUR_BYTES"
    echo "size_after=$NEW_BYTES"
    echo "delta=$DELTA"
    echo "blocks_before=$BLOCKS_BEFORE"
    echo "blocks_after=$BLOCKS_AFTER"
    echo "free_blocks_after=$FREE_AFTER"
    echo "uuid=$UUID_AFTER"
    echo "label=$FS_LABEL"
    echo "superblock_backup=$SUPER_BACKUP"
    echo "log=$LOG"
} > "$MANIFEST"
log "manifest: $MANIFEST"
