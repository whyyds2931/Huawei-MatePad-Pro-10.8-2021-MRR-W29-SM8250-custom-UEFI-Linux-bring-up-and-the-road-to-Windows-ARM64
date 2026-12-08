#!/bin/sh
# Start the independent MRR-W29 SLPI gravity client after remoteproc boots.
# The client itself waits for QRTR service 400; this guard only avoids racing
# the first SLPI firmware load and leaves the v102 audio startup untouched.
set -u

log=/run/mrr-ssc-gravity.log
mkdir -p /run/mrr-ssc-gravity

i=0
while [ "$i" -lt 60 ]; do
	ready=0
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

echo "mrr-ssc-gravity: launching (slpi_ready=$ready)" >> "$log"
export DAGU_SSC_ATTACH_SNS=1
exec /bin/mrr-ssc-gravity >> "$log" 2>&1
