rm -rf /tmp/mrr-stable-init2
mkdir /tmp/mrr-stable-init2
cd /tmp/mrr-stable-init2
gzip -dc /mnt/h/matepad-linux/out/candidate-v56-adsp-usb/initramfs.img | cpio -idmu --quiet
find lib/firmware -type f | grep -E 'ath11k|mrr_htnv|bdwlan|a650|adsp|slpi|cdsp|venus' | head -100
find bin -maxdepth 1 -type f | grep -E 'mrr|desktop|radio|bluetooth|wifi' | head -100