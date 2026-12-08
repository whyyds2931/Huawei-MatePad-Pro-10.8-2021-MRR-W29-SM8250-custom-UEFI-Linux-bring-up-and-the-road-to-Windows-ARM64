# MRR-W29 radio and audio bring-up

## 2026-11-11: starting point

The user paused GPU/display work after v26 did not improve window trails.
The running desktop was returned to fbdev. That result is recorded in
`gpu-desktop-validation.md`; v26 damage replay is excluded from v27.

Live v26 inventory: only loopback network interface, no Bluetooth class,
no ALSA cards. Conservative DT disabled PCIe, radio PMU, Bluetooth and ADSP;
most required kernel drivers were modules absent from the diagnostic initrd.

## v27 candidate

- Built-in ath11k PCI, MHI/QRTR, PCIe PHY, QCA power sequencer and Bluetooth
  QCA UART support. Matching PMU/PCIe/uart6 nodes enabled.
- Fix the inherited `vddrfa0p95-supply` reference from S5A (1.9 V) to S6A
  (0.95 V). Stock CNSS and Bluetooth descriptions use S6A/S5A/S8C/S4A at
  0.95/1.9/1.35/1.8 V. No other-board enable GPIOs are substituted.
- Stock MRR W29_VA source gives `wifi,pubfile_id = "marxd_w09"`. Extracted
  `/vendor/etc/wifi/marxd_w09_bdwlan.bin` (56180 bytes) from the same vendor2
  image used for the validated GPU firmware. Wrapped in stock modem
  `image/qca6390/bdwlan.e25`; generated ath11k `board.bin`/`board-2.bin` using
  the referenced MatePad 11 project's GPL-3.0-or-later utility. Initial board
  selector is chip-id 0, board-id 255, variant Huawei_MRR-W29; runtime QMI IDs
  must be verified. The board.bin fallback also contains the MRR data.
- ath11k amss/m3 code downloaded from linux-firmware at the commit recorded
  in `out/radio-audio/upstream-manifest.json`; notices are retained.
- Bluetooth firmware and **MRR** NVM come from the user's readback
  `images/bluetooth.img`: `image/htbtfw20.tlv` and `image/mrr_htnv20.bin`.
  The latter is selected explicitly by firmware-name. No shared fabricated
  Bluetooth address is assigned.
- Enable the matching ADSP PAS remoteproc, APR, QDSP6 and kernel PD mapper.
  Speaker card and codecs remain disabled. Expose only i2c3, with inherited
  amplifier clients disabled, for targeted identity-register reads.
- ADSP MDT/segments have passed the structural validator. They are a
  separate archive to upload into RAM after boot, keeping the 64 MiB ESP
  within its fixed layout. Initial missing-ADSP-firmware log is expected;
  DSP authentication/startup is still unverified.
- UEFI and boot layout remain the v25 versions. Touch/backlight board
  modules are rebuilt against the changed kernel config. userdata remains
  unmounted; there is no speaker playback or amplifier reset in this test.

## Audio identity correction

The earlier GPU/audio profile assumed that four NXP candidate addresses
0x34..0x37 prove TFA9895 hardware. They do not: MRR's vendor audio DTS also
lists other SmartPA candidates (including 0x30..0x33 and 0x50..0x53).
The generic tfa989x driver cannot be selected solely from those addresses.
Confirm chip identity, reset polarity, TDM routing and calibration before
enabling speaker playback. ADSP transport success alone is not working audio.

## Validation still required

PCIe link/endpoint ID; ath11k firmware/QMI/BDF acceptance and scanning;
Bluetooth controller version, NVM load and address; ADSP running state and
APR service enumeration; actual SmartPA identification and audio routing.
Network association and Bluetooth pairing require an identified target.

