# 原厂音频源码与扬声器修复索引

日期：2026-11-17（Asia/Shanghai）

## 原厂源码路径

原厂开源包：`H:\\matepad-linux\\MRR-W29-W39_HarmonyOS4.0.0_opensource.tar.gz`

已展开的源码树：

`H:\\matepad-linux\\out\\opensource\\Code_Opensource`

MRR-W29 VA 的原厂音频设备树：

`out/opensource/Code_Opensource/kernel/arch/arm64/boot/dts/vendor/qcom/kona/MRR/W29_VA/huawei-audio.dtsi`

原厂 AW882xx SmartPA 驱动：

`out/opensource/Code_Opensource/kernel/sound/smartpa/aw882xx/`

其中 `aw882xx.c` 识别 AW88262 PID `0x1852`，并按
`aw882xx_spk_reg*.bin` / `aw882xx_rcv_reg*.bin` 这类原厂寄存器配置加载；它不是当前 v86 所用的 ACF 容器接口。

## 原厂硬件/配置证据

- `huawei-audio.dtsi` 定义四个 AW88262 节点：I2C `0x30`–`0x33`，共享复位 GPIO 109，IRQ GPIO 126/110/112/158。
- 原厂 DTS 将四颗器件标记为 `chip_model = "06-01"`，对应 `mrr_chip_model.xml` 中的 `aw88262`。
- 同一读回包的 `super.img` 已提取原厂配置：
  `out/radio-audio/stock-aw88262/aw88262_{0..3}_configs.xml`、
  `mrr_chip_model.xml`、`mrr_common_smartpa_algo.xml`、`mrr_user_defined_scene.xml`。
- 救砖包中的 `images/dtbo.img` 仍保留四个 `huawei,smartpakit_i2c` 节点（地址
  `0x30`–`0x33`）；`images/bootfail_info.img` 的原厂日志还记录了四颗器件
  读到 PID `0x1852` 并成功 probe。这证明原厂运行时路径是 SmartPAkit，而不是
  当前社区 codec 的 `awinic,aw882xx_smartpa` 路径。
- 对救砖包的 boot/recovery/erecovery、dtbo、modem、oeminfo 和 super 镜像做了
  `aw882xx_*`、`acf.bin`、`spk_reg`、`rcv_reg` 及配置文件名检索；没有发现可独立
  加载的 AW882xx ACF/寄存器 bin。XML 仍不是可直接改名的 ACF 容器。

## 已完成的扬声器修复进度

1. v84：麦克风最终基线，已刷入并验证四通道采集；保持为回滚版本。
2. v86：在真实 WSL 构建树打开 `CONFIG_SND_SOC_AW882XX=y`，恢复四个 `awinic,aw882xx_smartpa` 节点和 `Tertiary TDM0 Playback`，静态 DTB/FIT 校验通过；未刷入。
3. v86 的原始阻塞是缺少 `aw882xx_acf.bin`。现已完成一个不刷机的适配实验：
   `scripts/generate-aw882xx-acf.py` 从四份原厂 XML 的公共场景生成 register-only
   ACF（32 个设备/场景条目，AW88262 PID `0x1852`，Linux I2C bus 3，输出到
   `out/radio-audio/stock-aw88262/aw882xx_acf.bin`）。它只转换寄存器/值，不声称
   携带原厂 DSP、校准或 SmartPAkit 用户态语义，必须先做内核解析和硬件回读验证。
4. v87-acf 已完成构建（仍未刷入）：`out/dualboot-mrr-w29-v87-acf/recovery-mrr-w29.img`。
   独立 initramfs 已确认包含 `/lib/firmware/aw882xx_acf.bin`，其 SHA-256 与外部
   ACF 一致；构建输出的 `DUALBOOT-MANIFEST.txt` 记录了 kernel、DTB、ramdisk、FIT
   大小以及 recovery/vbmeta 校验信息。
5. 离线验证脚本 `scripts/validate-aw882xx-acf.py` 已通过：ACF 头、DDE 大小、CRC8、
   bus 4、四个地址和 PID `0x1852` 均匹配；这仍不等于真实硬件已经出声。

## 当前决策

