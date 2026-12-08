# Arch 桌面阶段：Weston 闸门与 Plasma 载荷

> **⚠️ 本文第 1 节已过时（2026-11-26 起）。**
> 文中"屏幕不是通过 msm 输出的""`simpledrm` 是唯一 KMS 设备"
> "`msm.separate_gpu_kms=1`"等描述，是 2026-11-20 之前的状态。此后原生
> AUO OTM1901A 双 DSI 面板驱动上线，GPU 与 display 已合回同一 DRM 设备，
> `separate_gpu_kms` 参数被改名废弃、旧 cmdline 静默失效。
> 当前显示链路事实见 [显示链路收口记录](display-panel-otm1901a-verified.md)。
> 本文余下部分仍然有效的，是**"桌面必须先证明再启用"的方法论**与
> Weston 闸门工具的设计——这部分不因硬件路径变化而废弃。

本文记录 `stage=desktop` 的 Arch 镜像做了什么、为什么这样设计，以及真机上
怎么用它把 Phase 4 的结论跑出来。

一句话结论：**本轮交付的是"可验证的桌面前置环境"，不是"开箱即用的 Plasma 平板"。**
原因是显示路径的硬件事实，而不是软件打包没做完。

---

## 1. 决定性约束：屏幕不是通过 msm 输出的

板级设备树把显示面板显式关掉了：

```dts
/* dts/sm8250-huawei-mrr-w29.dts */
&display_panel {
    /*
     * Huawei's released MRR-W29 VA source identifies this panel as
     * AUO OTM1901A 10.8-inch video mode.  The vendor LCD-kit driver is not
     * a mainline panel driver, so keep the panel disabled until a native
     * DRM panel binding is added; the bring-up image uses simple-framebuffer.
     */
    status = "disabled";
};
```

于是运行时是**两个 DRM 设备**：

| 设备 | 来源 | 作用 | 是否可扫描输出 |
|---|---|---|---|
| `simpledrm` | UEFI `simple-framebuffer`（1600×2560 那块保留内存） | 唯一的 KMS 设备，提供 connector | 是（哑缓冲 + 影子帧缓冲） |
| `msm` | 内核 cmdline `msm.separate_gpu_kms=1` | 只出 `/dev/dri/renderD128` | 否，没有 connector |

这带来一个绕不开的结构性问题：**GPU 渲染和扫描输出不在同一台设备上**。
Freedreno 画到 msm 的 buffer 上，再由 KMSRO 路径交给 simpledrm 的影子帧缓冲，
最后由 UEFI 留下的那块线性内存显示。

这条跨设备路径已经在 Xorg 下被反复验证过，结论明确记录在
[GPU 与桌面验证记录](gpu-desktop-validation.md)：

- Mesa 25.1.9 下 FD650 硬件渲染可用（GLES 3.2 / GL 4.6），KMSRO 也能跑；
- 但**画面留下旧窗口边框（stale pixel / trails）**，`glFinish`、强制全帧更新、
  三次内核补丁（WC 扫描输出、arm64 WC 页准备、上一帧 damage 重放）都没解决；
- 最终结论是 `v26` 之后**显示调查按用户要求暂停，运行时桌面退回 fbdev**。

> "GPU desktop is NOT validated for delivery. Display investigation paused at
> the user's request; runtime desktop returned to fbdev."
> —— `docs/gpu-desktop-validation.md` 第 158–161 行

所以当前可用的桌面（Alpine 3.22 + Xfce）实际跑在 **fbdev** 上：能显示、能触控，
但没有 GPU 合成。Arch 桌面阶段要回答的，正是"能不能把这条路径换成 Weston/KWin"。

---

## 2. 因此 desktop 镜像的默认状态是 multi-user

`stage=desktop` **不会**把 `graphical.target` 设成默认。这不是保守，是三条具体理由：

1. 合成器一旦成为默认目标，它会在 `simpledrm` 上抢 DRM master。若它卡住或留下
   冻结帧，屏幕上就既没有登录提示也没有错误信息，诊断只能靠串口。