Final offline v27 checks passed. Image SHA256:
`1bd14ad4427cf6fed45e1eccc8517a392a1b1cf2493c9946396e18ef6397597e`.
Patch SHA256:
`c8328c48e56738c3347c6d7b217c99463d2f7572bb205601016a1458c7c25482`.
The ESP uses an uncompressed kernel and 8.8 MB initramfs; ADSP firmware is
`out/candidate-v27-radios/adsp-firmware.tar.gz` (6.5 MB compressed) for RAM
staging. v27 was subsequently flashed and tested as recorded below.

## v27 hardware results (2026-11-11)

- Booted kernel build #16. Only boot/patch were flashed; userdata stayed
  unmounted. Test userspace and tools were uploaded into RAM.
- PCIe Gen2 x1, endpoint 17cb:1101, QCA6390 hw2.0. ath11k reported QMI
  chip-id 0 / board-id 255, matching the board-2 selector. Firmware version
  0x10121492. `wlan0` came up and a scan returned 14 BSS entries across
  2.4 GHz and 5 GHz (2412 through 5825 MHz among observed channels).
- Wi-Fi initially had firmware's generic 00:03:7f:12:85:85 address. The
  scan used a temporary locally administered address; the tablet's original
  address still needs retrieval. No network association or internet test yet.
- Bluetooth loaded htbtfw20.tlv and the MRR-specific mrr_htnv20.bin.
  The NVM has placeholder 00:00:00:00:5A:AD. Kernel correctly kept hci0
  unconfigured; `hciconfig up` returned EOPNOTSUPP. `btmgmt public-addr`
  with a temporary test address configured it, then `power on` succeeded.
  Wait for controller re-registration after public-addr before powering on.
  Bluetooth 5.2, manufacturer Qualcomm (29); discovery received 180
  dev_found events (not 180 unique devices). No pairing or audio test yet.
  Temporary addresses are RAM-only tests, not a production addressing scheme.
- A transient HCI frame reassembly -84 occurred during controller setup;
  subsequent configuration and discovery worked. Retest startup robustness.
- ADSP failed before loading firmware: request_mem_region returned -EBUSY
  for 0x8bb00000..0x8dffffff. This crosses the EFI PIL/HLOS boundary at
  0x8bf00000. The reservation was inherited from another tablet.
- Original boot DTB and Huawei kona.dtsi both specify ADSP at 0x8a100000
  with size 0x1d00000, SLPI at 0x88c00000 size 0x1500000, and SPSS at
  0x8be00000 size 0x100000. The staged ADSP segments are relocatable;
  their linked span is 0x89500000..0x8b200000, exactly 0x1d00000 bytes.
- Targeted identity-register reads on I2C3 at the vendor-listed NXP
  0x34..0x37, alternative 0x30..0x33 and 0x50..0x53 addresses all NACKed.
  No reset lines were toggled, so this does not establish absent hardware.
  v27 accidentally inherited enabled AW88261 child descriptions when the
  bus was enabled. Neither had a bound driver; no amplifier initialization
  occurred. v28 explicitly disables all four inherited amplifier children.

Evidence: `out/candidate-v27-radios/boot-inventory.txt`,
`memory-and-radios.txt`, `wifi-scan-bt-info.txt`, `bt-powered.txt`,
`bt-discovery-result.txt`, `bt-management-speaker-id.txt`, and
`speaker-alternate-id.txt`.

## v28 hardware validation

`dts/sm8250-huawei-mrr-w29-adsp.dts` corrects the three PIL carveouts and
disables inherited amplifier clients. UEFI, kernel and initramfs are the
same verified v27 binaries. No memory ownership checks are bypassed.
`scripts/package-adsp-test.py` checks compiled reservations, relocatable
firmware span and the full ESP/patch layout before writing SHA256SUMS.
Offline checks passed. Patch SHA256:
`9b4a17838ac2b41d1a33ac0ca2ca42f09d291b0264730d04e65807d7055d22d4`.
ADSP firmware remains separate for upload into RAM after boot.

