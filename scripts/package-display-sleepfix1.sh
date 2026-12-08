#!/usr/bin/env bash
# Repack only the verified RT8555 module; keep audio kernel/DT/boot stage.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/arch-flash-dual-sync6-primary-audio1"
NAME_TAG=dual-sync6-primary-audio1-sleepfix1
OUT="$ROOT/out/arch-flash-$NAME_TAG"
WORK="$ROOT/.scratch/$NAME_TAG"
MODULE="$ROOT/out/sleepfix1/mrr_rt8555.ko"
RAMDISK="$WORK/initramfs-$NAME_TAG.img"
mkdir -p "$WORK"
test "$(sha256sum "$BASE/Image-mrr-w29" | cut -d' ' -f1)" = a683b7457ae752ac424bcac947384daed1bfd6a8bc4b97297cdc9d4498e47230
test "$(sha256sum "$BASE/dual-sync6-primary-audio1.dtb" | cut -d' ' -f1)" = d7da66c0232f4711db3ffb224f55bf919f6aebd77e8b01af1c59d1fdb767c29f
test "$(sha256sum "$MODULE" | cut -d' ' -f1)" = d8166ac795bc08d336f58a8881769410b2666ab1072b9c2c302384913eba2988
python3 - "$ROOT" "$BASE/initramfs-arch-disp-v23-rt8555-dual-sync6.img" "$MODULE" "$RAMDISK" <<'PY'
import gzip, hashlib, importlib.util, pathlib, sys
root, source, module, dest = map(pathlib.Path, sys.argv[1:])
assert hashlib.sha256(source.read_bytes()).hexdigest() == '97fdeac33c6fd36496acf3e9aeffd49c34fd18e98ba294bcc8171879f76332a8'
spec=importlib.util.spec_from_file_location('inspect_cpio', root/'scripts/inspect-initramfs.py')
cpio=importlib.util.module_from_spec(spec); spec.loader.exec_module(cpio)
raw=gzip.decompress(source.read_bytes()); result=bytearray(); pos=0; count=0
while True:
    start=pos
    assert raw[pos:pos+6] == b'070701'
    header=bytearray(raw[pos:pos+110])
    size=int(header[54:62],16); namesize=int(header[94:102],16)
    name=raw[pos+110:pos+110+namesize-1].decode()
    body_start=(pos+110+namesize+3)&~3
    end=(body_start+size+3)&~3
    if name.removeprefix('./') == 'lib/modules/mrr_rt8555.ko':
        body=module.read_bytes(); count+=1
        header[54:62]=f'{len(body):08x}'.encode()
        result.extend(header); result.extend(raw[start+110:body_start]); result.extend(body)
        result.extend(b'\0'*(-len(result)%4))
    else:
        result.extend(raw[start:end])
    pos=end
    if name == 'TRAILER!!!':
        result.extend(raw[pos:]); break
assert count == 1
dest.write_bytes(gzip.compress(bytes(result),mtime=0))
a,b=cpio.load(source),cpio.load(dest)
assert a.keys()==b.keys()
changed=[name for name in a if a[name]!=b[name]]
assert changed==['lib/modules/mrr_rt8555.ko'], changed
print('PASS: only archive member changed:',changed[0])
PY
PKG_NAME="$NAME_TAG" OUT="$OUT" RAMDISK="$RAMDISK" KERNEL="$BASE/Image-mrr-w29" \
 DTB="$BASE/dual-sync6-primary-audio1.dtb" \
 RECOVERY_BASE="$BASE/recovery-dual-sync6-primary-audio1.img" \
 VBMETA_BASE="$BASE/recovery_vbmeta-dual-sync6-primary-audio1-unlocked.img" \
 bash "$ROOT/scripts/package-arch-flash.sh" > "$WORK/package.log"
cp "$MODULE" "$OUT/"
mkdir -p "$OUT/rootfs-payload"
cp "$MODULE" "$ROOT/scripts/mrr-display-backlight.py" \
 "$ROOT/scripts/install-mrr-display-sleepfix.sh" \
 "$ROOT/config/systemd/mrr-display-backlight.service" "$OUT/rootfs-payload/"
cat > "$OUT/STATUS.txt" <<'EOF'
Sleepfix1: base dual-sync6-primary-audio1, only RT8555 module in ramdisk replaced.
Kernel, Primary audio DT and first 32 MiB boot stage unchanged.
Module adds paired brightness=0/bl_power blanking with on-level restoration.
Live hardware module test + 6 evdev wake cycles passed; user confirmed physical
power-button off, completely dark backlight, double-tap and button wake.
Needs rootfs mrr-display-backlight.service and PowerDevil policy from the
sleepfix installer. Audio stereo/S16 configuration also resides in rootfs.
Does not enable system suspend or claim S2idle/hibernation support.
Boot with fastboot reboot recovery. Original audio1 bundle is the rollback.
EOF
(cd "$OUT" && sha256sum recovery-*.img recovery_vbmeta-*.img Image-mrr-w29 *.dtb initramfs-*.img mrr_rt8555.ko rootfs-payload/* > SHA256SUMS)
(cd "$OUT" && sha256sum -c SHA256SUMS)
