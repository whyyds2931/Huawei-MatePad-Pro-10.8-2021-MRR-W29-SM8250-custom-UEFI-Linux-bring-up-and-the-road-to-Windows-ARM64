# dual-sync6 音频修复与实机结果（2026-11-25）

当前装机包：`out/arch-flash-dual-sync6-primary-audio1/`。
用户已确认初次测试音“听到了，声音正常”。随后反馈系统声音小、只有 AUX0 有反应，
因此初次出声不能视为桌面音频完全修复。后续声道映射修复与实测见本文末尾。
最终应用立体声映射和 S16_LE 格式规则后，用户确认“声音大小正常了”。

## 本轮确认的故障

dual-sync6 的实际 DTB 与源文件/STATUS 描述不一致：

| 项目 | dual-sync6 原包 | 本轮修正 |
|---|---|---|
| `/sound/speaker-dai-link/cpu/sound-dai` | `0x104 0x38`，Tertiary | `0x104 0x18`，Primary |
| `/sound/pinctrl-0` | `0x137`，Tertiary 引脚 | `0x102`，已有 Primary 引脚组 |
| 桌面 mixer | Primary 已打开 | 沿用 Primary |
| link-name | Primary TDM0 Playback | 不变 |

这形成了“名字/用户态路由是 Primary，但实际后端和引脚是 Tertiary”的错配。
串口读取 live DT 确认了 `0x38`，GPIO138–141 当时未被占用。
修正前 root 下 `speaker-test -D hw:0,0 -c 4 -r 48000 -F S16_LE` 在 open
返回 `-EINVAL`；修正后同一工具可播放。因此先前“通用播放器不兼容，必须使用
v102 专用播放器”的判断不成立。

本轮只改变这两个 DT 属性。内核、ramdisk、RT8555 模块和 recovery 前 32 MiB
均与 dual-sync6 逐字节一致。没有改 GPIO139 的 pin 定义，没有加载旧 v90 模块。

## 音频原理与后续版本链

播放链：桌面 PipeWire → ALSA MultiMedia1/q6asm → q6routing/ADM →
q6afe Primary TDM（AFE `0x9000`，group `0x9100`）→ 四颗 AW88262 SmartPA。
I2C-3 的 `0x30..0x33` 用于功放配置，实际音频采样通过 TDM 引脚传输。
四颗器件 PID 为 `0x1852`，不是旧占位节点的 AW88261 拓扑。

不能只用 v102 的 `start success` 当作桌面最终成功证据：

- v102：AFE/TDM、ACF、四颗功放和专用播放程序的成功记录。
- arch-v8/v9：固定 TDM 为 48 kHz、4 通道、32 位、4 slots、mask `0xf`，
  字节映射 `0,4,8,12`，并打开 Primary mixer。
- arch-v9c：machine 后端 fixup 同样固定为 4ch/S32_LE。
- arch-v9d：MultiMedia1 前端最多 4 通道，避免 PipeWire 选 8 通道。
- arch-v9e：前端 playback-only，避免同一 ASM session 被录放同时打开，
  出现 ADSP_EALREADY。此版本有桌面 PipeWire RUNNING 和 hw_ptr 前进证据，
  见 `logs/verify/v9e-test.txt`、`v9e-flow.txt`。

当前 WSL 构建缓存 Image 的 SHA256 与 v23/dual-sync6 装机 Image 一致：
`a683b7457ae752ac424bcac947384daed1bfd6a8bc4b97297cdc9d4498e47230`。
对应源码已包含 v9c/d/e 和固定帧几何修复，音频 QDSP6、MRR Kona、AW882xx
均内建。本轮无需重编内核，也无需导入历史模块。`/proc/asound/cards` 的
`sm8250` 名称是 card driver_name，不能据此推断实际绑定的是通用 sm8250.c；
实际 compatible 为 `huawei,mrr-kona-snd`。

装机 ACF SHA256：
`23c0a05148ea5d63c3df3a24d12c3686fadd1d97069fe3afa8f50261152c124a`，
与 v102 的已验证配置一致。

## 验证

- 已通过串口 `reboot bootloader` 自动进入 Fastboot，仅刷 recovery/recovery_vbmeta。
- 两次写入均 OKAY，随后 `fastboot reboot recovery` 成功。
- 启动后 live DT 为 `0x18`，SDDM active、串口 root shell 可用。
- 直接 ALSA 四通道播放连续 8 秒，rc=124 是预设 timeout，期间无写错误。
- AFE group/config/slot mapping/DEVICE_START 均返回 0，四颗 SmartPA 均 start success。
- 通过桌面用户 mrr（UID1001）的 PipeWire 播放返回 0；PCM RUNNING，
  hw_ptr 从 551519 增至 647999，约 2 秒推进 96480 帧。
- 亮度 37、74、原值383 均与 actual_brightness 一致，结束恢复383。
- 用户确认测试音正常。没有证明所有音量/采样率、麦克风或长期休眠均正常。

