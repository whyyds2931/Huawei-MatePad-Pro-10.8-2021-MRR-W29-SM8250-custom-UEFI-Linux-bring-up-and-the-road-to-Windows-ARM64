#!/bin/sh
# Run on the tablet with /run/cpu-load installed. Caps all domains below 1GHz,
# uses an eight-second workload per domain, samples temperature, restores state.
set -eu
base=/sys/devices/system/cpu/cpufreq
state=$(mktemp -d /run/mrr-cpufreq-load.XXXXXX)
pids=
restore() {
  for pid in $pids; do kill -TERM "$pid" 2>/dev/null || true; done
  for pid in $pids; do wait "$pid" 2>/dev/null || true; done
  result=0
  for saved in "$state"/policy*; do
    [ -d "$saved" ] || continue
    policy="$base/$(basename "$saved")"
    cat "$saved/governor" > "$policy/scaling_governor" || result=1
    cat "$saved/max" > "$policy/scaling_max_freq" || result=1
    printf 'RESTORED %s governor=%s max=%s\n' "$policy" \
      "$(cat "$policy/scaling_governor")" "$(cat "$policy/scaling_max_freq")"
  done
  [ "$result" -eq 0 ] || { echo "Restore failed; saved in $state" >&2; return 1; }
  rm -rf "$state"
}
trap restore EXIT
trap 'exit 1' HUP INT TERM
temperature_check() {
  highest=0
  for zone in /sys/class/thermal/thermal_zone*; do
    case "$(cat "$zone/type")" in
      cpu*-thermal|cluster*-thermal|qcom-battery)
        temp=$(cat "$zone/temp")
        [ "$temp" -le "$highest" ] || highest=$temp
        [ "$temp" -lt 45000 ] || { echo "Temperature limit: $zone=$temp" >&2; return 1; }
        ;;
    esac
  done
  printf 'max_cpu_or_battery_mC=%s\n' "$highest"
}
temperature_check
[ -x /run/cpu-load ]
for index in 0 4 7; do
  policy="$base/policy$index"
  [ "$(cat "$policy/scaling_driver")" = qcom-cpufreq-hw ]
  [ "$(cat "$policy/scaling_governor")" = powersave ]
  grep -qw schedutil "$policy/scaling_available_governors"
done
for index in 0 4 7; do
  policy="$base/policy$index"
  cap=$(tr ' ' '\n' < "$policy/scaling_available_frequencies" | \
    awk '$1 > 0 && $1 <= 1000000 {value=$1} END {print value}')
  [ -n "$cap" ] && [ "$cap" -ge "$(cat "$policy/scaling_min_freq")" ]
  mkdir "$state/policy$index"
  cat "$policy/scaling_governor" > "$state/policy$index/governor"
  cat "$policy/scaling_max_freq" > "$state/policy$index/max"
  echo "$cap" > "$policy/scaling_max_freq"
  echo schedutil > "$policy/scaling_governor"
  printf 'CAP policy%s=%s\n' "$index" "$cap"
done
for index in 0 4 7; do
  /run/cpu-load "$index" 8 > "$state/load$index.txt" &
  pids="$pids $!"
done
for sample in 1 2 3 4 5 6 7 8 9 10; do
  printf 'SAMPLE %s uptime=' "$sample"
  cat /proc/uptime
  for index in 0 4 7; do
    policy="$base/policy$index"
    selected=$(cat "$policy/scaling_cur_freq")
    observed=$(cat "$policy/cpuinfo_cur_freq")
    printf 'policy%s selected=%s observed=%s\n' "$index" "$selected" "$observed"
    [ "$selected" -le 1000000 ] || { echo 'Frequency cap violated' >&2; exit 1; }
  done
  temperature_check
  sleep 1
done
for pid in $pids; do wait "$pid"; done
pids=
cat "$state"/load*.txt
echo 'Capped schedutil workload completed'
