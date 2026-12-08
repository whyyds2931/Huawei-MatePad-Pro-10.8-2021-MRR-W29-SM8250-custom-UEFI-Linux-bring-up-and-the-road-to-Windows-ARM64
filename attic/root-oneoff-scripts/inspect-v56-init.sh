set -e
rm -rf /tmp/mrr-stable-init
mkdir /tmp/mrr-stable-init
cd /tmp/mrr-stable-init
gzip -dc /mnt/h/matepad-linux/out/candidate-v56-adsp-usb/initramfs.img | cpio -idmu --quiet
sed -n '1,240p' init
find etc -maxdepth 2 -type f -print -exec sh -c 'echo ---$1; head -80 "$1"' _ {} \; | head -400