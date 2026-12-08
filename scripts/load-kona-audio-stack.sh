#!/bin/sh
# Load the complete v38 ALSA/QDSP6/SoundWire stack, then the Kona machine
# driver. This remains manual so a failed audio probe cannot block the desktop.
set -u

if [ "${AUDIO_EXPERIMENTAL:-0}" != 1 ]; then
    echo 'Kona audio experiment disabled by default; vendor DT/ABI port required' >&2
    exit 77
fi
ROOT=${KONA_AUDIO_MODULE_ROOT:-/lib/modules/mrr-kona}
LOGDIR=${1:-/run/mrr-kona-audio}
mkdir -p "$LOGDIR"

mods='\
sound_core.ko snd.ko snd-timer.ko snd-pcm.ko snd-compress.ko snd-pcm-dmaengine.ko snd-hwdep.ko \
snd-soc-core.ko qmi_helpers.ko qcom_glink_smem.ko qcom_pil_info.ko qcom_common.ko \
qcom_pdr_msg.ko pdr_interface.ko apr.ko qcom_sysmon.ko qcom_q6v5.ko qcom_q6v5_pas.ko qcom_q6v5_adsp.ko \
slimbus.ko soundwire-bus.ko soundwire-qcom.ko \
snd-usbmidi-lib.ko snd-usb-audio.ko mc.ko snd-rawmidi.ko soc-usb.ko snd-usb-audio-qmi.ko \
slim-qcom-ngd-ctrl.ko \
snd-soc-qcom-common.ko \
snd-soc-qcom-offload-utils.ko snd-soc-qcom-sdw.ko \
snd-q6dsp-common.ko q6core.ko q6afe.ko q6afe-dai.ko \
q6afe-clocks.ko q6adm.ko q6routing.ko q6asm.ko q6asm-dai.ko q6apm.ko q6apm-dai.ko \
q6apm-lpass-dais.ko snd-q6apm.ko q6prm.ko q6prm-clocks.ko q6usb.ko snd-soc-mrr-kona.ko'

{
  echo "=== MRR-W29 Kona audio stack $(date -Iseconds 2>/dev/null || date) ==="
  for pass in 1 2 3; do
    changed=0
    for mod in $mods; do
      path="$ROOT/$mod"
      [ -r "$path" ] || continue
      name=${mod%.ko}
      [ -d "/sys/module/$name" ] && continue
      if insmod "$path" 2>>"$LOGDIR/insmod-errors.log"; then
        changed=1
      fi
    done
    [ "$changed" -eq 0 ] && break
    sleep 1
  done
  echo '-- cards --'
  cat /proc/asound/cards 2>&1 || true
  cat /proc/asound/pcm 2>&1 || true
  echo '-- soundwire --'
  for dev in /sys/bus/soundwire/devices/*; do
    [ -e "$dev" ] || continue
    basename "$dev" 2>/dev/null || echo "$dev"
  done
  echo '-- dmesg --'
  dmesg | tail -240 2>&1 || true
} >"$LOGDIR/stack.log" 2>&1
echo "Kona audio stack log: $LOGDIR/stack.log"
