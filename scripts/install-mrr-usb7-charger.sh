#!/bin/sh
# Run as device root with the externally built and verified module as argv[1].
# Installs for the next boot; does not unload a running driver or reboot.
set -eu
module=${1:?module path required}
service=${2:?path to config/desktop/mrr-charger.service required}
expected=e3ef50c2aee9c1a68fcea9bee414d0ccb5a3c6e15b170acd3db7010ba5f95f0a
[ "$(id -u)" = 0 ]
[ "$(sha256sum "$module" | cut -d' ' -f1)" = "$expected" ]
grep -q huawei,mrr-pm8150b-charger /proc/device-tree/soc@0/spmi@c440000/pmic@2/charger@1000/compatible
base=/var/lib/mrr-usb7
mkdir -p "$base"
backup=$(mktemp -d "$base/previous.XXXXXX")
[ ! -f "$base/mrr_pm8150b_charger.ko" ] || cp -p "$base/mrr_pm8150b_charger.ko" "$backup/"
[ ! -f /etc/systemd/system/mrr-charger.service ] || cp -p /etc/systemd/system/mrr-charger.service "$backup/"
install -m 644 "$module" "$base/mrr_pm8150b_charger.ko"
install -m 644 "$service" /etc/systemd/system/mrr-charger.service
systemctl daemon-reload
systemctl enable mrr-charger.service
sync
