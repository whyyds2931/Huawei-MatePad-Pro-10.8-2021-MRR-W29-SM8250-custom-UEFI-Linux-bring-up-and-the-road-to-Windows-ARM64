#!/usr/bin/env bash
# Build-only v72b recovery FIT package. This script never flashes a device.
#
# Kernel  : out/candidate-v72b-pd/Image-mrr-w29.gz
#           (v70 baseline + bounded QRTR HELLO schedule + RX trace)
# Ramdisk : out/stable-v1/initramfs.img, used byte-identical (v61's own)
# DTB     : v71 protection-domain DTB, byte-identical to out/candidate-v71-pd
#
# boot, patch and userdata are never touched; only recovery and
# recovery_vbmeta images are produced.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v72b-pd"
STABLE="$ROOT/out/stable-v1"
readback="$ROOT/out/dualboot-readback"
tools="$ROOT/out/research/linux-on-arm-matepad11/tools/vendor"
mkbootimg="$tools/mkbootimg/mkbootimg.py"
unpack="$tools/mkbootimg/unpack_bootimg.py"
avbtool="$tools/avbtool/avbtool.py"
mkimage="$ROOT/build/u-boot-2026.10/tools/mkimage"
stock="$readback/recovery-current.img"
uboot="$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin"
dtb="$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"

for f in "$stock" "$uboot" "$mkimage" "$CANDIDATE/Image-mrr-w29.gz" \
         "$STABLE/initramfs.img" "$dtb"; do
  test -s "$f" || { echo "missing: $f (run scripts/build-candidate-v72b.sh first)" >&2; exit 1; }
done

out="$ROOT/out/dualboot-mrr-w29-v72b"
work="$out/recovery-work"
rm -rf "$out"
mkdir -p "$work/unpacked"
cp -f "$uboot" "$out/u-boot-mrr-w29.bin"

python3 "$unpack" --boot_img "$stock" --out "$work/unpacked" >/dev/null
gzip -9 -c "$uboot" > "$work/u-boot-mrr-w29.bin.gz"

cat > "$work/linux.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 Linux dual-boot FIT v72b";
  #address-cells = <1>;
  images {
    kernel {
      description = "MRR-W29 Linux kernel (v72b QRTR HELLO + RX trace)";
      data = /incbin/("$CANDIDATE/Image-mrr-w29.gz");
      type = "kernel";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* 0x91000000 sits inside MRR-W29's cdsp-secure-heap reservation
       * (0x8e100000..0x926fffff); bootm would overwrite that carveout while
       * decompressing, which produced "reserved memory failed" plus an RCU
       * stall in earlier candidates. */
      load = <0xa0000000>;
      entry = <0xa0000000>;
      hash-1 { algo = "sha256"; };
    };
    ramdisk {
      description = "MRR-W29 Linux initramfs (stable-v1, unmodified)";
      data = /incbin/("$STABLE/initramfs.img");
      type = "ramdisk";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      /* The first DRAM bank holds the continuous splash reservation. */
      load = <0xc0000000>;
      hash-1 { algo = "sha256"; };
    };
    fdt {
      description = "MRR-W29 Linux device tree (v57 capture graph)";
      data = /incbin/("$dtb");
      type = "flat_dt";
      arch = "arm64";
      compression = "none";
      load = <0x96000000>;
      hash-1 { algo = "sha256"; };
    };
  };

  configurations {
    default = "conf-1";
    conf-1 {
      description = "MRR-W29 Linux v72b";
      kernel = "kernel";
      ramdisk = "ramdisk";
      fdt = "fdt";
      hash-1 { algo = "sha256"; };
    };
  };
};
EOF
"$mkimage" -f "$work/linux.its" "$work/linux.fit" >/dev/null

fit_size=$(stat -c %s "$work/linux.fit")
fit_offset=$((0x02000000))
recovery_size=$((96*1024*1024))
test "$((fit_offset + fit_size))" -lt "$recovery_size" || {
  echo "FIT exceeds recovery partition: offset=$fit_offset size=$fit_size" >&2; exit 1;
}
test "$fit_size" -le "$((0x4000 * 4096))" || {
  echo "FIT exceeds U-Boot recovery read window: size=$fit_size" >&2; exit 1;
}

cp "$stock" "$out/recovery-mrr-w29.img"

python3 "$mkbootimg" \
  --kernel "$work/u-boot-mrr-w29.bin.gz" \
  --ramdisk "$work/unpacked/ramdisk" \
  --dtb "$work/unpacked/dtb" \
  --recovery_dtbo "$work/unpacked/recovery_dtbo" \
  --pagesize 4096 --header_version 2 --base 0 \
  --kernel_offset 0x00008000 --ramdisk_offset 0x02000000 \
  --dtb_offset 0x01f00000 --tags_offset 0x00000100 \
  --os_version 11.0.0 --os_patch_level 2020-11 \
  --cmdline 'earlycon=msm_geni_serial,0x998000 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm androidboot.selinux=enforce unmovable_isolate1=2:256M,3:312M,4:348M buildvariant=user' \
  --output "$work/recovery-header.img"
