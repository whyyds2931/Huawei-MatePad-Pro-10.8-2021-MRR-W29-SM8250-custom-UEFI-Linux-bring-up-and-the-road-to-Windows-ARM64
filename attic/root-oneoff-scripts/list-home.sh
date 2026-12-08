#!/usr/bin/env bash
ls -ld /home/whyyds/*kernel* /home/whyyds/*build* 2>/dev/null || true
for d in /home/whyyds/*kernel*; do [ -d "$d" ] || continue; echo "--- $d"; rg -n "MRR AFE parameter acknowledgement timed out; continuing|LPASS hardware vote|LPASS clock" "$d/sound/soc/qcom/qdsp6/q6afe.c" 2>/dev/null || true; done
