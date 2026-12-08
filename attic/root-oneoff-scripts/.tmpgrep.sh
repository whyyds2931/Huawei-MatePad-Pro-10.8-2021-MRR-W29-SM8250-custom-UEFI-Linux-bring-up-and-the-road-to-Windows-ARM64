for f in /tmp/gpuonly.dts /tmp/old.dts; do echo ==== $f; grep -n -A15 -B8 '868' $f | head -100; done
