# OTG and fast-charge implementation status — 2026-11-25

## OTG

Flashed package: `C:\Users\聆语\matepad-otg10\mic4-otg10`.

The external RT6160-family controller at I2C1/0x75 is now represented by a
protected regulator. It keeps GPIO100 (VBUS output) low until source mode is
requested, refuses to source when VBUS is already present, checks battery
voltage/temperature and GPIO114 over-current, and follows the board's isolation
sequence on enable/disable. The PMIC internal VBUS regulator is disabled for
this path. Type-C is dual-role with a conservative 5 V/500 mA source PDO.

Controller-only validation passed while connected to the PC:

- Type-C role changed `device -> host -> device` without a reboot.
- xHCI exposed both 480M and 10000M root-hub capability.
- UDC returned to `configured`.
- GPIO100 and GPIO162 stayed low because no OTG accessory was attached.
- Serial, desktop and charger remained available.

A physical OTG adapter plus keyboard/mouse is still required to validate VBUS
load, HID enumeration, and the OCP shutdown path.

## Fast-charge input policy

The real board detector is RT8979 revision 2 at I2C15/0x25 (ID 0x11). The
`mrr-rt8979-detector` service is installed and active; PMIC APSD remains off.
It reads RT8979 status registers and applies conservative input limits:

- SDP: 500 mA
- CDP/DCP: 1.5 A (the validated PM8150B ceiling)
- non-standard or VBUS fault: 500 mA or 0

Current PC/hub connection reads RT8979 status2 `0x20` (SDP), and the service
currently reports 500000 uA. This is correct for the attached computer path.

FCP/SCP or USB-PD 9 V negotiation is not yet claimed. The vendor FCP/SCP
implementation depends on a large Huawei protocol framework and switches the
D+/D- path through RT8979; it must be ported with charger voltage/current
coordination and tested against a real fast-charge adapter. No raw 9 V request
is issued on the present SDP connection.

Rollback: `scripts/flash-usb7-charge.ps1` remains available and uses
`fastboot reboot recovery`.
