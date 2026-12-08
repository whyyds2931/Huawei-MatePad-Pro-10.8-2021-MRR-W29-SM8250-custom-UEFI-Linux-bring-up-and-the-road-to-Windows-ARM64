#!/usr/bin/env bash
# Build gravity-v2 by extending gravity-v1's already validated audio image.
# No kernel/DTS/audio rebuild is performed here; v1 remains untouched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE:-$ROOT/out/gravity-v1}"
BUILD_TAG="${BUILD_TAG:-gravity-v2}"
OUT_GRAVITY="${OUT_GRAVITY:-$ROOT/out/$BUILD_TAG}"
RPC_BUILD="${RPC_BUILD:-$ROOT/tmp/hexagonrpc-build-mrr}"
SENSOR_VENDOR_CONFIG="${SENSOR_VENDOR_CONFIG:-}"
SENSOR_ODM_CONFIG="${SENSOR_ODM_CONFIG:-}"
HW_PLATFORM="${HW_PLATFORM:-MTP}"
SENSOR_PATH_COMPAT="${SENSOR_PATH_COMPAT:-0}"
REGISTRY_VERSION="${REGISTRY_VERSION:-4}"
DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v2.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "error: $*" >&2; exit 1; }
for f in "$BASE/Image-mrr-w29" "$BASE/$DTB_NAME" "$BASE/initramfs-gravity-v1.img" \
  "$BASE/recovery-gravity-v1.img" "$BASE/recovery_vbmeta-gravity-v1-unlocked.img"; do
	[[ -s "$f" ]] || die "gravity-v1 artifact missing: $f"
done
[[ -x "$RPC_BUILD/hexagonrpcd-static" ]] || die "static hexagonrpcd missing: $RPC_BUILD/hexagonrpcd-static"
[[ -s "$ROOT/tmp/stock-vendor-sensor/sns_reg_config" ]] || die "stock sns_reg_config missing"
[[ -d "$ROOT/tmp/stock-persist-sensor" ]] || die "stock persist sensor registry missing"
command -v cpio >/dev/null || die "cpio is required"
command -v gzip >/dev/null || die "gzip is required"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"

mkdir -p "$OUT_GRAVITY"
mkdir -p "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v1.img" | \
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)

# Reverse tunnel.  It is statically linked against the cross glibc because
# this initramfs uses musl and does not carry a glibc dynamic loader.
install -Dm0755 "$RPC_BUILD/hexagonrpcd-static" "$WORK/root/bin/hexagonrpcd"

# HexagonFS root expected by -R.  Use only files extracted from this W29
# firmware; do not invent sensor calibration or channel data.
HFS="$WORK/root/usr/share/qcom/sm8250/huawei/mrr-w29"
mkdir -p "$HFS/sensors/registry" "$HFS/sensors/config" "$HFS/socinfo"
cp -a "$ROOT/tmp/stock-persist-sensor/." "$HFS/sensors/registry/"
if [[ -d "$SENSOR_VENDOR_CONFIG" ]]; then
  cp -a "$SENSOR_VENDOR_CONFIG/." "$HFS/sensors/config/"
fi
if [[ -d "$SENSOR_ODM_CONFIG" ]]; then
  cp -a "$SENSOR_ODM_CONFIG/." "$HFS/sensors/config/"
fi
if [[ -d "$SENSOR_VENDOR_CONFIG" || -d "$SENSOR_ODM_CONFIG" ]]; then
  # hexagonrpcd exposes /vendor/etc/sensors/config; the stock registry names
  # the identical ODM files under /odm, so map only that pathname namespace.
  sed 's#/odm/etc/sensors/config/#/vendor/etc/sensors/config/#g' \
    "$ROOT/tmp/stock-vendor-sensor/sns_reg_config" > "$HFS/sensors/sns_reg.conf"
else
  install -m0644 "$ROOT/tmp/stock-vendor-sensor/sns_reg_config" "$HFS/sensors/sns_reg.conf"
