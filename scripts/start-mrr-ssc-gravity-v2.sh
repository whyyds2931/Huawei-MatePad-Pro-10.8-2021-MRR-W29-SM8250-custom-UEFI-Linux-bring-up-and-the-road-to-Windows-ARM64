#!/bin/sh
# gravity-v2: start the SLPI reverse tunnel before the SEE client.
# This is deliberately separate from the v1 launcher so v1 remains a rollback.
set -u

log=/run/mrr-ssc-gravity.log
root=/usr/share/qcom/sm8250/huawei/mrr-w29
mkdir -p /run/mrr-ssc-gravity

i=0
ready=0
while [ "$i" -lt 60 ]; do
	for rp in /sys/class/remoteproc/remoteproc*; do
		[ -r "$rp/name" ] || continue
		if [ "$(cat "$rp/name" 2>/dev/null)" = slpi ] &&
		   [ "$(cat "$rp/state" 2>/dev/null)" = running ]; then
			ready=1
			break
		fi
	done
	[ "$ready" -eq 1 ] && break
	i=$((i + 1))
	sleep 1
done

echo "mrr-ssc-gravity-v2: launching (slpi_ready=$ready)" >> "$log"

# hexagonrpcd owns INIT_ATTACH_SNS and the apps_std file service.  The SEE
# client must not attach the same FastRPC node a second time.
rpc=/bin/hexagonrpcd
if [ -x "$rpc" ] && [ -e /dev/fastrpc-sdsp ]; then
	if ! killall -0 hexagonrpcd 2>/dev/null; then
		"$rpc" -f /dev/fastrpc-sdsp -s -R "$root" \
			>> /run/mrr-ssc-hexagonrpcd.log 2>&1 &
		echo "mrr-ssc-gravity-v2: hexagonrpcd started" >> "$log"
	else
		echo "mrr-ssc-gravity-v2: hexagonrpcd already running" >> "$log"
	fi
else
	echo "mrr-ssc-gravity-v2: missing hexagonrpcd or /dev/fastrpc-sdsp" >> "$log"
fi

# Do not set DAGU_SSC_ATTACH_SNS: hexagonrpcd is the sole SNS PD owner.
exec /bin/mrr-ssc-gravity >> "$log" 2>&1
