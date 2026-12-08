#!/bin/sh
# Install the optional radio desktop layer and GPU test tools into the active
# Linux desktop root. This does not touch Android userdata directly; it writes
# only through the currently mounted Linux desktop root.
set -eu
ROOT="${MRR_DESKTOP_ROOT:-/run/mrr-desktop-image}"
ARCHIVE="${1:?usage: install-stable-v1-desktop-addons.sh /path/alpine-radio-desktop.tar.gz}"
[ -d "$ROOT" ] || { echo "desktop root is not mounted: $ROOT" >&2; exit 1; }
[ -s "$ARCHIVE" ] || { echo "missing addon archive: $ARCHIVE" >&2; exit 1; }

mkdir -p "$ROOT/usr/local/bin" "$ROOT/usr/local/share/mrr-gpu-tests"
tar -xzf "$ARCHIVE" -C "$ROOT" --skip-old-files
# The GPU tests are shipped beside the archive, not inside it.  The old script
# accidentally looked at the host /usr and therefore silently skipped them.
SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
GPU_DIR=${MRR_GPU_TESTS_DIR:-"$SELF_DIR/../out/stable-v1/desktop-addons/gpu-tests"}
for test in mrr-gpu-render-test mrr-gpu-scanout-test mrr-gpu-scanout-test2; do
  [ -x "$GPU_DIR/$test" ] || { echo "missing GPU test: $GPU_DIR/$test" >&2; exit 1; }
  cp -f "$GPU_DIR/$test" "$ROOT/usr/local/share/mrr-gpu-tests/$test"
  cp -f "$GPU_DIR/$test" "$ROOT/usr/local/bin/$test"
  chmod 755 "$ROOT/usr/local/share/mrr-gpu-tests/$test" "$ROOT/usr/local/bin/$test"
done
echo 'stable-v1 desktop radio layer and GPU tests installed; restart the desktop before testing.'
