# stable-v2 驱动聚合审计

日期：2026-11-19

## 基线

stable-v2 以 `out/gravity-v17-hall-gyro-r2/` 为唯一基线，Image、已有
initramfs 中的音频/麦克风、Primary-TDM、AW88262、触控、霍尔、陀螺仪、
重力、振动、PMIC/HID、USB 路径均未重新编译或改写。新增 DTB 只在该树上
重新打开 QCA6390 PMU、PCIe 和 UART6 Bluetooth 节点。

## 无线模块闭包

| 层 | 模块 |
|---|---|
| Bluetooth core/crypto | `bluetooth.ko`, `ecc.ko`, `ecdh_generic.ko`, `kpp.ko`, `libarc4.ko` |
| QCA UART HCI | `hci_uart.ko`（内含 `hci_qca`）、`btqca.ko`、`btbcm.ko` |
| Bluetooth profiles | `rfcomm.ko`, `bnep.ko`, `hidp.ko`（HFP/PAN/HID 协议层） |
| RF/power | `rfkill.ko`, `rfkill-gpio.ko`, `pwrseq-qcom-wcn.ko` |
| Wi-Fi bus | `phy-qcom-qmp-pcie.ko`, `mhi.ko`, `mhi_pci_generic.ko`, `qrtr-mhi.ko`, `pci-pwrctrl-pwrseq.ko` |
| Wi-Fi MAC/ath11k | `cfg80211.ko`, `mac80211.ko`, `ath.ko`, `ath11k.ko`, `ath11k_pci.ko` |

所有上述目标在 `/home/whyyds/matepad-linux-build-gravity-v1` 使用严格
modpost 编译通过；没有使用 `KBUILD_MODPOST_WARN=1`。`modinfo` 已确认：

- `hci_uart.ko` 匹配 `qcom,qca6390-bt`，依赖 `bluetooth,btbcm,btqca`；
- `pwrseq-qcom-wcn.ko` 匹配 `qcom,qca6390-pmu`；
- `ath11k_pci.ko` 匹配 PCI `17cb:1101`，依赖 `ath11k,mhi`；
- QCA 固件为 `htbtfw20.tlv`、`mrr_htnv20.bin`、QCA6390 `amss/m3/board/board-2`；
  `regulatory.db` 和签名 `regulatory.db.p7s` 也随包提供。

## DTB 静态结果

`sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb` 已展开检查：

- `qca6390-pmu`: `status = "okay"`，`vddrfa0p95-supply = vreg_s6a_0p95`；
- UART6 的 `qcom,qca6390-bt`: `status = "okay"`，`firmware-name = "mrr_htnv20.bin"`；
- PCIe0/PHY/port 和 `wifi@0`（`17cb:1101`）为 `okay`；
- `sound`、`Primary TDM0 Playback`、WCD capture、霍尔 gpio-keys 仍存在；
- 没有替换 v17 的 SmartPA、TDM 参数或传感器节点。

## 蓝牙音频的真实剩余阻塞

这版已经解决“没有 HCI 控制器”的软件闭包，但还不能宣称 A2DP 已打通。
当前 q6afe/q6afe-dai/q6dsp-lpass-ports/q6routing 只注册
`SLIMBUS_0..6`，没有 `SLIMBUS_7_RX`/AFE `0x400e`、MultiMedia4 的 DAI 和
mixer route；当前 machine/DTB 也没有 A2DP offload link。因此即使 HCI
扫描恢复，音频传输仍缺少 ADSP offload backend。下一轮应把 SLIMBUS_7
作为独立的单变量音频实验，不改本稳定包的扬声器/麦克风路径。

## 交付边界

`out/stable-v2-drivers/` 只生成了未刷写的 recovery/vbmeta、Image、DTB、
initramfs 和校验文件。没有自动刷机、重启、配对、写入 Bluetooth 地址或
修改 userdata。内核 initramfs 不塞入 300 MB 级桌面用户态；BlueZ/
`bluetoothd`/`btmgmt`、NetworkManager、`iw`、`wpa_supplicant` 和
`wireless-regdb` 已在 `out/radio-audio/alpine-radio-desktop.tar.gz` 的
桌面附加层中，不能把“内核驱动已打包”误认为用户态已启动。设备端验证仍需
人工确认后执行：先验证 HCI/`wlan0` 枚举，再单独验证 A2DP backend。