fi
printf 'version=%s\0' "$REGISTRY_VERSION" > "$HFS/sensors/sns_reg_version"
if [[ "$SENSOR_PATH_COMPAT" = 1 ]]; then
	# The W29 registry config names the generated registry below
	# /mnt/vendor/persist/sensors/registry/registry.  Keep the v3 files for
	# compatibility, but also provide the exact parent/version layout used by
	# the stock sensor process.
	printf 'version=%s\0' "$REGISTRY_VERSION" > "$HFS/sensors/registry/sns_reg_version"
	# The rebuilt hexagonrpcd selects its writable-parent mapping only when
	# PREFIX/sensors/persist exists.  Keep the registry in the parent layout
	# expected by sns_registry_sensor, while retaining the legacy sibling path.
	mkdir -p "$HFS/sensors/persist/registry"
	cp -a "$ROOT/tmp/stock-persist-sensor/." "$HFS/sensors/persist/registry/"
	printf 'version=%s\0' "$REGISTRY_VERSION" > "$HFS/sensors/persist/sns_reg_version"
	for f in file1 file2; do
		if [[ -f "$ROOT/tmp/stock-persist-sensor/registry-file1" ]]; then
			cp -f "$ROOT/tmp/stock-persist-sensor/registry-file1" "$HFS/sensors/persist/$f"
		else
			: > "$HFS/sensors/persist/$f"
		fi
	done
	cp -f "$HFS/sensors/registry/sns_reg_config" "$HFS/sensors/persist/sns_reg_config" 2>/dev/null || true
	mkdir -p "$HFS/sensors/registry/registry"
	cp -a "$ROOT/tmp/stock-persist-sensor/." "$HFS/sensors/registry/registry/"
	# The persisted JSON registry is also consumed as a config manifest.  Its
	# ODM entries must use the same vendor namespace exposed by hexagonrpcd;
	# otherwise sns_registry_sensor aborts after probing the absent /odm tree.
	sed 's#/odm/etc/sensors/config/#/vendor/etc/sensors/config/#g' \
		"$ROOT/tmp/stock-persist-sensor/sns_reg_config" > \
		"$HFS/sensors/registry/sns_reg_config"
	cp -f "$HFS/sensors/registry/sns_reg_config" \
		"$HFS/sensors/registry/registry/sns_reg_config"

	# hexagonrpcd maps /vendor/etc through its ADSP library path.  The stock
	# firmware also probes /odm/etc directly, so expose both physical initramfs
	# namespaces with the extracted W29 JSON files.
	mkdir -p "$WORK/root/odm/etc/sensors/config" "$WORK/root/vendor/etc/sensors/config"
	cp -a "$HFS/sensors/config/." "$WORK/root/odm/etc/sensors/config/"
	cp -a "$HFS/sensors/config/." "$WORK/root/vendor/etc/sensors/config/"
fi
printf '%s\n' "$HW_PLATFORM" > "$HFS/socinfo/hw_platform"
printf 'UNKNOWN\n' > "$HFS/socinfo/platform_subtype"
printf '0\n' > "$HFS/socinfo/platform_subtype_id"
printf '65536\n' > "$HFS/socinfo/platform_version"
printf '356\n' > "$HFS/socinfo/soc_id"
printf '2.1\n' > "$HFS/socinfo/revision"

install -Dm0755 "$ROOT/scripts/start-mrr-ssc-gravity-v2.sh" \
  "$WORK/root/bin/start-mrr-ssc-gravity-v2"
python3 - "$WORK/root/init" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
if '/bin/start-mrr-ssc-gravity-v2' not in s:
    marker = '/bin/start-mrr-ssc-gravity'
    if marker in s:
        s = s.replace(marker, '/bin/start-mrr-ssc-gravity-v2')
    else:
        s += '\n/bin/start-mrr-ssc-gravity-v2 > /run/mrr-ssc-start.txt 2>&1 &\n'
p.write_text(s)
PY

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-$BUILD_TAG.img")

gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-$BUILD_TAG.gz"
cat > "$WORK/linux-$BUILD_TAG.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $BUILD_TAG (v102 audio, hexagonrpc sensor registry)";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-$BUILD_TAG.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-$BUILD_TAG.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-$BUILD_TAG.its" "$WORK/linux-$BUILD_TAG.fit" >/dev/null

cp -f "$BASE/recovery-gravity-v1.img" "$OUT_GRAVITY/recovery-$BUILD_TAG.img"
dd if="$WORK/linux-$BUILD_TAG.fit" of="$OUT_GRAVITY/recovery-$BUILD_TAG.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v1-unlocked.img" \
  "$OUT_GRAVITY/recovery_vbmeta-$BUILD_TAG-unlocked.img"
cp -f "$WORK/initramfs-$BUILD_TAG.img" "$OUT_GRAVITY/"
cp -f "$BASE/Image-mrr-w29" "$OUT_GRAVITY/"
cp -f "$BASE/$DTB_NAME" "$OUT_GRAVITY/"
sha256sum "$OUT_GRAVITY/recovery-$BUILD_TAG.img" \
  "$OUT_GRAVITY/recovery_vbmeta-$BUILD_TAG-unlocked.img" \
  "$OUT_GRAVITY/$DTB_NAME" "$OUT_GRAVITY/initramfs-$BUILD_TAG.img" \
  "$OUT_GRAVITY/Image-mrr-w29" > "$OUT_GRAVITY/SHA256SUMS"
cat > "$OUT_GRAVITY/STATUS.txt" <<EOF
${BUILD_TAG} is an independent, not-yet-flashed build.
Audio/Image/DTB baseline: gravity-v1 (v102 audio) byte-for-byte.
Added: statically linked patched hexagonrpcd, W29 sns_reg_config and
persist sensor registry/config, with hexagonrpcd started before mrr-ssc-gravity.
No TDM, SmartPA, WCD, q6routing or microphone parameters were changed.
EOF
echo "$BUILD_TAG artifacts: $OUT_GRAVITY"
