#!/bin/sh
# Use the orderly shutdown chain; only the BCB command selects the OS.
set -eu
case "${1:-}" in
    linux) /usr/local/libexec/mrr-set-boot-target linux
        exec systemctl reboot --reboot-argument=recovery ;;
    harmonyos) /usr/local/libexec/mrr-set-boot-target harmonyos
        exec systemctl reboot ;;
    fastboot) exec systemctl reboot --reboot-argument=bootloader ;;
    *) echo 'usage: mrr-switch-system linux|harmonyos|fastboot' >&2; exit 2 ;;
esac
