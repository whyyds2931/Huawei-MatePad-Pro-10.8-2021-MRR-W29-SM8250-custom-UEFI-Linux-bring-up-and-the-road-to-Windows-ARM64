# USB / charging / OTG investigation, 2026-11-25

## Scope and current package

The user can only keep the current PC/USB2 hub connection for now. USB3 link
speed, external OTG keyboard/mouse operation, and external fast-charger power
cannot be signed off with that connection. Never describe `maximum_speed` as
the negotiated speed or a charger `Charging` status as proof of fast charging.

Current recovery candidate: `C:\Users\聆语\matepad-usb7\mic4-usb7-charge2`.
Kernel is exactly the user-verified mic4 Image. USB2 peripheral/UTMI is retained.
DT only enables the charger with a **custom compatible**, preventing the old
built-in PM8150B driver from binding. The external corrected module is loaded
by `/etc/systemd/system/mrr-charger.service`, and stored at
`/var/lib/mrr-usb7/mrr_pm8150b_charger.ko`. No audio, microphone or display kernel
objects were rebuilt. The initramfs differs only in `/init` ordering (below).

| Artifact | SHA256 |
|---|---|
| mic4 Image | `358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc` |
| recovery-mic4-usb7-charge2.img | `a81eb7b2fda2aca516717d8f3e3f4a1c80364515412b65a0663fc0907d7d158a` |
| recovery vbmeta | `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58` |
| DTB | `c5ccafc07fa3b0022ae9ca90d7012b1682d74c01daf75c051e51fb0c3762f89e` |
| initramfs-mic4-loopfix.img | `5a769c71dfd8e3ac68172ad0ef6fe631eaffcf59dcde801e9cd61eee6a05847c` |
| corrected module v3 (input current scaling included) | `e3ef50c2aee9c1a68fcea9bee414d0ccb5a3c6e15b170acd3db7010ba5f95f0a` |

Build uses the existing ABI cache `/home/whyyds/matepad-linux-build-gravity-v1`,
not the unrelated default `matepad-linux-build` config. The latter is gadget-only;
**the running mic4 kernel already contains DWC3 dual-role, SMB5, xHCI and HID**.
New large packages are on C:. Do not overwrite the verified mic4 rollback.

## Concrete defects and corrections

### Charger source is not board-correct

Reference source in WSL:

- `mrr-vendor-kernel-src/drivers/power/supply/qcom/qpnp-smb5.c`,
  `smb5_pm8150b_params`: voltage code `(uV - 3600000) / 10000`.
- `.../smb5-reg.h`: charging state 0 is inhibit, 1 trickle, 2 pre-charge,
  3 full-on, 4 taper, 5 terminate, 6 pause, 7 disabled.
- `.../smb5-lib.c`, `smblib_apsd_enable`: `usb_third_bc_12` forces the
  PMIC BC1.2 detector off. `smblib_get_prop_usb_current_now`: PM8150B buck
  current uses a 0.2 V/A sense signal, so the ADC microvolts must be multiplied
  by 5 to report microamps.
- `arch/arm64/boot/dts/vendor/qcom/kona/MRR/common/huawei_charger.dtsi`
  explicitly sets `usb-thd-bc-12` and `otg_channel = <1>`.

The existing `qcom_pm8150b_charger.c` inherited the wrong float-voltage formula,
wrong charging enum, missing current conversion, PMIC APSD re-detection and
Type-C register writes. For 4.4 V its formula would produce code 122, whereas
PM8150B requires 80 (`0x50`). This is a source defect; do not claim that the
device actually charged at the voltage implied by an invalid/out-of-range code.
The observed firmware value was `0x55`; corrected module readback was `0x50`.

`scripts/build-usb7-charger.py` creates an isolated corrected module and
`patches/usb7-pm8150b-corrections.patch`; it leaves the kernel checkout source
unchanged. It preserves firmware AICL/current/watchdog/Type-C policy, disables
the PMIC BC1.2 detector, removes automatic re-detection and current escalation,
reports USB type Unknown until the external detector is integrated, corrects
voltage/status/current conversion, and fixes watchdog address and health error
handling. Its current conversion is explicitly **sink-only**, matching this DT.
It must be extended before integrating a source/OTG mode.

The first experimental module (SHA256 `cab481b52bafd6a6e4d4a756cff19b4ad11d5b3935c727f094cfae505b95eb72`)
still enabled PMIC BC1.2 and changed current policy. Serial disconnected often
and the module was removed. Do not use `prototype-apsd-conflict.ko`.
The next module (SHA256 `1c9f22f9d57ae9c7a5d0163eba99e7867c26a0e4da81e300fa47615396ceb1f6`)
removed those operations, passed display/mic regression, and is superseded by
v3 only for the x5 current reporting correction.

### Startup loop-device race

The first charger DT boot reached the diagnostic shell: `losetup /dev/loop0
/run/android-data-rw/mrr-linux/arch-root.img failed`. The diagnostic ESP writer
had also allocated loop0 (64 MiB). The Arch script uses separate `losetup -f`
and attach operations, while `/init` launched the ESP writer concurrently.
Stopping ESP persistence and retrying the same Arch mount succeeded immediately
with the same image and kernel. There was no filesystem repair or recreation.

`scripts/fix-initramfs-loop-race.py` moves only the diagnostic writer launch
until after the Arch handoff attempt fails. Successful Arch boots therefore
have no competing diagnostic-loop allocator. On a genuine boot failure the
diagnostic shell and ESP logging remain available. The earlier charge package
without this fix is not the preferred package.