Flashed v28 directly after v27, with no stock restore and no userdata mount.
ADSP probe now succeeds. After uploading the matching firmware to RAM,
`echo start > /sys/class/remoteproc/remoteproc0/state` returned success and
state became **running**. `msm/adsp/audio_pd` reported up; all four APR
services bound to qcom-q6core, qcom-q6afe, qcom-q6asm and qcom-q6adm.
ASoC DAI/components are present; no sound card or playback path yet.
Evidence: `out/candidate-v28-adsp/adsp-start.txt`, `adsp-services.txt`,
`audio-service-drivers.txt`.

### Actual amplifier identification

The shared reset GPIO109 is low at boot. Huawei's NXP/CS alternatives have
active-high reset; its vendor-6 Awinic alternative uses active-low reset.
`scripts/smartpa-read-id.c` verifies the TLMM label/181-line count, unused
input GPIO109, expected I2C3 path and absence of sound cards before briefly
driving GPIO109 high. It performs only documented identity reads, then
restores GPIO109 to input (confirmed low in debugfs); no codec config writes.

All four addresses **0x30, 0x31, 0x32, 0x33 returned 0x1852**. NXP/CS
candidate addresses did not respond. The stock ODM mapping explicitly maps
`06-01` to **AW88262**; four matching `aw88262_[0-3]_configs.xml` files were
extracted with `scripts/extract-smartpa-profile.py`. Source paths and SHA256s
are in `out/radio-audio/stock-aw88262/SOURCE.json`. These contain board
register setup, channel mapping, mute/power sequences and calibration ops.
They have not been applied to the hardware.

Existing vendor driver reference supporting PID 1852:
https://github.com/atomx-sm8350/android_driver_awinic_aw882xx
at commit `7804b4973807c7e305e9043a78834685d891f1b1`.
All 19 selected source/build files are in `out/research/aw882xx-pinned/`
(git HTTPS clone failed; `scripts/fetch-aw882xx-reference.py` downloaded
the pinned files and verified their Git blob IDs, with a SOURCE.json
manifest). Mainline AW88261 expects
0x2113 and is not a drop-in AW88262 driver. Porting needs the PID1852 register
logic, four channels sharing reset, QDSP primary TDM routing, and stock
calibration/protection before actual speaker playback.
Evidence: `out/candidate-v28-adsp/smartpa-id-reset-high.txt`.

## Desktop connection validation in progress

`scripts/package-radio-desktop.sh` packages an independent RAM test desktop
with NetworkManager, wpa_supplicant, nmcli/nmtui, network applet and Blueman.
The already-installed desktop image has not been overwritten. fbdev is used.
NetworkManager initially needed `nmcli device set wlan0 managed yes` and a
net udev trigger because the NIC existed before chroot udev was started.
Set `hostname-mode=none` in future packages: changing the host name after Xorg
starts invalidates the hostname-bound Xauthority lookup. In this session,
the existing cookie was given a FamilyWild entry locally (Xorg has TCP off).

The user-selected Wi-Fi connection is waiting for password entry on the
tablet; the password is not included in commands or saved host diagnostics.
Wi-Fi connection MAC randomization is enabled for this test desktop.
Bluetooth pairing awaits a named target; v27's test address is not installed
as a persistent device identity.

`scripts/read-radio-nv.py` implements the Huawei NVE layout and CRC32C slot
validation from hw_nve.[ch]. The live nvme partition was read-only. Its
latest valid slot was 7, age 288; MACADDR/MACWLAN/MACBT contain no usable
addresses. Do not substitute addresses from another device or assume this
partition is the correct factory-address source on Qualcomm MRR.

The first interactive connection request expired while waiting for the
password (nmcli status 4). The prompt was reopened with a 900 s timeout.
The user entered the password on the tablet, and connection succeeded:
2.4 GHz / 2412 MHz, DHCP 192.168.1.124/24, gateway 192.168.1.1.
Three gateway pings succeeded (0% loss); DNS and certificate-verified HTTPS
to www.kernel.org and mirrors.huaweicloud.com both returned HTTP 200.
Evidence: `wifi-link-progress.txt` and `wifi-connectivity.txt` under the
v28 output directory. Link rates are not throughput benchmark results.