记录：`logs/audio-root-dt-live.txt`、`audio-root-open-baseline.txt`、
`flash-dual-sync6-primary-audio1.txt`、`audio-primary-boot-health.txt`、
`audio-primary-first-play.txt`、`audio-primary-pipewire-brightness-final.txt`。
第一次 PipeWire 验证误用了 UID1000，因此连接失败；修正为 `id -u mrr` 后通过，
不是驱动回归。早先大文件串口传输堵塞也已恢复，用户当时确认桌面触控正常，
不能记为内核卡死。

## 之前的卡死应如何理解

当前无声的直接根因已由 DT 单变量修正和出声验证确认。此前更换整套内核/
模块后无法启动是另一个问题，现有证据不足以给每个失败包指定同一条 panic 原因。
历史 v69 的 q6core 无让步重试导致 RCU stall 有记录；但不能未经栈证据就把它
认定为所有 v9e/v23 混搭包的确切原因。同步 insmod 阻塞 PID1 与内核 probe
卡死也需要区分，后台运行/timeout 并不能保证内核挂死可被终止。

本轮避免旧闭包与内建音频栈混用。`scripts/load-v90-audio.sh` 源码新增默认
exit77 的显式实验 guard；为了保持本轮 DT-only，未替换已封存 ramdisk 中的
旧 loader。它在当前包中仍存在但没有自动调用，不能声称包内已经有 guard。

`5c00000.remoteproc` 的重复 handover 日志在历史可播放 v9e 和本轮都存在，
没有证据证明它就是此次无声原因；本轮没有用屏蔽日志伪装修复。

## 重建与回滚

构建脚本：`scripts/package-dual-sync6-primary-audio.sh`，只允许已核对基线输入，
并断言 DTS 只改变上述两个属性；输出目录存在时拒绝覆盖。
刷写脚本：`scripts/flash-dual-sync6-primary-audio1.ps1`，校验固定 hash 和目标序列号。
Recovery SHA256：`49e298a3a8baf087e44bd457bdf70168e8c9efe7705db137a3ba325f12b6a512`。
回滚包：`out/arch-flash-arch-disp-v23-rt8555-dual-sync6/`，保持原样。
任何后续生成包都应校验实际 DTB，不能信任旧 STATUS 模板里的 Primary 描述。

## 桌面 AUX 声道修复（同日后续）

用户反馈“只有 AUX0 有反应”。实机 PipeWire Pro sink 使用四通道
`[AUX0 AUX1 AUX2 AUX3]`，直接播放普通立体声时，raw sink monitor 的 RMS
为 `[0.0323543, 0.0323554, 0, 0]`：后两个通道确实没有样本。

同时读取四颗功放寄存器，并对照原厂 `aw882xx_reg.h`：

| I2C 地址 | reg06 / CHSEL | reg07 / RX_SLOTVLD | 按字段定义选取 |
|---|---|---|---|
| 0x30、0x32 | 0x14e8 / LEFT | 0x03be、0x13be / 0x3 | slots 0/1 的左路，即 slot0 |
| 0x31、0x33 | 0x18e8 / RIGHT | 0x2cbe、0x3cbe / 0xc | slots 2/3 的右路，即 slot3 |

因此当前 INIT_CHIP 下仅填 AUX0/1 会漏掉功放需要的 slot3。
没有修改 ACF、寄存器、内核或 DT。`aw_dev_N_volume=5 [3%]` 是驱动原始
衰减数值的线性百分比，不能理解成扬声器只开了 3%；本轮没有盲目调大该数值。

已安装 `config/pipewire/90-mrr-speakers.conf` 到设备
`/etc/pipewire/pipewire.conf.d/90-mrr-speakers.conf`。内置 filter-chain 暴露
双通道 `mrr_speakers`（桌面名 **MatePad Speakers**），用 copy 节点明确发送
`L,R,L,R` 到四个 AUX 通道；原始 sink 维持 100%，由 stereo sink 统一控制音量。
默认输出设为 `mrr_speakers`，验证后音量恢复到 70%。配置保存在 Linux rootfs，
不包含在 DT-only recovery 包里；重建 rootfs 必须重新安装。

软件验证使用 `scripts/verify-mrr-stereo.py`，录制 raw sink 的软件 monitor，
没有打开硬件 capture/ASM 会话。测试结果：

| 输入路径/设置 | AUX0 RMS | AUX1 RMS | AUX2 RMS | AUX3 RMS |
|---|---:|---:|---:|---:|
| 原始 Pro sink，普通立体声 | .0323543 | .0323554 | 0 | 0 |
| MatePad Speakers，75% | .0136495 | .0136499 | .0136495 | .0136499 |
| MatePad Speakers，25% | .0005055 | .0005056 | .0005055 | .0005056 |
| MatePad Speakers，静音 | 0 | 0 | 0 | 0 |

