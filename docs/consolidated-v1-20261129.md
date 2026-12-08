# 整合版 consolidated-v1（2026-11-29）

> 目标：把相机 bringup 期间验证过的修复，和更早验证过的**音频 / 背光 / OTG / 充电**，
> 合到一个可刷版本里，并顺手修掉已知的启动期报错。
>
> 产物：`out/arch-flash-consolidated-v1/recovery-consolidated-v1.img`

---

## 0. 结论先说

之前"刷了相机版就丢音频/背光"不是玄学，是**四件独立的事同时发生**：

| 子系统 | 现象 | 真因 | 归属 |
| --- | --- | --- | --- |
| 音频 + 背光 | `No soundcards found`；`sm8250-pinctrl: pin GPIO_139 already requested by 11-0011; cannot claim for sound` → `snd-mrr-kona -EINVAL` | 相机线的 DTB 里 `backlight@11`（ktz8866）是 **okay**，内核 ktz8866 驱动先绑上 0x11 并占了 GPIO139；声卡也要 GPIO139 → 声卡 probe 失败。同时 `mrr_rt8555.ko` 抢不到 0x11，背光也灭 | DTB |
| 音频（扬声器） | 有卡但没声 / SmartPA 不在 | 相机线把 `i2c@984000`（i2c12）关掉了，`speaker-amp@36`（AW88262）挂在它下面，永远不 probe。golden 里这条总线是 `okay` 且 `/delete-property/ interconnects` | DTB |
| OTG | 插 U 盘没反应，只有 device 模式 | 相机线里 `typec@1500` 是 **disabled**、`usb@a600000` 是 `dr_mode="peripheral"` + `high-speed`，而且**根本没有** `otg-vbus@75`（huawei,mrr-rt6160-otg）和 typec↔dwc3 的 role-switch 端点 | DTB |
| 充电 / OTG 供电 | 同上 | 相机版内核把 `CONFIG_CHARGER_QCOM_SMB5` 丢成 `not set`（golden 是 `=y`），PM8150B charger 驱动整个没了 | 内核 .config |

一句话：**相机部分是加对了，但整份 DTB 是另一条更老的 dts 线**（`gpu-audio-gravity-v10-radios`），
它比 golden 基线（`mic4-smp2p13 + OTG12`）少了上面三块。相机线的内核 .config 又少了 SMB5。
所以整合的做法是：**以 golden 为底，只把相机搬过去**，而不是反过来。

---

## 1. 怎么合的

不是二进制打补丁，也不是字符串替换，而是：

```
golden.dts（全绿基线的反编译文本）  +  camera-onto-golden.dtsi（手写覆盖层）
        ↓ dtc -I dts -O dtb
consolidated.dtb  (136,078 B)
```

覆盖层只有 6 段（`.scratch/consolidate/camera-onto-golden.dtsi`）：

1. `&{/soc@0/clock-controller@ad00000}` → `status = "okay"`（camcc：TITAN_TOP_GDSC + MCLK2）
2. `&{/soc@0/pinctrl@f100000}` → 新增 `mclk2_active-state`（gpio96, cam_mclk），phandle `0x207`
3. 根节点新增 `front-mclk`（`mrr,front-mclk`，CAM_CC_MCLK2 的真实 CCF 消费者）
4. `&{/soc@0/cci@ac4f000}` → okay；后摄 `camera@10` 的 MCLK 改 **24 MHz**（golden 原 19.2 MHz）、
   `data-lanes` 改 0 基 `<0 1 2 3>`（golden 原 `<1 2 3 4>`，与 camss 侧不一致）
5. `&{/soc@0/cci@ac50000}` → okay；`i2c-bus@0/@1` 改 400 kHz；新增 `camera@20`（`hynix,hi846`）
6. `&{/soc@0/camss@ac6a000}` → okay，**删掉** `interconnects`/`interconnect-names`；
   后摄端点从 `port@1`（csiphy1，golden 原始接法是错的）搬到 `port@0`（csiphy0，实测接法）；
   `port@2` 新增前摄端点

phandle 从 `0x204` 起新分配（golden 已用到 `0x203`），外部引用只用 golden 自己的
`0xc9`(camcc) / `0x39`(TLMM) / `0x4e`(VIO 1.8V)。

### 为什么不用"v31 为底 + 补 OTG"

因为 OTG 那套在 v31 里不是"少一个属性"，是整块结构缺失（regulator、pinctrl、role-switch 端点、
typec 的 vbus-supply 全部没有），补它要动 8 处、还要跨 DTB 重映射 phandle；
而相机这套只有 6 段、且引用都指向 golden 已有的节点。**改动面小的那一边做底。**

### 合并结果的自检

`dtsem.py`（按节点路径归一化 phandle 后做语义对比）对 golden：

```
节点数 1121 → 1127   仅新增 7 个节点 / 仅删除 1 个节点
新增：camera@20(+port/endpoint)、camss port@0/endpoint、port@2/endpoint、mclk2_active-state、front-mclk
删除：camss port@1/endpoint
属性级差异 9 个节点，逐条都是预期内的相机项
```