2. 路线的顺序是先 Weston 再 KWin（`docs/linux-architecture-audit-and-roadmap.md`
   第 4 节）。默认进图形等于跳过了 Weston 验收，与路线图冲突。
3. 已知的残影问题意味着"能亮"不等于"能用"。把它做成默认，会把一个未验证的
   状态变成用户每次开机都要面对的状态。

取而代之的是一个**闸门**：

```text
mrr-gpu-check          证明渲染器是 FD650 而不是 llvmpipe（不碰显示，可 SSH 跑）
        ↓
mrr-weston --gate 60   在真实 DRM 后端跑 60 秒，存活且无新 GPU fault 才写戳
        ↓                       ↓ 写 /var/lib/mrr/weston-gate-ok
mrr-desktop-mode enable  只有存在戳才允许把默认目标切成 graphical.target
```

`mrr-desktop-mode enable` 在没有戳时会拒绝执行，并打印出应该先跑哪条命令。
`--force` 可以绕过，但它会在屏幕上明确写出"将出现残影且无法诊断"。

---

## 3. 载荷内容

包（`DESKTOP_PKGS`，在 base 之上追加）：

| 类别 | 包 |
|---|---|
| 合成器 | `weston`、`kwin`（经 `plasma-meta`） |
| 桌面 | `plasma-meta`、`konsole`、`dolphin`、`plasma-nm`、`plasma-pa` |
| 登录 | `sddm`（`DisplayServer=wayland`） |
| 字体 | `noto-fonts`、`noto-fonts-cjk`、`ttf-dejavu` |
| 输入法 | `fcitx5`、`fcitx5-rime`、`fcitx5-configtool` |
| 诊断 | `mesa-utils`（`eglinfo`/`es2_info`） |

设备侧资产（`config/desktop/` → 镜像内路径）：

| 源文件 | 镜像路径 | 作用 |
|---|---|---|
| `weston.ini` | `/etc/xdg/weston/weston.ini` | DRM 后端、关 Xwayland、不待机、`renderer=gl` |
| `mrr-gpu-check` | `/usr/local/bin/` | Phase 4 预检，五项判据，退出码 0/1/2 |
| `mrr-weston` | `/usr/local/bin/` | 闸门运行器，证据写 `/var/log/mrr/weston-<UTC>.log` |
| `mrr-desktop-mode` | `/usr/local/bin/` | `status/enable/disable/reset-gate` |
| `sddm-10-mrr.conf` | `/etc/sddm.conf.d/10-mrr.conf` | Wayland greeter |
| `profile-mrr-wayland.sh` | `/etc/profile.d/mrr-wayland.sh` | 登录 shell（控制台/SSH）下导出 Qt/GTK/输入法变量 |

设计上的几个刻意选择：

- **`weston.ini` 不写 `[output] name=`。** simpledrm 的 connector 名字取决于它注册的
  connector 类型，不保证是 `DSI-1`；按 weston.ini(5)，没有 `name=` 的 `[output]`
  段适用于所有未单独配置的输出，所以运行不依赖猜测。最坏情况是该段被忽略、
  Weston 用默认输出配置，仍然能起来。需要固定时用 `mrr-weston --list-outputs`
  读出真实名字再写死。
- **`/etc/profile.d` 只覆盖登录 shell。** SDDM 启动的 Plasma 会话环境来自
  `pam_env` 读的 `/etc/environment`，Plasma 自己的 `startplasma-wayland` 也会设置
  `QT_QPA_PLATFORM`。所以 `mrr-wayland.sh` 定位是控制台/SSH 的便利项，不是
  桌面会话的必需项——也因此没有把 `QT_QPA_PLATFORM` 写进 `/etc/environment`：
  那会连带影响 SSH 和 X 客户端。fcitx5 在 Plasma 里应通过输入法 KCM 启用。

- **`xwayland=false`。** 首次验证的目标是把 DRM/Wayland 路径单独隔离出来，多一个
  X server 只会多一个变量。
- **`panel-position=none`。** 让合成器表面成为屏幕上唯一的东西，残影会非常明显，
  不会和面板重绘混在一起。