An attempt to mount the existing desktop with the existing guarded
`/bin/mrr-mount-desktop` helper failed: F2FS segment-manager initialization
returned -117. The helper aborted before mounting or modifying the desktop
image and returned userdata to read-only. No repair, format, or stock
restore was performed. Wireless tools and connection credentials remain
in the RAM desktop, so they are not yet persistent across reboot.
Evidence: `persistent-root-mount.txt`. Do not claim the persistent desktop
has been upgraded or attribute -117 solely to a checkpoint without further
filesystem diagnosis.

Device is left on the connected RAM Xfce desktop. ADSP remains running,
GPIO109 is restored to input/low, no speaker playback has been attempted,
and a Bluetooth pairing target is still needed for the next test.

## Blueman fix (2026-11-11)

The initial manager failure had three independent causes: the RAM desktop
did not start `bluetoothd`; `/dev/rfkill` remained mode 0600 because misc
udev coldplug was omitted; and Blueman's PulseAudio plugins were missing
`libpulse.so.0` and `libpulse-mainloop-glib.so.0`. `start-bluetooth-test.sh`
now coldplugs rfkill, validates the adapter, accepts only an explicit
`MRR_BT_TEST_ADDRESS` for this RAM test, powers on LE/BR-EDR and starts
bluetoothd. `start-desktop-ram.sh` performs the misc coldplug and starts the
daemon when present. `package-radio-desktop.sh` asserts both PulseAudio
libraries and polkit are packaged.

After applying the runtime fix, `blueman-manager` stayed running as the mrr
user, the adapter reported powered/pairable, and a Bluetooth scan returned
nearby advertisements. The manager's PulseAudio plugin loaded after the
second library was installed. The test address remains temporary and no
pairing was performed.

## Stable-v2 radio reboot validation and isolated A2DP package (2026-11-19)

The updated stable-v2 recovery/vbmeta pair was flashed to fastboot serial
`UDT6R21714000933` and rebooted. A single post-boot USB-serial capture
(`logs/stable-v2-post-reboot-20261119.txt`) confirmed `wlan0`, PCIe
`0000:01:00.0`, `ath11k_pci`, QCA6390 Wi-Fi firmware, Bluetooth `hci0` with
both QCA firmware files, the MRR-W29 sound card with MultiMedia1/2/3
playback/capture, and the gravity/gyroscope input devices. The stable-v2
recovery hash remained unchanged after this validation.

The next controlled change is packaged separately by
`scripts/package-bt-a2dp-experiment.sh` under `out/bt-a2dp-experiment/`.
It links MultiMedia4 to the new virtual `SLIMBUS_7_RX` path (AFE `0x400e`),
adds the `linux,spdif-dit` endpoint and explicitly loads
`snd-soc-spdif-tx.ko`. DTB decompilation shows exactly one `mm4-dai-link`
and one `slimbus7-dai-link`; the package has not been flashed.

The first A2DP boot test (after flashing the isolated package) kept Wi-Fi and
Bluetooth HCI operational but caused the sound card probe to fail with
`MultiMedia4: error getting cpu dai name` and `No soundcards found`. Static
inspection found the cause: the new `mm4-dai-link` referenced
`MSM_FRONTEND_DAI_MULTIMEDIA4`, while the MRR DTS exposed only q6asmdai
children 0--2. The fix is prepared by adding q6asmdai `dai@3`; it has not yet
been rebuilt or flashed. The device must be returned to fastboot to restore
the stable-v2 recovery before the next experiment.

The v2 package added q6asmdai `dai@3` and was flashed directly. Boot capture
`logs/bt-a2dp-v2-postflash-20261119.txt` shows the sound card recovered with
`MultiMedia1` through `MultiMedia4`, `snd-soc-spdif-tx.ko` loaded, and the
existing Wi-Fi/Bluetooth/sensor paths intact. The prior CPU-DAI probe error
and `No soundcards found` condition are gone. A user-space PCM4 PREPARE/audio
playback test remains pending because the diagnostic serial shell stopped
accepting commands after the boot capture; no further payload changes were
made.
