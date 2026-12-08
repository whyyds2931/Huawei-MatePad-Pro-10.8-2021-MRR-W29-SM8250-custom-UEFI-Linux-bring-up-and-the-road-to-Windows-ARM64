#!/bin/sh
set -eu
# Apply only to the explicit candidate, never to the known-good rollback.
test -e /proc/device-tree/chosen/mrr,usb9-phy || exit 0
base=/var/lib/mrr-usb6/modules
test -e /sys/module/aux_bridge || insmod "$base/aux-bridge.ko"
test -e /sys/module/phy_qcom_qmp_combo || insmod "$base/phy-qcom-qmp-combo.ko"
