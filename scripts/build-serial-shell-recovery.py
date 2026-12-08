#!/usr/bin/env python3
"""Build a userdata-independent USB serial diagnostic recovery."""
import gzip, hashlib, importlib.util, os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out/usb-charge-safe-v2"
OUT = Path(os.environ.get("SERIAL_SHELL_OUT", ROOT / "out/serial-shell-recovery"))
WORK = OUT / "_work"
spec = importlib.util.spec_from_file_location("rekey", ROOT / "scripts/rekey-arch-fit.py")
rekey = importlib.util.module_from_spec(spec); assert spec.loader; spec.loader.exec_module(rekey)

INIT = b'''#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t tmpfs tmpfs /run 2>/dev/null || true
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null || true
printf '\033[2J\033[H' > /dev/tty1
echo 'MRR USB SERIAL DIAGNOSTIC - NO USERDATA OR DESKTOP' > /dev/console
dmesg > /run/dmesg-boot.txt
(
  while :; do
    if [ -c /dev/ttyGS0 ]; then
      /sbin/getty -L -n -l /bin/mrr-serial-shell 115200 ttyGS0 vt100
    fi
    sleep 1
  done
) &
(
  while :; do
    {
      echo '--- MRR USB STATE ---'
      cat /proc/uptime
      echo -n 'UDC: '; ls /sys/class/udc 2>/dev/null || true
      for u in /sys/class/udc/*; do
        [ -d "$u" ] || continue
        echo "$u state=$(cat "$u/state" 2>/dev/null) speed=$(cat "$u/current_speed" 2>/dev/null)"
      done
      echo -n 'ttyGS0: '; [ -c /dev/ttyGS0 ] && echo present || echo absent
      echo 'deferred:'
      cat /sys/kernel/debug/devices_deferred 2>/dev/null | grep -Ei 'usb|dwc|phy|typec|gcc|rpmh' || true
      echo 'recent usb log:'
      dmesg | grep -Ei 'dwc3|g_serial|gadget|UDC|usb|phy|typec' | tail -25
    } > /run/usb-state.txt
    cat /run/usb-state.txt > /dev/console
    sleep 10
  done
) &
# Stay in the diagnostic initramfs even when the UDC never configures.  The
# framebuffer console remains our evidence channel when USB itself is broken.
while :; do
  /bin/sh </dev/console >/dev/console 2>&1
  sleep 1
done
'''

def main():
    OUT.mkdir(parents=True, exist_ok=True); WORK.mkdir(parents=True, exist_ok=True)
    rec = (BASE / "recovery-usb-charge-safe-v2.img").read_bytes()
    fit = rec[rekey.FIT_OFFSET:]
    total = int.from_bytes(fit[4:8], "big")
    fit = fit[:total]
    parts = rekey.fit_parts(fit)
    kernel_fit = os.environ.get("SERIAL_KERNEL_FIT")
    if kernel_fit:
        parts["images/kernel"] = rekey.fit_parts(Path(kernel_fit).read_bytes())["images/kernel"]
    cpio = gzip.decompress(parts["images/ramdisk"])
    new_cpio, n = rekey.cpio_replace(cpio, {b"init": INIT})
    if n != 1: raise SystemExit(f"init replacements={n}")
    ramdisk = gzip.compress(new_cpio, 9, mtime=0)
    (WORK / "Image.gz").write_bytes(parts["images/kernel"])
    (WORK / "ramdisk.img").write_bytes(ramdisk)
    dtb_override = os.environ.get("SERIAL_DTB")
    (WORK / "board.dtb").write_bytes(
        Path(dtb_override).read_bytes() if dtb_override else parts["images/fdt"]
    )
    out_fit = WORK / "fit.img"
    rekey.build_fit({"kernel": str(WORK / "Image.gz"), "ramdisk": str(WORK / "ramdisk.img"), "fdt": str(WORK / "board.dtb")},
                    "MRR-W29 userdata-independent serial shell", str(out_fit), str(ROOT / "build/u-boot-2026.10/tools/mkimage"))
    nf = out_fit.read_bytes()
    out_rec = OUT / "recovery-serial-shell.img"
    out_rec.write_bytes(rec[:rekey.FIT_OFFSET] + nf + bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - len(nf)))
    vb = OUT / "recovery_vbmeta-serial-shell-unlocked.img"
    vb.write_bytes((BASE / "recovery_vbmeta-usb-charge-safe-v2-unlocked.img").read_bytes())
    (OUT / "SHA256SUMS").write_text(f"{hashlib.sha256(out_rec.read_bytes()).hexdigest()}  {out_rec.name}\n{hashlib.sha256(vb.read_bytes()).hexdigest()}  {vb.name}\n")
    print(out_rec)
    print("kernel", hashlib.sha256(parts["images/kernel"]).hexdigest())
    print("dtb", hashlib.sha256((WORK / "board.dtb").read_bytes()).hexdigest())
    print("ramdisk", len(parts["images/ramdisk"]), "->", len(ramdisk))

if __name__ == "__main__": main()
