#!/usr/bin/env bash
# Offline self-test for scripts/resize-linux-image.sh.
#
# Everything happens on a copy of the delivered image; the artifact itself is
# never touched.  No root, no loop device, no mount.
#
#   scripts/test-resize-linux-image.sh [image]
set -uo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF="$ROOT/config/arch-image.conf"
# shellcheck disable=SC1090
. "$CONF"
SRC="${1:-${ARCH_WORK:-$HOME/mrr-arch-build}/artifacts/arch-root.img}"
WORK="${RESIZE_TEST_WORK:-$HOME/mrr-resize-test}"
REPORT="${RESIZE_TEST_REPORT:-$ROOT/out/arch-v1/resize-selftest.txt}"
TOOL="$ROOT/scripts/resize-linux-image.sh"

[ -f "$SRC" ] || { echo "error: image not found: $SRC" >&2; exit 1; }
mkdir -p "$WORK"
PASS=0 FAIL=0
: > /tmp/resize-selftest.$$
exec > >(tee -a /tmp/resize-selftest.$$) 2>&1

ok()   { echo "  PASS  $*"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL  $*"; FAIL=$((FAIL+1)); }
step() { echo; echo "== $*"; }

echo "# resize self-test"
echo "# image: $SRC"
echo "# work : $WORK"
echo "# time : $(date -u '+%Y-%m-%dT%H:%M:%SZ')"

IMG="$WORK/arch-root-copy.img"
step "preparing a sparse copy"
rm -f "$IMG"
cp --sparse=always "$SRC" "$IMG" || { echo 'copy failed'; exit 1; }
echo "  apparent: $(du -h --apparent-size "$IMG" | cut -f1)  allocated: $(du -h "$IMG" | cut -f1)"

SIZE0=$(stat -c %s "$IMG")
BLOCKS0=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
UUID0=$(blkid -o value -s UUID "$IMG")
echo "  size=$SIZE0 blocks=$BLOCKS0 uuid=$UUID0"

step "case 1: --dry-run must not modify the image"
"$TOOL" --image "$IMG" --dry-run --size 18GiB >/dev/null 2>&1
rc=$?
SIZE1=$(stat -c %s "$IMG")
[ "$rc" = 0 ] && [ "$SIZE1" = "$SIZE0" ] && ok 'dry run exits 0 and leaves the image untouched' \
    || bad "dry run rc=$rc size $SIZE0 -> $SIZE1"

step "case 2: grow by 2 GiB"
"$TOOL" --image "$IMG" --size 18GiB --yes >/tmp/resize-grow.log 2>&1
rc=$?
SIZE2=$(stat -c %s "$IMG")
BLOCKS2=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
UUID2=$(blkid -o value -s UUID "$IMG")
echo "  rc=$rc size=$SIZE2 blocks=$BLOCKS2 uuid=$UUID2"
[ "$rc" = 0 ] && ok 'resize reported success' || { bad "resize rc=$rc"; tail -5 /tmp/resize-grow.log; }
[ "$SIZE2" = $((16 * 1024 * 1024 * 1024 + 2 * 1024 * 1024 * 1024)) ] && ok 'logical size is 18 GiB' || bad "logical size $SIZE2"
[ "${BLOCKS2:-0}" -gt "${BLOCKS0:-0}" ] && ok "ext4 block count grew ($BLOCKS0 -> $BLOCKS2)" || bad 'block count did not grow'
[ "$UUID2" = "$UUID0" ] && ok 'UUID unchanged' || bad "UUID changed $UUID0 -> $UUID2"
if e2fsck -fn "$IMG" >/tmp/resize-fsck.log 2>&1; then ok 'e2fsck -fn clean after resize'; else bad 'e2fsck -fn failed after resize'; tail -5 /tmp/resize-fsck.log; fi
grep -q 'RESIZE OK' /tmp/resize-grow.log && ok 'log records RESIZE OK' || bad 'log missing RESIZE OK'

step "case 3: shrinking must be refused"
"$TOOL" --image "$IMG" --size 12GiB --yes >/tmp/resize-shrink.log 2>&1
rc=$?
[ "$rc" != 0 ] && ok 'shrink refused (non-zero exit)' || bad 'shrink was allowed'
[ "$(stat -c %s "$IMG")" = "$SIZE2" ] && ok 'image unchanged after refused shrink' || bad 'image changed after refused shrink'

step "case 4: exceeding ARCH_IMAGE_MAX_SIZE must be refused"
"$TOOL" --image "$IMG" --size 64GiB --yes >/tmp/resize-max.log 2>&1
rc=$?
[ "$rc" != 0 ] && ok "grow beyond ${ARCH_IMAGE_MAX_SIZE} refused" || bad 'grow beyond the maximum was allowed'

step "case 5: concurrent run must be blocked by the lock"
touch "$IMG.resize.lock"
"$TOOL" --image "$IMG" --size 20GiB --yes >/tmp/resize-lock.log 2>&1
rc=$?
[ "$rc" != 0 ] && grep -qi 'lock' /tmp/resize-lock.log && ok 'second writer blocked by lock' || bad "lock not enforced (rc=$rc)"
rm -f "$IMG.resize.lock"

step "case 6: corrupt image must be refused by the fsck preflight"
BAD="$WORK/corrupt.img"
cp --sparse=always "$SRC" "$BAD"
# Zero the primary superblock (offset 1024).  Anything less deterministic can
# leave the filesystem still clean and make this case meaningless.
dd if=/dev/zero of="$BAD" bs=1024 seek=1 count=2 conv=notrunc status=none 2>/dev/null
"$TOOL" --image "$BAD" --size 20GiB --yes >/tmp/resize-bad.log 2>&1
rc=$?
if [ "$rc" != 0 ]; then ok 'corrupt image rejected by preflight'; else bad 'corrupt image accepted'; fi
[ "$(stat -c %s "$BAD")" = "$SIZE0" ] && ok 'corrupt image not grown' || bad 'corrupt image was modified'
rm -f "$BAD"

step "result"
echo "  passed: $PASS  failed: $FAIL"
{
    echo "# resize self-test report"
    echo "image:   $SRC"
    echo "time:    $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "host:    $(uname -sr)"
    echo "e2fsprogs: $(mke2fs -V 2>&1 | head -1)"
    echo "result:  $([ "$FAIL" = 0 ] && echo PASS || echo FAIL) (passed=$PASS failed=$FAIL)"
    echo "detail:  $IMG"
} > "$REPORT"
cat /tmp/resize-selftest.$$ >> "$REPORT"
rm -f /tmp/resize-selftest.$$
echo "  report: $REPORT"
[ "$FAIL" = 0 ]
