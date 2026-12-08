# USB9 USB3 MMIO and board identification — 2026-11-25

## Current flashed state

The tablet is running `mic4-usb9-mmio`, derived from the verified USB8 package. The kernel, initramfs, audio, microphone, display, brightness, suspend, and corrected PM8150B charger module are unchanged. USB9 changes only the device tree and enables the already built QMP USB3 modules through a one-shot service.

## USB3 root cause and fix

The inherited DWC3 child node mapped `0xCD00` bytes at `0x0A600000`, while the vendor Kona USB description maps `0xD93C` bytes. The Gen1 setup path reads `LLUCTL(0)` at offset `0xD024`; the old range caused the previously recorded paging fault in `dwc3_core_init`. USB9 maps the child node as `0xD93C` and uses the QMP USB3 PHY with the fixed normal orientation graph.

Runtime evidence:

- UDC state: `configured`
- DWC3 `GSNPSID`: `0x33313130`
- UDC capability: `maximum_speed=super-speed`
- No DWC3 fault, Oops, or panic in the boot log
- `/proc/iomem`: `0x0A60C100-0x0A60D93B` for `a600000.usb`
- The present cable path contains a USB2 hub, so the negotiated physical link is still `high-speed`; this is a connection limitation, not a failed USB3 initialization.

## Board chips measured directly

Using the newly enabled FIFO I2C adapters without changing USB roles:

- I2C15 address `0x25`, register `0x01` = `0x11`: RT8979 second revision (vendor ID 1, version 2), the board's BC1.2/FCP/SCP switch.
- I2C15 address `0x65`, register `0x13` = `0x08`: not the vendor BQ25970 ID `0x10`; do not bind a BQ25970 driver to this address until the exact part is identified.
- I2C1 address `0x75`, register `0x03` = `0xA8`: RT6160-family boost controller. It was enabled only for a bounded ID read and immediately disabled; register reads were `0x01=0x00`, `0x02=0x00`, `0x04=0x33`, `0x05=0x39`.
- GPIO100 (OTG VBUS switch) remained low throughout the probe. GPIO162 (boost enable) was returned low before the probe exited.

## Regression evidence

- Six display off/on and physical-key/double-tap software wake paths passed; backlight returned to 183 after wake.
- Internal microphone stimulus test passed with 327680 captured frames and ordered 440/880 Hz response.
- RTC s2idle 5-second test passed: suspended 5.764 seconds, suspend success 1, fail 0, same boot ID, display and playback recovered.
- Charger remained `Charging`, input current about 0.73 A on the current hub path.
- `display-manager`, `mrr-charger`, and `mrr-usb9-phy` are active; no failed systemd units.

## Remaining implementation work

The next safe step is a small RT8979 client that reports its detector result into the existing power-supply path while leaving PMIC APSD disabled. OTG must then use the RT6160 regulator and GPIO91/100/114 sequencing with an explicit sink/source interlock. Do not enable the reference board's whole charger stack, FSA4480 node, or BQ25970 driver. HID and actual fast-charge voltage/current still need a direct USB3 cable and the user's accessories for physical validation.

Rollback remains `scripts/flash-usb7-charge.ps1`; it flashes only recovery/vbmeta and reboots with `fastboot reboot recovery`.