test "$(stat -c %s "$work/recovery-header.img")" -le "$recovery_size"
dd if="$work/recovery-header.img" of="$out/recovery-mrr-w29.img" bs=1M count=96 conv=notrunc status=none

dd if="$work/linux.fit" of="$out/recovery-mrr-w29.img" bs=1M seek=$((fit_offset / 1048576)) conv=notrunc status=none
cmp -n "$fit_size" <(dd if="$out/recovery-mrr-w29.img" bs=1M skip=$((fit_offset / 1048576)) count=$(((fit_size + 1048575) / 1048576)) 2>/dev/null) "$work/linux.fit" || {
  echo "embedded FIT verification failed" >&2
  exit 1
}

python3 "$avbtool" make_vbmeta_image --flags 2 --padding_size 1048576 \
  --output "$out/recovery_vbmeta-mrr-w29-unlocked.img" >/dev/null

(cd "$out" && sha256sum recovery-mrr-w29.img recovery_vbmeta-mrr-w29-unlocked.img \
  > DUALBOOT-SHA256SUMS)
printf 'FIT offset: 0x%x (%d) size: %d bytes\n' "$fit_offset" "$fit_offset" "$fit_size" > "$out/DUALBOOT-MANIFEST.txt"
printf 'kernel    : %s\n' "$(sha256sum "$CANDIDATE/Image-mrr-w29.gz" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'dtb       : %s (v71-pd, unmodified)\n' "$(sha256sum "$dtb" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'ramdisk   : %s (stable-v1, unmodified)\n' "$(sha256sum "$STABLE/initramfs.img" | awk '{print $1}')" >> "$out/DUALBOOT-MANIFEST.txt"
printf 'recovery image is not flashed; vbmeta is unlocked opt-in only\n' >> "$out/DUALBOOT-MANIFEST.txt"

cat > "$out/V72B-STATUS.txt" <<'EOF'
Recovery FIT v72b (build only; NOT flashed).

Changes versus the v70 kernel, all inside net/qrtr (126 added lines, none
removed, three files):
  1. A HELLO is handed to the IPCRTR endpoint three times, at 3 s / 13 s / 23 s
     after qcom_smd_qrtr_probe().  Bounded on purpose: a just-started remoteproc
     may not have published rx intents yet, so one lone shot could not be told
     apart from "the remote never answers at all".
  2. qrtr_endpoint_post() now prints an RX line for the first 32 accepted
     packets (type/src/dst plus the node id just assigned).  Without this the
     "did the remote answer" checkpoint of the experiment is unobservable.
  3. remove() sets a removing flag, then cancel_delayed_work_sync(), then
     unregisters the endpoint, so no shot can run after unregistration.

Still excluded: hello_sent state, tx_backlog, -EAGAIN gating of non-HELLO
packets, unbounded retry, DTS changes, PDR/protection-domain, FTRACE.
scripts/build-candidate-v72b.sh fails the build if any of these reappears.

DTB is the v71 protection-domain graph (4 x qcom,protection-domain), byte for byte, so this run differs from v70 in
exactly one subsystem: QRTR.

Read the serial log in this order:
  1. "qrtr: HELLO enqueue node=-1(0xffffffff) src=1/0 dst=4294967295/0 len=20"
     node=-1 is the AUTO endpoint; for control packets qrtr_node_enqueue()
     writes that into dst_node_id, so the frame carries the broadcast node id.
     This is mainline AUTO semantics, not the vendor's unicast net-id=2.
  2. "qrtr-smd: xmit len=20 rc=0"      printed inside ep->xmit()
  3. "qrtr: HELLO xmit returned 0"     then "qrtr-smd: HELLO 1/3 done, rc=0"
  4. any "qrtr: RX ..." line           the remote really answered
  5. "qrtr: RX ... node_nid=2"         a remote packet was accepted and the
                                       node table got an entry

Interpretation limits (a single line never proves a hypothesis):
  rc=0                       local glink accepted it; says nothing about the DSP
  rc=-ETIMEDOUT              rx intent request timed out; H1 and H2 are still
                             indistinguishable here, because a fresh remoteproc
                             legitimately has no rx intents
  IRQ grows but no RX line   inbound arrived and was rejected before the trace
  all three shots fail, no RX, no IRQ growth over ~30 s
                             raises H2 (ADSP application layer not running),
                             but still is not proof

Bring the serial console up BEFORE flashing.  Rollback targets:
out/dualboot-mrr-w29-v61/ (stable), out/dualboot-mrr-w29-v70/ (baseline),
out/dualboot-mrr-w29-v72a1/ (previous diagnostic build).
EOF
echo "built recovery FIT v72b: $out"
