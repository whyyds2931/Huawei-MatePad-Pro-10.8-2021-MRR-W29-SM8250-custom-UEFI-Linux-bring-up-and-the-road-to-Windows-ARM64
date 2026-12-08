# MRR-W29 稳定功能汇总与 v1 基线

更新时间：2026-11-14（Asia/Shanghai）

当前最新稳定启动基线：`out/dualboot-mrr-w29-v61/`。v61 使用 stable-v1
内核/initramfs 和禁用音频 DT，已回滚并部署到 recovery；v64-v68 音频/内核
实验分支均已归档，不得作为默认启动输入。

通过 Android `boot` 分区刷写 UEFI 的路线已经归档为旧版。包括 stable-v1
boot 镜像、no-auto-return、永久菜单和 permanent candidate 包；它们只保留
用于复现和取证，当前设备不要再运行对应的 flash 脚本。旧路线说明见
`out/archive/uefi-boot-route/README.md`。

这份清单只记录已经有真机证据的功能。仅编译通过、设备树静态检查通过或
“理论上应该可用”的项目不会标为成功。汇总版必须从稳定基线重新打包，不能
把 v57/v58 音频实验直接合入。

## 已在真机确认成功

| 功能 | 证据与范围 | 汇总版处理 |
| --- | --- | --- |
| UEFI 启动 | v18 在 MRR-W29 上启动 Linux；音量键可移动选项，电源键可确认 | 保留 v18 UEFI。boot SHA256：`9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a` |
| HarmonyOS 返回 | `/bin/mrr-return-harmonyos` 完成退出、卸载桌面并回到 HarmonyOS；原厂 boot 哈希有校验 | 保留 AutoReturn 路径；不采用 v19/v20 永久菜单实验 |
| Linux 桌面 | Xorg、Xfce、fbdev/RAM 桌面启动成功 | 从 v38/v37 基线重建；只移植已验证的 USB 改动，不直接使用 v54 的音频 DTB |
| 触控 | GT7382 真机枚举；触点位置、划线、多指和桌面点击均确认正常 | 保留 `mrr_gt7382.ko` 和现有触控配置 |
| 屏幕键盘与桌面布局 | 屏幕键盘可输入 `linux123`；图标、菜单和 DPI 经用户确认合适 | 保留 desktop-v2 配置，不改内核启动链 |
| userdata 安全回退 | `/dev/sda41` 可只读挂载；主线 F2FS 写入失败时自动进入 RO + tmpfs overlay；真实 userdata 保持不变 | 保留 v37 fallback，禁止格式化和强制 fsck |
| 持久 Linux 桌面镜像 | 16 GiB ext4 `desktop.img` 已写入 `/data/mrr-linux`，卸载/重挂载后文件校验通过 | 汇总版使用已验证 desktop-v2 镜像；不覆盖 HarmonyOS 文件 |
| GPU 基础提交 | Adreno 650/GMU 初始化；CP_NOP 8 次提交和 fence 通过 | 保留 v23/v25 的 GPU 固件和基础配置 |
| GPU 渲染基础 | GLES/渲染测试、Mesa direct rendering、Xorg glamor 均通过 | 保留 v25 的 WC/cache 准备改动 |
| 电池温度 | PM8150B ADC 电池温度读取和单位转换通过；约 25–31°C 的运行时读数 | 保留温度驱动；不宣称充电控制已完成 |
| Wi-Fi | QCA6390 PCIe 枚举、ath11k 固件加载、2.4/5 GHz 扫描、DHCP、网关 ping、DNS/HTTPS 通过 | 纳入 v27 无线配置和 MRR 固件 |
| 蓝牙基础 | MRR 蓝牙固件/NVM 加载；控制器上电、Bluetooth 5.2 信息和扫描发现通过 | 纳入固件、QCA UART 和 Blueman 启动修复；地址仍需正式校准 |
| USB 诊断串口 | DWC3 gadget + ACM 在后续版本出现 COM27；Linux 串口命令和日志读取成功 | 纳入 v54/v56 的 gadget、禁用 autosuspend 配置 |

## 只通过离线检查，不能算真机成功

- v57/v58 WCD938x、SoundWire、Q6AFE capture-only 声卡：编译和 `modpost` 通过，
  但真机没有 `/proc/asound/cards`。
- LPASS pinctrl 和 SM8250 interconnect 的内建配置：v58 启动出现 RCU stall，
  不能纳入稳定版。
- AW88262 播放驱动：已经读到四颗 PID `0x1852`，并提取配置文件，但没有完成
  主线驱动移植和实际播放验证。
