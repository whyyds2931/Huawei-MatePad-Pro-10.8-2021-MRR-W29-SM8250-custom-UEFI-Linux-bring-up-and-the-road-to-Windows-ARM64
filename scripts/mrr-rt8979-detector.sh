#!/bin/sh
set -eu
psy=/sys/class/power_supply/pm8150b-charger
while :
do
  if [ ! -r "$psy/status" ]; then sleep 2; continue; fi
  s2=$(i2cget -y 15 0x25 0x13 b 2>/dev/null || echo 0)
  s1=$(i2cget -y 15 0x25 0x12 b 2>/dev/null || echo 4)
  kind=$(( (s2 >> 4) & 7 ))
  lim=500000
  if [ $((s1 & 4)) -ne 0 ] || [ $((s1 & 1)) -ne 0 ] || [ "$kind" -eq 0 ]; then
    lim=0
  elif [ "$kind" -eq 4 ] || [ "$kind" -eq 5 ]; then
    lim=1500000
  elif [ "$kind" -eq 2 ]; then
    lim=500000
  fi
  cur=$(cat "$psy/current_max" 2>/dev/null || echo -1)
  if [ "$cur" != "$lim" ]; then
    printf '%s\n' "$lim" > "$psy/current_max" 2>/dev/null || true
  fi
  printf '%s kind=%s status1=0x%s status2=0x%s limit=%s\n' "$(date +%s)" "$kind" "$s1" "$s2" "$lim" >> /run/mrr-rt8979-detector.log
  sleep 2
done
