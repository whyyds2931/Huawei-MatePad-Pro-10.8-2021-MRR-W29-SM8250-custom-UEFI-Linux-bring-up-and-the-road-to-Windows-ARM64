#!/usr/bin/env python3
"""Build a dynamic-userdata recovery FIT from the verified mic4 baseline."""
import gzip, hashlib, importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out/mic4-smp2p13"
OUT = ROOT / "out/userdata-auto"
WORK = OUT / "_work"
spec = importlib.util.spec_from_file_location("rekey", ROOT / "scripts/rekey-arch-fit.py")
rekey = importlib.util.module_from_spec(spec); assert spec.loader; spec.loader.exec_module(rekey)

def patch_arch(b: bytes) -> bytes:
    s = b.decode()
    ins = '''geometry_match() {
    [ "${1:-}" = auto ] || [ "${2:-}" = auto ] || [ "$1" = "$2" ]
}
uuid_match() {
    [ "${MRR_USERDATA_UUID:-}" = auto ] || [ "$1" = "${MRR_USERDATA_UUID:-}" ]
}

'''
    s = s.replace("# Convert a size such as", ins + "# Convert a size such as", 1)
    s = s.replace('[ "$(cat "$entry/start" 2>/dev/null || echo -1)" = "$MRR_USERDATA_START" ] || continue', 'geometry_match "$(cat "$entry/start" 2>/dev/null || echo -1)" "$MRR_USERDATA_START" || continue')
    s = s.replace('[ "$(cat "$entry/size" 2>/dev/null || echo -1)" = "$MRR_USERDATA_SECTORS" ] || continue', 'geometry_match "$(cat "$entry/size" 2>/dev/null || echo -1)" "$MRR_USERDATA_SECTORS" || continue')
    s = s.replace('if [ "$partname" = userdata ] && [ "$uuid" = "$MRR_USERDATA_UUID" ]; then', 'if [ "$partname" = userdata ] && uuid_match "$uuid"; then')
    s = s.replace('[ "$uuid" = "$MRR_USERDATA_UUID" ] || continue', 'uuid_match "$uuid" || continue')
    s = s.replace('[ "$(blockdev --getsize64 "$device")" = "$MRR_USERDATA_BYTES" ] ||', '[ "${MRR_USERDATA_BYTES:-auto}" = auto ] || [ "$(blockdev --getsize64 "$device")" = "$MRR_USERDATA_BYTES" ] ||')
    s = s.replace('[ "$uuid" = "$MRR_USERDATA_UUID" ] || fail "userdata UUID mismatch: $device ($uuid)"', 'uuid_match "$uuid" || fail "userdata UUID mismatch: $device ($uuid, expected $MRR_USERDATA_UUID)"')
    return s.encode()

def patch_desktop(b: bytes) -> bytes:
    s = b.decode()
    anchor = "set -eu\n"
    ins = '''set -eu
CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
MRR_USERDATA_START=26062848
MRR_USERDATA_SECTORS=219480064
MRR_USERDATA_BYTES=112373792768
MRR_USERDATA_UUID=92975890-18a5-4724-917a-ef4ca85f99af
[ -r "$CONFIG" ] && . "$CONFIG"
geometry_match() { [ "${1:-}" = auto ] || [ "${2:-}" = auto ] || [ "$1" = "$2" ]; }
uuid_match() { [ "${MRR_USERDATA_UUID:-}" = auto ] || [ "$1" = "${MRR_USERDATA_UUID:-}" ]; }
'''
    s = s.replace(anchor, ins, 1)
    s = s.replace('[ "$(cat "$entry/start" 2>/dev/null || echo -1)" = 26062848 ] || continue', 'geometry_match "$(cat "$entry/start" 2>/dev/null || echo -1)" "$MRR_USERDATA_START" || continue')
    s = s.replace('[ "$(cat "$entry/size" 2>/dev/null || echo -1)" = 219480064 ] || continue', 'geometry_match "$(cat "$entry/size" 2>/dev/null || echo -1)" "$MRR_USERDATA_SECTORS" || continue')
    s = s.replace('if [ "$partname" = userdata ] && [ "$uuid" = f9cc368c-cfb2-41df-8948-cd34b2e739da ]; then', 'if [ "$partname" = userdata ] && uuid_match "$uuid"; then')
    s = s.replace('[ "$(blkid "$device_name" 2>/dev/null | sed -n \'s/.*UUID="\\([^"\\]*\\)".*/\\1/p\')" = f9cc368c-cfb2-41df-8948-cd34b2e739da ] || continue', 'uuid_match "$(blkid "$device_name" 2>/dev/null | sed -n \'s/.*UUID="\\([^"\\]*\\)".*/\\1/p\')" || continue')
    s = s.replace('[ "$(blockdev --getsize64 "$device")" = 112373792768 ] || fail "userdata size mismatch: $device"', '[ "${MRR_USERDATA_BYTES:-auto}" = auto ] || [ "$(blockdev --getsize64 "$device")" = "$MRR_USERDATA_BYTES" ] || fail "userdata size mismatch: $device"')
    s = s.replace('[ "$uuid" = f9cc368c-cfb2-41df-8948-cd34b2e739da ] || fail "userdata UUID mismatch: $device ($uuid)"', 'uuid_match "$uuid" || fail "userdata UUID mismatch: $device ($uuid, expected $MRR_USERDATA_UUID)"')
    return s.encode()

