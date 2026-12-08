#!/bin/sh
# Load the stable-v2 QCA6390 Bluetooth/Wi-Fi module closure.
# This only touches the running kernel; it does not pair, scan, or write NV.
set -eu

M=/lib/modules/stable-v2
load() {
	name=$1
	mod=${name%.ko}
	mod=$(printf '%s' "$mod" | tr '-' '_')
	[ -d "/sys/module/$mod" ] || insmod "$M/$name"
}

# Register the dummy SPDIF codec before the Kona machine driver walks its
# Slimbus7 link.  If this is delayed until after switch_root, ASoC can leave
# the whole card in permanent -EPROBE_DEFER ("codec dai not found").  AW882xx
# is loaded here as well when the matching module is part of the closure.
[ -f "$M/snd-soc-spdif-tx.ko" ] && load snd-soc-spdif-tx.ko
[ -f "$M/snd-soc-aw882xx.ko" ] &&
    [ ! -e /sys/bus/i2c/drivers/aw882xx_smartpa ] &&
    load snd-soc-aw882xx.ko

# Crypto and RFKILL providers are required before the Bluetooth core and
# cfg80211 can register their symbols/devices.
load libarc4.ko
load ecc.ko
load kpp.ko
load ecdh_generic.ko
load rfkill.ko
load rfkill-gpio.ko
load pwrseq-qcom-wcn.ko

# QCA6390 HCI over UART6. hci_qca is linked into hci_uart for this config;
# btqca/btbcm remain separate modules and must be loaded first.
load bluetooth.ko
load btbcm.ko
load btqca.ko
load hci_uart.ko
load rfcomm.ko
load bnep.ko
load hidp.ko

# QCA6390 PCIe Wi-Fi closure.
load phy-qcom-qmp-pcie.ko
load mhi.ko
load mhi_pci_generic.ko
load qrtr-mhi.ko
load pci-pwrctrl-pwrseq.ko
load cfg80211.ko
load mac80211.ko
load ath.ko
load ath11k.ko
load ath11k_pci.ko

echo 'stable-v2 radio modules loaded'