两组复制通道逐样本差值为零；音量缩放与 PulseAudio 的三次方映射一致。
另外已通过默认输出播放“左路两秒—静音一秒—右路两秒”，返回 0。
以上证明软件映射与音量/静音生效，不等同于四个物理扬声器已逐个听音确认；
后续实际听感仍需用户反馈。SDDM、串口正常，boot ID 未变。

证据：`logs/audio-volume-registers.txt`、`audio-stereo-install.txt`、
`audio-stereo-monitor-verification.txt`、`audio-stereo-listen.txt`。
首次安装前状态保存在设备 `/var/lib/mrr-audio-backups/stereo-v1/`。
可复用安装入口：以 root 运行
`scripts/install-mrr-stereo.sh SPEAKERS_CONFIG PCM_FORMAT_CONFIG mrr`，分别传入
`config/pipewire/90-mrr-speakers.conf`、`config/wireplumber/90-mrr-pcm-format.conf`。
回滚本次首次安装：删除设备上述单个 `90-mrr-speakers.conf` 文件，重启 mrr 用户的
pipewire/pipewire-pulse/wireplumber 服务，恢复原始 Pro sink 为默认输出。

## 音量极小：24 位容器对齐不匹配

用户确认声道修复后两段测试音均可听到，但系统声音仍小。功放播放期间
reg0x0c 均为原厂 `0x0964`，没有额外的大幅硬件衰减；软件 sink、内部 stream、
Notification/libcanberra 均未静音且无额外衰减。

进一步核对发现：

- ALSA `S24_LE` 明确使用 32 位容器的低三字节：
  `linux/include/uapi/sound/asound.h`。
- 原厂 `asm_multi_channel_pcm_fmt_blk_v2` 注释要求 24 位放在 32 位容器的
  **最高 24 位**：`out/opensource/Code_Opensource/kernel/techpack/audio/include/dsp/apr_audio-v2.h`。
- 当前 `q6asm-dai.c` 把 S24_LE 声明为 bits_per_sample=24，再由 `q6asm.c`
  发送 v2 格式；没有样本移位。这会按协议形成 8 位、约 48.16 dB 的量级差。
- PipeWire 原始输出实测确实选择 S24_LE；先前直接 ALSA 测试则使用 S16_LE。

已安装 `config/wireplumber/90-mrr-pcm-format.conf`，仅匹配本机 raw sink，
令桌面使用 S16_LE/48k/4ch。TDM 后端仍是 4x32 位，未改内核/固件/功放增益。
实机 `/proc/asound/card0/pcm0p/sub0/hw_params` 确认 S16_LE，播放返回0。
这是当前驱动 ABI 的用户态规避；不声称通用 S24_LE 接口已修复。
若以后恢复高位深，应修正驱动的格式声明/协议或转换，不能简单重新启用 S24_LE。

切换后测试先用20%再40%，用户反馈“变大了，但仍偏小”。由于测试文件峰值仅
1500/32768，且40%软件音量约-24dB，随后恢复70%，播放 ALSA 人声样本和
Ocean 音量提示音继续确认。此处的48dB为协议分析值，没有声压计测量。

记录：`logs/audio-stereo-gain-playing.txt`、`audio-stereo-s16-test.txt`、
`audio-stereo-s16-system-samples.txt`。上述配置均在 rootfs 中持久化。
完整回滚还需移除设备 `/etc/wireplumber/wireplumber.conf.d/90-mrr-pcm-format.conf`。

附：后续只读检查发现亮度 brightness=410、actual_brightness=205（连续两次），
不能沿用此前37/74/383测试，宣称所有亮度档位均一致。本轮没有修改亮度代码；
这个读回差异应留待亮度问题单独核对。

### 用户最终反馈与空闲回归

用户确认“声音大小正常了但是四个通道测试怎么有两个没反应”。原始 Pro sink
的四个 AUX 测试对应传输时隙，当前 ACF 并非每个时隙各接一只功放；因此不能
把两个无声测试按钮直接解释为两只扬声器损坏。日常使用默认的 MatePad Speakers
左右声道测试。四颗功放启动成功和寄存器映射已核对，但四只实体单元独立听音
尚未完成，不将其标为逐只验证通过。原始 Pro sink 仍保留用于诊断。

初版 filter-chain 在无应用播放时仍占用 PCM；最终配置在 capture/playback 两侧
均加 `node.pause-on-idle=true`。重启音频服务后播放系统提示音成功，等待7秒，
两个 sink 均为 SUSPENDED，硬件 PCM 状态为 closed。见
`logs/audio-stereo-idle-fix.txt`。没有重启整机或刷写新内核。
最终 S16_LE + pause-on-idle 配置再次通过四通道复制、25%/75%音量、静音验证；
结束恢复测试前音量，等待6秒后 PCM closed、SDDM active，见
`logs/audio-stereo-final-regression.txt`。
