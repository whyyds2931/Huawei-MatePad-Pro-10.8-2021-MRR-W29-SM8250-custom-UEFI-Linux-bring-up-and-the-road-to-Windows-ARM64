# 桌面美化 + 常用工具落地（2026-11-26）

设备：MRR-W29 / Arch Linux ARM / Plasma 6.8.3 / KWin 6.8.3 / 1280x800 逻辑分辨率
（DSI-1 1600x2560 原生、Rotation 8、Scale 2）。全程通过 WiFi SSH 操作，未刷机。

## 一、方案选型

网上主流的三套 KDE 美化路线：Catppuccin（柔和粉彩，2026 最热）、WhiteSur（仿 macOS，
要 Kvantum + 一整套图标光标）、以及 Plasma 6.8 自带的 Union/Oxygen 新风格。
选 **Catppuccin Mocha / Mauve**：它是唯一"纯 QML + 配色 + aurorae 装饰"、不依赖
Kvantum 引擎的方案，改动面最小，失败也能一条命令回到 Breeze。

来源：`github.com/catppuccin/kde`（官方 install.sh，支持 Plasma > 5.27）。
设备本身 GitHub 被墙（github.com/raw 都是 000），所以在 WSL 里 clone 再 scp 上去。

## 二、实际落地内容

| 项 | 值 / 路径 |
|---|---|
| 全局主题 Look&Feel | `Catppuccin-Mocha-Mauve`（`~/.local/share/plasma/look-and-feel/`） |
| 配色 | `CatppuccinMochaMauve.colors`（`~/.local/share/color-schemes/`），已写入 `kdeglobals` 的 `[Colors:*]` |
| 窗口装饰 | `CatppuccinMocha-Modern` aurorae（`~/.local/share/aurorae/themes/`） |
| 图标 | `Papirus-Dark`（pacman `papirus-icon-theme`） |
| 光标 | `Bibata-Modern-Ice` v2.0.7（`~/.local/share/icons/`，软链到 `/usr/share/icons/` 供 plasma-apply-cursortheme 识别） |
| 壁纸 | `~/Pictures/catppuccin-mocha.png`（1600x2560，ffmpeg gradients + vignette 生成，Mocha base→crust 渐变） |
| 面板 | 沿用默认底部单面板（Breeze 样式吃 Catppuccin 配色），未改布局 |

应用命令（都需会话环境）：

```
export XDG_RUNTIME_DIR=/run/user/1001 WAYLAND_DISPLAY=wayland-1
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus
sh ./install.sh -q -n 1 4 1 auto     # Mocha / Mauve / 装饰样式1 / 无光标 / 自动应用
plasma-apply-colorscheme CatppuccinMochaMauve
plasma-apply-cursortheme Bibata-Modern-Ice
plasma-apply-wallpaperimage ~/Pictures/catppuccin-mocha.png
```

## 三、装的常用工具（pacman，共 30 个包，全部新增、无升级）

`papirus-icon-theme firefox mpv gwenview ark git fastfetch btop ripgrep fd unzip zip
jq ncdu tree ffmpegthumbs`（连同依赖共 34 个包，磁盘 9.0G → 9.8G，余 5.7G）

原有：konsole、dolphin、spectacle、htop、fcitx5 + fcitx5-rime（中文输入已具备）、
noto-fonts-cjk（中文 80 个字体族）。firefox 160.0.1、mpv 0.42、fastfetch 2.71 均已在
设备上验证可执行。

## 四、两个必须知道的坑

1. **SSH 里直接起 GUI 程序会显示成浅色**。因为 sshd 环境没有
   `XDG_CURRENT_DESKTOP=KDE` / `KDE_FULL_SESSION` / `QT_QPA_PLATFORMTHEME=kde`，
   Qt 会退回默认浅色调色板。桌面里点开的程序是正常的深色。
   验证时要补齐这三个变量（见上条命令块）。
2. **光标主题要重新登录一次才完全生效**（KWin 只对新建 surface 生效），
   另外 `plasma-apply-cursortheme` 只在 `/usr/share/icons` 里枚举，用户目录主题
   必须先软链过去。

## 五、回退

配置备份在 `/home/mrr/kde-backup-20261126/`（kdeglobals、kwinrc、
plasma-org.kde.plasma.desktop-appletsrc、kscreenlockerrc）。一键回 Breeze：

```
cp /home/mrr/kde-backup-20261126/kdeglobals ~/.config/
plasma-apply-lookandfeel -a org.kde.breezedark.desktop
```

## 六、未固化 / 风险

- 主题资源都在 `~/.local/share`，**不进镜像**；重刷 rootfs 会丢，需重跑本记录第二节。
- 待升级包原为 25 个，2026-11-26 14:08 选择性升了 23 个，**保留 mesa 26.3.1 与
  kwin 6.8.3-2 故意没升**（GPU/KWin 是调过的，见第七节）。
- 根账号 SSH 仍被拒（`PermitRootLogin prohibit-password` 但 root 登录不了），
  日常走 `mrr` + `echo mrr | sudo -S`；已给 root/mrr 都装了公钥。
- 面板高度、图标大小未动（触屏可点，但偏小），要调需改 appletsrc，属后续可选项。

## 七、选择性升级（2026-11-26 14:08）

先做风险评估（`pacman -Su --print` 模拟事务：25 个包，无新增依赖、无卸载、
无 glibc/systemd/qt6 核心库；`linux-firmware` 不在其中）。结论是风险集中在 mesa 一个包：
Freedreno + 自制 DSI 面板 + RT8555 背光这条链跨小版本升级可能回到黑屏 / KWin `no outputs`，
且 `/var/cache/pacman/pkg` 里没有旧包（无法 `pacman -U` 一键降级），根盘是 loop 挂载的
`/mrr-linux/arch-root.img`、运行态不可见（做不了就地镜像快照）。故跳过 mesa 与 kwin。

实升 23 个（`pacman -S --needed --noconfirm`，全部成功、无冲突）：

```
at-spi2-core 2.62.2  ca-certificates-mozilla 3.134  cryptsetup 2.8.9
ffmpeg 2:9.1        freerdp 2:3.33.1            glycin 2.2.6
gnutls 3.8.14       gpgme 2.3.1                 harfbuzz 15.2.0
hwloc 2.16.0        kimageformats 6.32.0        kmod 34.4
libjxl 0.13.0       libseccomp 2.6.2            libvips 8.18.7
libxslt 1.1.45      nspr 4.41                   nss 3.134
openexr 3.5.5       sndio 1.11.0                zxing-cpp 3.2.0
plasma5support 6.8.3-2  pacman-mirrorlist 20261124
```

升级前记录：`/home/mrr/pkglist-before-20261126.txt`（812 条）。
`pacman-key --populate archlinuxarm` 已重新填充信任库（keyring 仍 20240419，其余包签名均通过）。
`mkinitcpio` 钩子跑过但 `/etc/mkinitcpio.d` 无 preset、`/boot` 为空 —— **未生成/覆盖任何
initramfs**，对自制内核无影响。`uname -r` 仍 `7.2.0-g9814fb2a88ea-dirty`。
`ffmpeg 9.1` 仍带 `h264_v4l2m2m` 编解码器（venus 硬解路径不受影响）。
`/etc/pacman.d/mirrorlist.pacnew` 已生成（未合并，现网仍用 TUNA）。
剩余待升级：`kwin 6.8.3-1→6.8.3-2`、`mesa 1:26.2.7-1→1:26.3.1-3`。

