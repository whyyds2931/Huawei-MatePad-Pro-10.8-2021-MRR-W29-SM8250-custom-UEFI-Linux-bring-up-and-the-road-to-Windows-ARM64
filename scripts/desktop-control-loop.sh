#!/bin/sh
# The desktop can request one fixed action, never arbitrary root commands.
set -eu
helpers=/bin
[ -x "$helpers/mrr-return-harmonyos" ] || helpers=/run
while :; do
    if [ -f /run/mrr-control/request ] && [ ! -L /run/mrr-control/request ]; then
        request=$(head -c 64 /run/mrr-control/request)
        rm /run/mrr-control/request
        if [ "$request" = harmonyos ]; then
            "$helpers/mrr-return-harmonyos" > /run/mrr-return-harmonyos.log 2>&1 || true
        fi
    fi
    sleep 1
done