### Earlier USB6 superspeed failure

`logs/usb6-superspeed-failure-dmesg.txt` has a real kernel paging fault in
`dwc3_core_init` at an address ending in `6024`. The explicit Gen1 limiter reads
LLUCTL at offset `0xd024`, outside the inherited `0xcd00` MMIO extent. The
native-speed candidate avoided that code path, loaded QMP and enumerated at
high-speed through the current hub. It did **not** prove a USB3 link. Its fixed
orientation and missing role-switch support are still incomplete. USB7 does
not incorporate that experimental path.

## Hardware findings needed for the next stage

Do not use generic PM8150B VBUS output as this board's OTG supply:

- Vendor `qupv3_se1_i2c` = **0x984000**, Linux alias i2c1, disabled currently.
  TPS63810-family buck/boost at **0x75**, enable **GPIO162**, VSEL=0.
  Vendor supports TI, RT6160 and AU8310 alternatives: read the ID before
  selecting register encoding. Board boost target is 5.2 V.
- OTG switch **GPIO100**; overcurrent input **GPIO114**; wired OVP switch
  **GPIO91**. Vendor disables the wired input path, waits 100 ms, enables the
  boost, waits 10 ms, then closes the OTG switch. Shutdown reverses the sequence.
  Preserve overcurrent/short protection; never force source while attached to PC.
- Vendor `qupv3_se15_i2c` = **0x884000**, Linux alias i2c15, currently deferred
  on `qup-core` ICC. This is **not** the boost controller bus.
- Its real MRR devices include **FSA9685/RT8979 at 0x25** (BC1.2/FCP/SCP,
  GPIO67 interrupt/GPIO175 switch) and **BQ25970 at 0x65** (charge pump, GPIO51).
- The inherited DT instead contains a generic `fsa4480@42` there. Do not load
  the entire reference-board module set or assume that mux is present.
- Vendor PD sink caps are 5 V/2 A and 9 V/1.5 A. Negotiating voltage alone
  does not integrate the board input path, charger current policy or SCP pump.

Next implementation must bring up only the identified I2C buses, verify chip
IDs without broad scans or power switching, port the external detector/boost
path with protection, then connect Type-C roles. Actual HID and fast charging
still require their external accessories. None of these are declared fixed.

## Validation and remaining issues

- `logs/usb7-mount-retry.txt`: same Arch image mounts successfully after
  stopping the competing ESP loop task.
- `logs/usb7-charge2-runtime.txt`: desktop active, USB configured, charger
  binds; no whole-device crash. Existing DSI clock warnings still appear.
- `logs/usb7-display-mic-regression.txt`: 6 DPMS/software-event wake cycles,
  backlight 0/183 as expected; 327680 frames captured with correctly ordered
  440/880 Hz acoustic responses. This is not a new human-speech signoff or
  physical-key/deep-suspend validation.
- `logs/usb7-stable-v2.txt`: initial serial restarts=0 and charging reported.
- Final v3 service install and recovery reboot passed:
  `logs/usb7-final-boot.txt`, boot `12b6d787-8b1c-4eef-9269-35586afd1e94`.
  Charger and display-manager active, no failed systemd units, USB configured,
  module hash matches v3. Corrected input current reading was 729235 uA;
  voltage read 4121104 uV, not independently meter-validated. These readings
  describe the current hub connection and do not establish fast charging.
- `logs/usb7-final-suspend-health.txt`: requested 5 s RTC s2idle, measured
  6.489 s suspended, unchanged boot ID, suspend success=1/fail=0, display On
  with backlight 183, playback check passed. Charger remained Charging,
  battery temperature 28.8 C and serial configured after resume. The command
  exits 1 only because its last `systemctl is-enabled` confirms both obsolete
  USB guards are disabled; the recorded suspend checks themselves passed.
- Longer idle later produced a serial reconnect without changing boot ID.
  `logs/usb7-session-diagnosis.txt`: suspend success/fail both 0, USB remote-wake
  warnings, then getty restart. Thus USB idle/re-enumeration is **not solved**;
  do not claim that removing APSD alone fixed all disconnections. A failed
  command sent to a login prompt also restarted getty, so raw NRestarts is not
  a pure count of hardware disconnects. Wi-Fi SSH is currently unreachable
  from this PC despite the tablet having a DHCP address.
- Tablet RTC reads November 13 and is wrong. This document uses the actual
  host date November 25, 2026.

## Recovery

`scripts/flash-usb7-charge.ps1` validates both images and the mic4 rollback,
requires device UDT6R21714000933 in fastboot, flashes recovery/vbmeta only,
and always uses `reboot recovery`. Ordinary reboot enters HarmonyOS.

Known-good original recovery is
`C:\Users\聆语\matepad-mic4\recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img`
(SHA256 `0b92bd0755d08334e36a9f3faec8168aaf0524e7f6a1286a34fb5a3bb86592ec`).
Use `scripts/flash-mic4-reset-retention.ps1 -ConfirmFlash -Reboot` to roll back.
The new charger service checks the custom compatible and skips the original
mic4 DT. Both experimental USB6/USB7 automatic-fastboot guards are disabled.
Reproducible rootfs installation is in `scripts/install-mrr-usb7-charger.sh`
and `config/desktop/mrr-charger.service`. The installer pins the tested v3
module hash, backs up existing files, and does not reboot or unload a driver.