def main():
    OUT.mkdir(parents=True, exist_ok=True); WORK.mkdir(parents=True, exist_ok=True)
    fit = (BASE / "fit-mic4-smp2p13.img").read_bytes(); rec = (BASE / "recovery-mic4-smp2p13.img").read_bytes()
    parts = rekey.fit_parts(fit); cpio = gzip.decompress(parts["images/ramdisk"])
    conf = rekey.cpio_get(cpio, b"etc/arch-image.conf"); arch = rekey.cpio_get(cpio, b"bin/mrr-mount-arch"); desk = rekey.cpio_get(cpio, b"bin/mrr-mount-desktop")
    if not conf or not arch or not desk: raise SystemExit("required initramfs files missing")
    c = "\n".join(x for x in conf.decode().splitlines() if not x.startswith("MRR_USERDATA_")) + "\nMRR_USERDATA_START=auto\nMRR_USERDATA_SECTORS=auto\nMRR_USERDATA_BYTES=auto\nMRR_USERDATA_UUID=auto\n"
    new_cpio, n = rekey.cpio_replace(cpio, {b"etc/arch-image.conf": c.encode(), b"bin/mrr-mount-arch": patch_arch(arch), b"bin/mrr-mount-desktop": patch_desktop(desk)})
    if n != 3: raise SystemExit(f"cpio replacements={n}")
    (WORK / "Image.gz").write_bytes(parts["images/kernel"]); (WORK / "ramdisk.img").write_bytes(gzip.compress(new_cpio, 9, mtime=0)); (WORK / "board.dtb").write_bytes(parts["images/fdt"])
    out_fit = WORK / "fit.img"
    rekey.build_fit({"kernel": str(WORK / "Image.gz"), "ramdisk": str(WORK / "ramdisk.img"), "fdt": str(WORK / "board.dtb")}, "MRR-W29 dynamic userdata locator", str(out_fit), str(ROOT / "build/u-boot-2026.10/tools/mkimage"))
    nf = out_fit.read_bytes(); out_rec = OUT / "recovery-userdata-auto.img"; out_rec.write_bytes(rec[:rekey.FIT_OFFSET] + nf + bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - len(nf)))
    vb = OUT / "recovery_vbmeta-userdata-auto-unlocked.img"; vb.write_bytes((BASE / "recovery_vbmeta-mic4-smp2p13-unlocked.img").read_bytes())
    (OUT / "SHA256SUMS").write_text(f"{hashlib.sha256(out_rec.read_bytes()).hexdigest()}  {out_rec.name}\n{hashlib.sha256(vb.read_bytes()).hexdigest()}  {vb.name}\n")
    print(out_rec); print("ramdisk", len(parts["images/ramdisk"]), "->", len((WORK / "ramdisk.img").read_bytes()))
if __name__ == "__main__": main()