- **不全局设置 `MESA_LOADER_DRIVER_OVERRIDE`。** 全局强制会掩盖 llvmpipe 回退，
  而 llvmpipe 回退正是闸门要抓的东西。历史验证里用过的 `pl111` 覆盖只在需要时
  手动加，不进配置。
- **`/var/lib/mrr` 与 `/var/log/mrr` 归 `mrr` 所有（0750）。** 否则每次跑闸门都要
  sudo，证据会散落在 root 的会话里。

---

## 4. 真机操作顺序

前提：已经按
[Arch 第一阶段实施记录](arch-phase1-implementation.md) 第 7 节把镜像装进
`/data/mrr-linux/arch-root.img`，并用 `mrr-arch-boot enable` 打开启动门控。

> **装桌面镜像会覆盖 base 镜像。** 设备侧只有 `arch-root.img` 一个安装槽
> （`install-arch-image.sh` 里的 `ARCH_IMAGE_NAME` 固定），本地产物叫
> `arch-desktop-root.img.gz` 只是为了避免覆盖仓库里已验证的 base 镜像。
> 设备上重复安装时旧镜像会被改名成 `arch-root.img.prev` 而不是删除，
> 但 `.prev` 只留一份——想同时保留 base 与 desktop，先把
> `/data/mrr-linux/arch-root.img` 拷出来。

```sh
# 0. 进系统后先确认 systemd 起来了、串口和 SSH 可用
systemctl is-system-running

# 1. 渲染器预检（不碰显示，屏幕上的控制台仍在）
mrr-gpu-check

# 2. 看输出连接器真实名字（决定要不要给 weston.ini 写 name=）
mrr-weston --list-outputs

# 3. 闸门运行：60 秒，存活 + 硬件渲染 + 无新 GPU fault
mrr-weston --gate 60

# 4. 闸门通过后再允许图形默认启动
mrr-desktop-mode status
mrr-desktop-mode enable
systemctl isolate graphical.target     # 不重启先试
```

回退永远是两条：

```sh
mrr-desktop-mode disable               # 默认目标改回 multi-user
systemctl isolate multi-user.target    # 立刻离开图形会话
```

换了内核、Mesa 或固件之后必须 `mrr-desktop-mode reset-gate`，因为戳里记的是
当时的 `uname -r` 与 renderer。

---

## 5. Phase 4 判据映射

路线图第 4 节要求 Weston 验收必须确认"Freedreno/FD650、无 llvmpipe、无 GPU fault、
无 stale pixel，并连续运行 30–60 分钟"。逐条落到命令上：

| 路线图判据 | 命令 | 通过条件 |
|---|---|---|
| Freedreno / FD650 | `mrr-gpu-check` | `renderer-hw` 为 PASS，字符串含 FD650/Adreno/freedreno |
| 无 llvmpipe | `mrr-gpu-check` | `renderer-hw` 与 `eglinfo-hw` 都不出现 llvmpipe/softpipe/swrast |
| render node 存在且属于 msm | `mrr-gpu-check` | `render-driver` = PASS |
| KMS 侧可见 | `mrr-gpu-check` | `kms-connected` = PASS，`simple-framebuffer` 已绑定 |
| 无 GPU fault | `mrr-weston --gate N` | 运行前后 dmesg 计数差为 0 |
| 连续运行 30–60 分钟 | `mrr-weston --gate 1800` 或 `3600` | 退出码 124（被 timeout 杀掉 = 一直活着） |
| 无 stale pixel | **只能人眼确认** | 见下 |

最后一条是唯一无法自动判定的。`panel-position=none` 让屏幕只剩一个平面，
残影会表现为旧窗口边框不消失或者移动时的拖影。建议的判读方式：

1. 在 Weston 里开一个终端窗口并移动它，观察旧位置是否留下边框；
2. 把窗口尺寸改成非 4 像素对齐的奇数尺寸（例如 1001×751），历史问题正是在
   这个尺寸下暴露的（A6xx 的 16×4 GMEM 传输要求高度按 4 对齐，Mesa 的 KMSRO
   路径只对齐了宽度，见 `gpu-desktop-validation.md` 第 102–112 行）；
