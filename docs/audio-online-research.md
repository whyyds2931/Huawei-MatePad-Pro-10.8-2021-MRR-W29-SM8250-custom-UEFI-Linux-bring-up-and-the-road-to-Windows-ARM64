# MRR-W29 音频网上方案核对

检索日期：2026-11-13（Asia/Shanghai）

## 找到的实机方案

### svesnav/linux-dby-w09

仓库：https://github.com/svesnav/linux-dby-w09

这是同为华为 MatePad、同为 Qualcomm SM8250 的 DBY-W09。仓库的硬件状态明确写着：

- Speakers (4× TFA9874)：work
- Microphones (WCD938x)：work
- ADSP、SoundWire、Wi-Fi、蓝牙和按键也已工作

它没有移植整套华为 `techpack/audio`，而是在主线 SM8250 ASoC 上补了几个关键协议差异：

1. `sound/q6afe-tdm-ctrl.py`：把设备树里的 TDM data-out、invert-sync、data-delay 真正传给 AFE。
2. `sound/q6afe-tdm-group.py`：在启动 TDM 端口前配置并 enable group device；否则 ADM COPP 打开会失败。
3. `sound/q6routing-s32.py`：让 q6routing 对 `S32_LE` 后端使用 32-bit COPP。
4. `sound/sm8250-pri-tdm.py`：配置 primary TDM、4 slots、32-bit、6.144 MHz，并把麦克风后端设为 4 通道。

这四个脚本是当前最有价值的公开修复参考：

- https://github.com/svesnav/linux-dby-w09/tree/main/sound
- https://raw.githubusercontent.com/svesnav/linux-dby-w09/main/sound/q6afe-tdm-group.py
- https://raw.githubusercontent.com/svesnav/linux-dby-w09/main/sound/q6afe-tdm-ctrl.py
- https://raw.githubusercontent.com/svesnav/linux-dby-w09/main/sound/q6routing-s32.py
- https://raw.githubusercontent.com/svesnav/linux-dby-w09/main/sound/sm8250-pri-tdm.py

### Huabin1010/dagu-mainline-linux

仓库：https://github.com/Huabin1010/dagu-mainline-linux

这是 Xiaomi Pad 5 Pro 12.4，同为 SM8250。其音频记录确认：

- `remoteproc0` 的 ADSP 为 running；
- WCD9385 RX/TX 已绑定 SoundWire；
- ALSA card 已出现；
- PipeWire 默认扬声器和内置麦克风可用。

它的功放是 CS35L41，不是 MRR-W29 的 AW88261，因此只能借鉴 ADSP/SoundWire/用户态音频启动方式，不能直接套功放配置。

参考：https://raw.githubusercontent.com/Huabin1010/dagu-mainline-linux/main/linux-mainline/docs/dagu-audio-s2idle.md

## 对 MRR-W29 的直接结论

MRR-W29 的厂商开源 DTS `out/opensource/Code_Opensource/kernel/arch/arm64/boot/dts/vendor/qcom/kona/MRR/W29_VA/huawei-audio.dtsi` 明确写的是：

- `tdm_pri_rx` / `tdm_pri_tx`；
- TDM 时钟 `6144000`；
- `qcom,tdm-max-slots = <4>`；
- 4 个 SmartPA；
- 5 个模拟麦克风；
- WCD/SoundWire 音频路由。

当前 MRR 主线 DTS 却把四扬声器后端接到了 `TERTIARY_TDM_RX_0`，这与厂商 DTS 和 DBY-W09 的公开实现不一致。当前 v50/v51 还把 `QRTR`、QMI、QDSP6 和 ASoC 基础层拆成手动模块，导致 `qmi_handle_init()` 失败，ADSP 没有启动；这也是当前“无声”的直接原因。

## 推荐修复路线

暂不继续使用 v50/v51 的 Kona 手动模块包，也不继续盲目添加模块。应回到已验证的 v44/v38 内建 ADSP/QRTR 基线，然后：

1. 把 DBY-W09 的四个主线 q6afe/q6routing/TDM 修复移植到 MRR 内核。
2. 将 MRR 四扬声器链接从 tertiary TDM 改为厂商 DTS 指定的 primary TDM，使用 4 slots、32-bit、6.144 MHz。
3. 保留 MRR 自己的 AW88261 节点、SmartPA 固件和 reset GPIO；不套用 DBY 的 TFA9874 节点。
4. 保留 WCD938x/SoundWire capture 路由，ADSP/QRTR/QMI 先以内建方式启动。
5. 只有离线检查确认 `unknown symbol`、`qmi_handle_init`、TDM group 和 AFE 参数错误都消失后，才制作新的 boot/patch 测试包。

这个路线有同平台公开实机依据，同时匹配 MRR-W29 自己的厂商 DTS；目前没有找到已经公开发布、可直接刷入 MRR-W29 的完整 Linux 音频包。
