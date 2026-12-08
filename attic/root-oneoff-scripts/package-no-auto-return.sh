set -euo pipefail
root=/mnt/h/matepad-linux
out=$root/out/stable-v1-no-auto-return
rm -rf "$out"
mkdir -p "$out"
cp -f "$root/out/stable-v1/"{mrr-w29-esp.img,initramfs.img,Image-mrr-w29,Image-mrr-w29.gz,kernel.config,mrr_gt7382.ko,sm8250-huawei-mrr-w29-radios.dtb,simpleinit.uefi.conf} "$out/"
cp -f "$root/out/stable-v1-no-auto-return-uefi/boot-uefi-v2.img" "$out/boot-uefi-v2.img"
python3 "$root/scripts/pack_patch.py" "$out/mrr-w29-esp.img" "$root/out/preflash-v2/boot.img" "$out/mrr-w29-patch-no-auto-return.img"
cat > "$out/STATUS.txt" <<EOF
Stable v1 no-auto-return candidate (not flashed).

This replaces only the UEFI boot image and patch. AutoReturnDxe is compiled
with permanent-boot mode, so it does not rewrite the stock boot partition.
The Linux/HarmonyOS menu remains in the ESP. Android chainload is experimental.

WARNING: v19/v20 previously exposed a SimpleInit early exception; hardware
validation is required. Fastboot recovery remains available by flashing the
known v18 boot and patch.
EOF
sha256sum "$out/boot-uefi-v2.img" "$out/mrr-w29-patch-no-auto-return.img" "$out/mrr-w29-esp.img" > "$out/SHA256SUMS"