3. 连续拖动 10 分钟，再静置观察是否有逐渐出现/逐渐消失的残留。

`--gate` 只覆盖机器可判定的部分。人眼结论要单独记录，不要把
"闸门通过"当成"画面正常"。

---

## 6. 已知失败模式与对应处置

| 现象 | 最可能原因 | 处置 |
|---|---|---|
| `mrr-gpu-check` 报 `render-node` 缺失 | cmdline 缺 `msm.separate_gpu_kms=1` | 确认 UEFI boot.cfg 的 cmdline；该参数在 `scripts/build-stable-v1.sh` 里 |
| `renderer-hw` 报 llvmpipe | 没有 render node，或 GBM 走了 `kms_swrast` | 先修 render node；不要用 `MESA_LOADER_DRIVER_OVERRIDE` 掩盖 |
| weston 启动即退出，日志无 GL renderer | simpledrm 上 `gbm_create_device` 失败 | 看 `/var/log/mrr/weston-*.log` 首个 `[renderer-gl]`/`[drm]` 错误 |
| weston 能起但屏幕全黑 | 扫描输出没接上（影子帧缓冲未更新） | `mrr-weston --list-outputs` 确认 connector 是 `connected` |
| 退出 weston 后控制台花屏/空白 | 未把 VT 抢回来 | `mrr-weston` 已尽力 `chvt` 回原 VT；仍异常时 `systemctl restart getty@tty1` |
| sddm 起不来 | Wayland greeter 需要 `kwin_wayland --drm`，正是未验证的路径 | 用 `mrr-weston` 手动跑，不要先调 sddm |
| 残影 | 第 1 节所述的跨设备扫描路径缺陷 | 这是内核/Mesa 层问题，不是配置问题，见下一节 |

---

## 7. 距离"Plasma 可用"还差什么

按依赖顺序，三个前置条件没有一个能靠打包解决：

1. **面板原生 DRM 驱动。** 面板是 AUO OTM1901A，video mode，双 DSI。
   vendor 的 LCD-kit 驱动不是 mainline panel 驱动。补上之后 `msm` 自己就有
   connector，GPU 与扫描输出回到同一设备，跨设备路径整体消失——这是最干净的解法。

2. **或者修好 msm → simpledrm 的呈现路径。** 已经试过三条内核补丁（WC 分配、
   arm64 WC 页准备、上一帧 damage 重放）都不成立；剩下未试的方向是把
   Mesa 的 KMSRO 对齐修复
   （`patches/mesa/0001-freedreno-a6xx-kmsro-pad-height.patch`，已写好但未替换
   安装版 Mesa）与 simpledrm 的 damage 语义一起验证。这条路的成本明显高于第 1 条。

3. **触控原生驱动。** 板级 dts 里 `&touchscreen` 也是 `disabled`，VA 硬件用的是
   I2C 上的 Goodix GTX8，当前只有诊断用的 `mrr_gt7382.ko` 轮询模块。Weston 的
   libinput seat 能收到事件就算这一层通了；坐标旋转、DPI、屏幕键盘属于后面的事
   （路线图第 5 节列了 7 步，本轮不越级）。

在上述任一条落地之前，Arch 桌面镜像的正确定位是：**systemd + Wayland 栈的
验证平台**，日常使用仍应回到 Alpine/Xfce（fbdev）或 HarmonyOS。

---

## 8. 复现与校验

```sh
# 构建（非 root，x86_64 宿主 + qemu-aarch64 binfmt）
scripts/build-arch-rootfs.sh desktop

# 校验 rootfs 内的单元与桌面资产
scripts/verify-arch-units.sh <rootfs-tree>
scripts/verify-arch-image.sh <image> --report <report.txt>
```

### 网络与镜像

桌面阶段要下约 1.5 GiB，比 base 阶段大一个量级，因此有两件事必须说清楚：

