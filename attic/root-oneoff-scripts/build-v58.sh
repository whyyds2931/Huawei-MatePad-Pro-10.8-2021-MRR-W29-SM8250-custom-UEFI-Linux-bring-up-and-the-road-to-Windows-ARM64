#!/usr/bin/env bash
set -euo pipefail
cd /mnt/h/matepad-linux
export KERNEL_SRC=/home/whyyds/mrr-audio-v57-kernel
export KBUILD_OUTPUT=/home/whyyds/mrr-audio-v57-build
export JOBS=8
bash scripts/build-audio-capture-v57.sh