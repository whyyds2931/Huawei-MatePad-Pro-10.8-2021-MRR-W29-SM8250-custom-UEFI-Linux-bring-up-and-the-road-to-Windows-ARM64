#!/bin/sh
set -u
LOG=/run/v102-speaker-test.log
{
 date
 echo '--- load ---'
 /bin/load-v90-audio
 echo '--- play ---'
 /bin/pcm-play-auto-v102 /dev/snd/pcmC0D0p
 echo "play_rc=$?"
 echo '--- speaker signatures ---'
 dmesg | grep -E 'TDM payload|TDM group cfg ret|TDM config ret|slot mapping ret|DEVICE_START ret|aw882xx_start_pa: start success|aw882xx_acf|playback' | tail -120
} >"$LOG" 2>&1
cat "$LOG"