1. **镜像源**：`ALARM_MIRROR` 默认 TUNA。更换时注意 ALARM 的路径是
   `$mirror/$arch/$repo`，与 Arch 官方 x86_64 的 `$repo/os/$arch` 不同。
2. **代理**：`chroot` 不隔离环境变量，`pacman`/`libcurl` 直接读
   `http_proxy` / `https_proxy` / `all_proxy` / `no_proxy`，所以宿主设了代理就
   自动生效，无需额外配置。

   但要注意 **WSL 的 NAT 模式下 `127.0.0.1:7890` 是够不到的**（那个回环属于
   Windows 主机）。如果代理客户端跑在 Windows 上且开着 TUN/透明代理，WSL 里
   不设任何代理变量反而是正确做法——流量在 Windows 网络栈被接管，`getent hosts`
   会拿到 `198.18.0.0/15` 段的假 IP，这就是"已经在走代理"的直接证据。
   只有代理显式监听在 WSL 可达地址（NAT 下的网关 IP）时，才需要：

   ```sh
   export http_proxy=http://<网关IP>:7890 https_proxy=$http_proxy
   ```

   验证方式：`curl -sS -o /dev/null -w '%{http_code} %{time_total}s\n' \
   https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm/aarch64/core/core.db`，
   实测 12 MiB/s 级别即为正常。

构建脚本对数据库同步和每个包安装都做了 3–4 次重试（`retry`），单次抖动不会
毁掉整轮构建；下载缓存落在 `$ARCH_WORK/root-desktop/var/cache/pacman/pkg`，
重跑时已下载的包不会重复拉取。

`verify-arch-image.sh` 在读到 `/etc/mrr-arch-image` 里 `stage=desktop` 时会额外断言：

- 六个桌面资产存在（`weston.ini`、sddm 配置、profile.d、三个 `mrr-*` 脚本）；
- `/usr/bin/weston`、`/usr/bin/kwin_wayland` 存在；
- `sddm.service` 由 `graphical.target` 拉入，**不**由 `multi-user.target` 拉入；
- `default.target` 指向 `multi-user.target`。

最后两条是防止"打包时不小心把图形设成默认"的回归防线。

---

## 9. 本轮实际产物

`scripts/build-arch-rootfs.sh desktop` 的实际结果：

| 指标 | 值 |
|---|---|
| 包数 | 776（base 为 265） |
| 文件数 | 213 453 |
| 解开后体积 | 6.3 GiB |
| 归档 | `out/arch-v1/arch-desktop-rootfs.tar.gz`，2 501 MB |
| 归档 SHA-256 | `504f27878cc8fccd9aaecc34e055908cb8013a587ac1e8375bd8fbd08a97b120` |

`ARCH_STAGE=desktop scripts/build-arch-image.sh` 生成的镜像：

| 指标 | 值 |
|---|---|
| 文件 | `out/arch-v1/arch-desktop-root.img.gz`，2 495 MB |
| 逻辑尺寸 | 16 GiB（4 194 304 块 × 4096） |
| 宿主占用 | 5.9 GB（稀疏） |
| 占用/空闲块 | 1 641 662 / 2 552 642，inode 211 623 |
| 卷标 / UUID | `ARCHROOT` / `2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60`（与 base 槽位一致） |
| 镜像 SHA-256 | `02bffe66dc30e2c5ed5bc98f0bdeb05e047d031a709a91ea5e994c1baeb80e96` |
| fsck | clean（`e2fsck -fn`，0.3% 非连续） |

离线校验：

- `verify-arch-units.sh`（desktop 树）：10 个单元 OK、4 个 enabled 链接 OK、
  `display-manager.service -> sddm.service` OK、默认目标 `multi-user.target`、
  2 个 mask 单元 OK，`RESULT: PASS`。
- `verify-arch-image.sh`（镜像）：41 项断言全部 PASS，0 FAIL，报告写在
  `out/arch-v1/arch-desktop-root.img.verify.txt`。

产物名带 `-desktop` 是为了不覆盖仓库里已验证的 base 镜像；设备侧安装时由
`install-arch-image.sh` 统一写入 `arch-root.img`。