救砖包没有找到现成匹配二进制，因此转入“原厂配置到当前 ACF 接口”的适配验证；
这不是把 XML 冒充成原厂固件，也还没有刷入。下一步应先在真实内核构建中放入生成的
   ACF、确认 `aw882xx_dev_parse_acf()` 能为 Linux bus 3/地址 0x30–0x33 找到 8 个公共场景，
再制作候选镜像。候选必须从 v84 回滚基线派生，并在刷写前同时核对 kernel、DTB 与
FIT manifest 哈希。

## v87-acf 构建记录

- recovery：`out/dualboot-mrr-w29-v87-acf/recovery-mrr-w29.img`
- vbmeta：`out/dualboot-mrr-w29-v87-acf/recovery_vbmeta-mrr-w29-unlocked.img`
- ACF：`out/dualboot-mrr-w29-v87-acf/aw882xx_acf.bin`
- recovery SHA-256：`704BC5B3B59F6E0E82634F0CF9F74E623AF927092EF37D49428A3A6C6D071BAC`
- vbmeta SHA-256：`FA71290AB285FB1694BB6E6FE860E11861C305D97B391037C18C425E18540D58`
- ACF SHA-256：`B604946066DAD1054430FAB7C9FB96A93B253099E17391C290CD244FF1DE23C9`
- 状态：只构建、未刷写；v84 仍是可回滚麦克风基线。

## 关键文件校验

- 原厂 MRR DTS SHA-256：`BBFE5420BC24649B3C975F7C5EAA2052F9C30B74C05F33948C82291E44996643`
- 原厂 SmartPA `aw882xx.c` SHA-256：`642149251D009218C1DB1693E818E5D64CEA33B399A29CBCB5C7FD0AEDBED27A`
- 当前社区 ACF 驱动 `aw882xx.c` SHA-256：`798993A224E5FF0BEF9355D6787CCA413743EC2AD03E2F2D429089FFC8E324D1`
- 原厂 `aw88262_0_configs.xml` SHA-256：`7462C4AFF1AF9A9CD888500826D9266333BBEB2887BE298DA613A25FE2CB25DD`

bus 3 修订包已实际刷入并启动：四个 I2C 设备均绑定 `aw882xx_smartpa`，ASoC DAPM
中出现 `Tertiary TDM0 Playback -> Speaker_Playback_3_30..33` 四条路径。
运行态 ACF SHA-256：`42B334591BB35C22206E35441E8C13C8234FE3ED5CBBED972EE817BE7ADF363F`。
recovery SHA-256：`E05015AFFE4069D3E1AB98473DF671CE98D2FFE9940EBE13082157398180A1E3`。
当前系统没有 `aplay`/`tinyplay`，因此只确认了驱动和播放拓扑，不宣称已经听到扬声器声音。

## v87 运行态与 v88 阻塞修复

v87 bus-3 ACF 修订包已启动运行；四个节点绑定 `aw882xx_smartpa`，ACF 文件存在，
并且 DAPM 中有四条 `Tertiary TDM0 Playback -> Speaker_Playback_3_30..33` 路径。
运行态把 `TERT_TDM_RX_0 Audio Mixer MultiMedia1` 置 1 后，PCM 已能通过
`HW_REFINE/HW_PARAMS`，但在 `PREPARE` 阶段收到 DSP `AFE enable for port 0x9020 failed -22`。

该错误对应 q6afe 的已知协议缺口，而不是 ACF 文件缺失：TDM 控制字段未进入 AFE
参数包，且 TDM group device 未在端口启动前配置/启用；同时 Tertiary TDM 的 DTS
节点没有同步参数。已按 DBY-W09 同平台修复补齐，形成 v88 build-only 包：
`out/dualboot-mrr-w29-v88-tdm-fix/`。完整证据与 hash 见
`docs/audio-v88-tdm-fix.md`。

构建脚本修正 FIT ramdisk 描述后，v87-acf 最新 recovery SHA-256 为：
`0B1A7953867BB157F9D7D69FC87449994AB8DA3DEE6D16C29F1BD841424149BD`。

首次刷入 v87-acf 后的运行态证据显示，四个节点实际为 Linux `i2c-3`，不是原厂
Android 日志中的 bus 4；因此已生成 bus 3 修订包。尝试在已绑定设备上通过 sysfs
热解绑/重绑验证时，驱动解绑没有返回，后续不再采用这种热重载方法，改为完整重启后
再测试。
