# USB gadget stability status

The v52 image had the DWC3 core and dual-role support enabled but left
`CONFIG_USB_DWC3_GADGET` unset. Windows therefore reported `Unknown USB Device
(Device Descriptor Request Failed)` while Linux was still visible on the panel.

v53 enabled the DWC3 gadget half and the built-in serial function. The tablet
briefly enumerated as `USB Serial Device` (COM27), proving that the missing
gadget configuration was the first fault. The port then reset during the
diagnostic shell, so v54 also disables USB autosuspend (`CONFIG_USB_AUTOSUSPEND_DELAY=0`
and `usbcore.autosuspend=-1`) and leaves the unused QCOM EUD driver disabled.

v54 artifacts are in `out/candidate-v54-usb-stable/`. The matching flash script
writes only `boot` and `patch`; userdata and HarmonyOS partitions are not
modified. Hardware validation is pending until the tablet is visible in
Fastboot and the pair is flashed.

The older v48 ADSP-only package was later found to have
`CONFIG_USB_DWC3_GADGET` unset; it was therefore not a valid USB-capable
baseline. v56 combines the v48 ADSP-only DTB/initramfs with the v53 gadget
kernel so the audio probe remains isolated while the diagnostic serial path is
present.