- 永久 UEFI 双系统菜单：v19/v20 出现 SimpleInit 异常，不能替代 v18 AutoReturn。
- Mesa 高度对齐和 damage shim：离线测试改善了部分 stale pixel，但真实 Xfce
  仍有拖尾，不能标为最终 GPU 修复。

## 明确排除

- 音频扬声器、麦克风、录音、音量控制：当前没有 ALSA 声卡和真实录音证据。
- 蓝牙配对、蓝牙音频：尚未完成目标设备配对和 A2DP/HFP 测试。
- 原生面板 DRM 接管：当前稳定桌面使用 UEFI/simpledrm 路径。
- 充电控制、完整电源管理、挂起/唤醒：只有温度和部分按键/调频测试，不足以交付。
- v58 音频实验包：因 RCU stall 退回，不作为稳定版输入。

## 汇总版固定输入

1. UEFI/boot：v18/v38 已验证 boot，固定使用上面的 SHA256。
2. 桌面与 userdata：v38/v37 fallback + desktop-v2 持久镜像。
3. GPU：v25 的基础 GPU/WC/cache 改动；不加入 v26 damage replay。
4. 触控：GT7382 模块和现有用户空间布局。
5. 无线：v27 的 MRR QCA6390/ath11k、蓝牙固件和启动脚本。
6. USB：只移植 v54/v56 已验证的 gadget/ACM 和 autosuspend 配置；不带入它们的音频 DTB。
7. 音频：暂时保持关闭或隔离为手动实验模块，不能阻塞桌面启动。

## 交付前检查

稳定版必须重新完成以下真机冒烟测试：UEFI Linux 启动、音量/电源键、Xfce
触控、屏幕键盘、GPU 基础渲染、userdata RO fallback、Wi-Fi 扫描和联网、蓝牙
扫描、COM 串口读取，以及退出回 HarmonyOS。任何一项失败都不替换当前稳定基线。

## stable-v1 构建结果

已生成未刷写汇总包：`out/stable-v1/`。

- boot：`9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a`
- patch：`f0f178d60afb59e771503f0b9a8995529e3dffb465ed7da08cc6f11b9c4c7d81`
- DTB：`c9bb226f862494736342d06361ea13cf8e64633362e697294eb9adbb6fd489dc`

菜单已经从原来的 `boot.timeout = 0` 改为 15 秒，并包含：

1. `Linux Desktop (stable v1)`，默认项；
2. `HarmonyOS / Android (experimental)`，可见项，使用已修正的
   `locate://block@stockboot` 路径。

菜单配置和 UEFI 按键 mock 检查通过。Linux 项在此前 v18 已经真机验证；
HarmonyOS/Android 链式启动入口只完成配置和离线检查，仍需单独真机验证。

## 无自动回退版本与桌面附加层

当前 stable-v1 使用的是已验证的 AutoReturn boot。应先用它确认菜单和 Linux
启动正常，再考虑切换到 `out/stable-v1-no-auto-return/`。该目录使用永久 boot
模式重新编译了 UEFI，理论上不会回写原厂 boot，但这是新的、尚未真机验证的
启动链；如果出现 SimpleInit 异常，应从 Fastboot 刷回 stable-v1 的已知 pair。

无线管理软件和 GPU 测试程序放在 `out/stable-v1/desktop-addons/`，没有塞入
64 MiB ESP。附加层包括 NetworkManager、nmcli/nmtui、Blueman、bluetoothd、
wpa_supplicant、PulseAudio、polkit，以及 Adreno render/scanout 测试程序。

## 集成桌面镜像（desktop-v3）

为避免只把程序放在主机附加目录而导致平板桌面看不到，`scripts/integrate-stable-v1-desktop-addons.sh`
会从已验证的 desktop-v2 根文件系统生成 desktop-v3 根文件系统，并加入：

- NetworkManager、nmcli、nmtui、nm-applet；
- BlueZ、bluetoothd、Blueman 管理器和托盘小程序；
- Adreno 650 的 render、scanout、submit 三个测试程序；
- Xfce 菜单项和桌面快捷方式；
- 启动桌面时自动启动 NetworkManager 与 bluetoothd。

`scripts/build-integrated-desktop-image.sh` 生成的
`out/desktop-v3/desktop-16g.img.gz` 已通过 `e2fsck -fn`，并保留原有
16 GiB 镜像布局。该镜像只替换 Linux 桌面文件，不触碰 boot、patch、HarmonyOS
分区或原始 userdata 文件；已有 Linux 安装可使用
`scripts/update-desktop-image.sh` 原子替换 `mrr-linux/desktop.img`，不需要
重新刷 boot，也不会格式化 userdata。更新前应停止桌面并按脚本校验哈希。
