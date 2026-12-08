#!/bin/sh
# Load the v90 audio module closure from the v90 initramfs.
# This is intentionally manual: flashing/booting v90 does not auto-enable it.
set -u

if [ "${AUDIO_EXPERIMENTAL:-0}" != 1 ]; then
    echo 'Legacy v90 audio closure disabled; requires its matching kernel/DT and manual opt-in' >&2
    exit 77
fi

M=/lib/modules/v90
load() {
    name=$1
    module=${name%.ko}
    module=$(printf '%s' "$module" | tr '-' '_')
    if [ -d "/sys/module/$module" ]; then
        return 0
    fi
    echo "insmod $name"
    insmod "$M/$name" || return 1
}

load soundcore.ko || exit 1
load snd.ko || exit 1
load snd-timer.ko || exit 1
load snd-pcm.ko || exit 1
load snd-compress.ko || exit 1
load snd-hwdep.ko || exit 1
load snd-pcm-dmaengine.ko || exit 1
load snd-rawmidi.ko || exit 1
load mc.ko || exit 1
load i2c-qcom-geni.ko || exit 1
load slimbus.ko || exit 1
load soundwire-bus.ko || exit 1
load regmap-sdw.ko || exit 1
load qmi_helpers.ko || exit 1
load qcom_pdr_msg.ko || exit 1
load pdr_interface.ko || exit 1
load apr.ko || exit 1
load qrtr.ko || exit 1
load qrtr-smd.ko || exit 1
load qcom_glink_smem.ko || exit 1
load qcom_common.ko || exit 1
load qcom_sysmon.ko || exit 1
load qcom_pil_info.ko || exit 1
load qcom_q6v5.ko || exit 1
load qcom_q6v5_pas.ko || exit 1
# This minimal initramfs has no userspace remoteproc manager. Start the ADSP
# after the PAS driver binds so APR/Q6 services exist before q6afe/q6asm probe.
for state in /sys/class/remoteproc/*/state; do
    [ -e "$state" ] || continue
    current=$(cat "$state" 2>/dev/null || true)
    if [ "$current" = offline ]; then
        echo "start $state"
        echo start >"$state" || exit 1
    fi
done
sleep 3
load snd-soc-core.ko || exit 1
load soundwire-qcom.ko || exit 1
load snd-usbmidi-lib.ko || exit 1
load snd-usb-audio.ko || exit 1
load soc-usb.ko || exit 1
load snd-soc-qcom-common.ko || exit 1
load snd-soc-qcom-sdw.ko || exit 1
load snd-soc-qcom-offload-utils.ko || exit 1
load pinctrl-lpass-lpi.ko || exit 1
load pinctrl-sm8250-lpass-lpi.ko || exit 1
# WCD938x is split across the common/MBHC/Class-H helpers and its SoundWire
# transport.  Load those providers before the codec itself; otherwise the
# codec fails with unresolved wcd_* symbols and the capture DAI never probes.
load snd-soc-wcd-classh.ko || exit 1
load snd-soc-wcd-common.ko || exit 1
load snd-soc-wcd-mbhc.ko || exit 1
load snd-soc-wcd938x-sdw.ko || exit 1
load snd-soc-wcd938x.ko || exit 1
load snd-soc-lpass-macro-common.ko || exit 1
load snd-soc-lpass-rx-macro.ko || exit 1
load snd-soc-lpass-tx-macro.ko || exit 1
load snd-soc-lpass-va-macro.ko || exit 1
load snd-soc-aw882xx.ko || exit 1
load snd-q6dsp-common.ko || exit 1
load q6core.ko || exit 1
load q6afe.ko || exit 1
load q6afe-dai.ko || exit 1
load q6afe-clocks.ko || exit 1
load q6adm.ko || exit 1
load q6routing.ko || exit 1
load q6asm.ko || exit 1
load q6asm-dai.ko || exit 1
load snd-q6apm.ko || exit 1
load q6apm-dai.ko || exit 1
load q6apm-lpass-dais.ko || exit 1
load q6prm.ko || exit 1
load q6prm-clocks.ko || exit 1
load snd-soc-mrr-kona.ko || exit 1

echo 'v90 audio module closure loaded'
