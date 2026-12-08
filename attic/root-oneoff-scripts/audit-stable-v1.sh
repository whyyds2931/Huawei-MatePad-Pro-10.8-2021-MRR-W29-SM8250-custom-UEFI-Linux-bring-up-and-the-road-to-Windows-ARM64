set -e
out=/mnt/h/matepad-linux/out/stable-v1
echo '--- menu ---'
mtype -i "$out/mrr-w29-esp.img" ::/simpleinit.uefi.conf
echo '--- payload hashes ---'
cat "$out/SHA256SUMS"
echo '--- dtb status ---'
for n in /soc@0/sound /soc@0/soundwire@3210000 /soc@0/soundwire@3230000 /soc@0/remoteproc@17300000 /soc@0/pcie@1c00000; do printf '%s: ' "$n"; fdtget -t s "$out/sm8250-huawei-mrr-w29-radios.dtb" "$n" status 2>/dev/null || echo '(absent)'; done
echo '--- firmware ---'
rm -rf /tmp/stable-v1-check; mkdir /tmp/stable-v1-check; cd /tmp/stable-v1-check; gzip -dc "$out/initramfs.img" | cpio -t 2>/dev/null | grep -E 'ath11k/QCA6390|qca/(htbtfw20|mrr_htnv20)|mrr_gt7382' | head -30