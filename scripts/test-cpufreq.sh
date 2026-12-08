#!/bin/sh
# On-device, bounded adjacent-step diagnostic. Starts only from powersave,
# uses existing LUT entries, restores policy settings on ordinary exit/signals.
# No voltage, interconnect, charger or thermal-limit writes.
set -eu
base=/sys/devices/system/cpu/cpufreq
state=$(mktemp -d /run/mrr-cpufreq.XXXXXX)
restore() {
  result=0
  for saved in "$state"/policy*; do
    [ -d "$saved" ] || continue
    policy="$base/$(basename "$saved")"
    cat "$saved/governor" > "$policy/scaling_governor" || result=1
    cat "$saved/max" > "$policy/scaling_max_freq" || result=1
    printf 'RESTORED %s governor=%s max=%s\n' "$policy" \
      "$(cat "$policy/scaling_governor")" "$(cat "$policy/scaling_max_freq")"
  done
  [ "$result" -eq 0 ] || { echo "RESTORE FAILED; settings saved in $state" >&2; return 1; }
  rm -rf "$state"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM
temperature_check() {
  for zone in /sys/class/thermal/thermal_zone*; do
    case "$(cat "$zone/type")" in
      cpu*-thermal|cluster*-thermal|qcom-battery)
        temp=$(cat "$zone/temp")
        [ "$temp" -lt 45000 ] || { echo "Temperature limit: $zone=$temp" >&2; return 1; }
        ;;
    esac
  done
}
for index in 0 4 7; do
  policy="$base/policy$index"
  [ "$(cat "$policy/scaling_driver")" = qcom-cpufreq-hw ]
  [ "$(cat "$policy/scaling_governor")" = powersave ]
  grep -qw userspace "$policy/scaling_available_governors"
done
for index in 0 4 7; do
  temperature_check
  policy="$base/policy$index"
  minimum=$(cat "$policy/scaling_min_freq")
  next=$(tr ' ' '\n' < "$policy/scaling_available_frequencies" | \
    awk -v min="$minimum" '$1 > min {print $1; exit}')
  [ -n "$next" ] && [ "$next" -le 1000000 ]
  mkdir "$state/policy$index"
  cat "$policy/scaling_governor" > "$state/policy$index/governor"
  cat "$policy/scaling_max_freq" > "$state/policy$index/max"
  echo "$next" > "$policy/scaling_max_freq"
  echo userspace > "$policy/scaling_governor"
  for target in "$next" "$minimum"; do
    temperature_check
    echo "$target" > "$policy/scaling_setspeed"
    sleep 1
    requested=$(cat "$policy/scaling_cur_freq")
    actual=$(cat "$policy/cpuinfo_cur_freq")
    printf 'STEP policy%s target=%s selected=%s observed=%s\n' \
      "$index" "$target" "$requested" "$actual"
    [ "$requested" = "$target" ] || { echo 'Target was not selected' >&2; exit 1; }
  done
  echo powersave > "$policy/scaling_governor"
done
temperature_check
echo 'Adjacent frequency selections passed; hardware observations above'