对 v31 的相机链路：`cci@ac4f000` / `camera@10` / `camss` 的差异只剩 phandle 编号，
`clock-frequency`(1 MHz)、`data-lanes`、`clock-frequency`(24 MHz)、`reset-gpios` 全部一致。

---

## 2. 内核

`/home/whyyds/matepad-linux-build/.config` = v31 的配置，**只改一行**：

```
- # CONFIG_CHARGER_QCOM_SMB5 is not set
+ CONFIG_CHARGER_QCOM_SMB5=y
```

`make olddefconfig` 之后其他 11000+ 项无变化（已 diff 验证），相机内建项
（`VIDEO_QCOM_CAMSS=y` / `I2C_QCOM_CCI=y` / `VIDEO_HI846=y` / `SM_CAMCC_8250=y`）保持不动。

`include/config/kernel.release` 仍是 `7.2.0-g9814fb2a88ea-dirty`，
和 rootfs 里现成的 `s5k3l6-w8.ko` / `mrr_rt8555.ko` / `mrr_front_mclk.ko` 的 vermagic 一致，
**不需要重编任何 out-of-tree 模块**。

## 3. ramdisk

直接沿用 v31 的（`out/arch-flash-camss-v31/_work/ramdisk.img`），因为它比 golden 的新：

| | golden | v31 |
| --- | --- | --- |
| `mrr-start-backlight` | `insmod mrr_rt8555.ko` | `insmod mrr_rt8555.ko max_level=910`（更亮的上限）|
| f2fs 工具 | — | `fsck.f2fs` / `mrr-fsck-userdata` / `libf2fs.so.10` |
| 自检 | — | `mrr-selfcheck`（init 里打 `/run/selfcheck.txt` 到 console）|
| `fastrpc.ko` | — | 有（因为内核 `QCOM_FASTRPC=m`）|
| `quota_tree/quota_v2.ko` | 有，init 里 insmod | 无，init 里已删这两行 |

`quota_*` 是 v13 线刻意去掉的（和新的 f2fs userdata writer 冲突），v31 现在也是这么跑的，不动。

---

## 4. 刷法与验收

```bash
fastboot flash recovery_vbmeta recovery_vbmeta-consolidated-v1-unlocked.img
fastboot flash recovery        recovery-consolidated-v1.img
```

刷完按这个顺序验（每项一条命令，别跳）：

```bash
# 1. 音频：应该有 card 0 H2021M，且没有 GPIO139 报错
dmesg | grep -iE "gpio_139|snd-mrr-kona|No soundcards"
aplay -l

# 2. 背光：应该有 mrr_rt8555_diag，且能调
ls /sys/class/backlight/
cat /run/backlight-start.log

# 3. OTG：typec 在、角色能切
ls /sys/class/typec/
cat /sys/class/usb_role/*/role
# 插 U 盘 → dmesg 里应有 xhci + usb-storage

# 4. 相机：两条都得出数
/root/prev.sh rear      # 后摄 4208x3120，预览 25 fps 上下
/root/prev.sh front     # 前摄 1280x720
/root/cam-switch.sh front && /root/cam-switch.sh rear

# 5. f2fs / Arch 启动
dmesg | grep -i f2fs
systemctl --failed
```

`/proc/device-tree` 里可核对：`/soc@0/spmi@c440000/pmic@2/typec@1500/status` 应为 `okay`，
`/soc@0/geniqup@9c0000/i2c@984000/otg-vbus@75` 应存在，
`/soc@0/geniqup@ac0000/i2c@a8c000/backlight@11/status` 应为 `disabled`。

---

## 5. 尚未处理的（明确不做/留待后续）

1. 后摄 `no_pm=1` → `Runtime PM usage count underflow` 日志。属模块参数层面，要重编 `s5k3l6.ko`，
   这次只整合不碰驱动。
2. CSIPHY 上电打断 sensor I2C 的顺序问题，现在是靠 `stream_delay_ms=1500` + `cam-setup.sh` 近似，
   没做进 `power_on`/`s_stream`。
3. 前摄无帧率控制（720p ≈ 90 fps）；后摄 `test_pattern` 不生效；后摄无真正 AE/AWB（偏蓝）。
4. `camss` 的 `interconnects` 在合并 DT 里被删（sm8250 的 qnoc provider 不注册，
   留着会 `-EPROBE_DEFER`）。哪天 qnoc 修好了，可以把它们加回来。

---

## 复现

```bash
bash .scratch/consolidate/build-dt.sh    # golden.dts + 覆盖层 → consolidated.dtb，并打语义差异
bash .scratch/consolidate/kcfg.sh        # .config 开 SMB5（幂等）
bash .scratch/consolidate/build-kernel.sh
bash .scratch/consolidate/pack.sh        # 打 recovery 镜像
bash .scratch/consolidate/verify.sh      # 从镜像里抽 FIT 载荷回来核对
```
