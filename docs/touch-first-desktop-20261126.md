# 触屏优先桌面改造（2026-11-26）

## 0. 基线（改前实测，不是假设）

| 项 | 值 | 来源 |
|---|---|---|
| 物理分辨率 | 1600×2560 | `kscreen-doctor -o` |
| 逻辑分辨率 | **800×1280** | 同上，Geometry |
| 缩放 | **2.0**（1 dp = 2 px） | 同上，Scale |
| 旋转 | 1（当前竖屏） | 同上，Rotation |
| 面板 | 只有 1 个，位于**底部**，高 46 dp，非浮动 | `plasmashellrc` 无 thickness 键 |
| 面板内容 | kickoff / pager / icontasks / marginsseparator / systemtray / digitalclock / showdesktop，共 7 个 | 脚本 API `widgetIds` |
| 缩放比例来源 | Plasma 自身 scale=2，`[Xwayland] Scale=2` | `kwinrc` |
| 窗口装饰 | Breeze，`BorderSizeAuto=false` 且无 `BorderSize` → 默认最小 | `kwinrc` |
| 壁纸 | `catppuccin-mocha.png`，实际接近全黑 | 截图采样均值 ≈ (0,0,0) |
| 输入法 | fcitx5 在跑，但 `profile` 里只有 `keyboard-us`，无 rime | `~/.config/fcitx5/profile` |
| 会话 IM 变量 | `QT_IM_MODULE` 等**全为空** | `/proc/<plasmashell>/environ` |
| Panel Colorizer | **未安装**；仓库里也没有该包 | `pacman -Q` / `pacman -Ss colorizer` |
| 编译工具链 | gcc / cmake / make 全部 **MISSING** | 设备实测 |

> 结论：所有尺寸按 **dp = 物理像素 ÷ 2** 换算。800 dp 宽、1280 dp 高的竖屏，
> 60 dp 的 Dock 占 4.7% 高度，56 dp 的顶栏占 4.4%。

## 1. 改造后的结构

```
┌──────────────────────────────────────────┐
│ [      弹性空白      ] [托盘] [时钟 5:32] │  Panel 2 · 顶部 · 56 dp · 浮动 · 半透明
├──────────────────────────────────────────┤
│                                          │
│              桌面 / 窗口                  │  桌面 Containment 24（GPU 温度组件保留）
│                                          │
│                                          │
│        ┌────────────────────┐            │
│        │ ⠿  ▣  ▤  ⚙        │            │  Panel 29 · 底部 Dock · 64 dp · 浮动 · 常显
└────────┴────────────────────┴────────────┘
```

| 面板 | containment | 内容 | 高度 | 行为 |
|---|---|---|---|---|
| 状态栏 | 2 | panelspacer + systemtray + digitalclock（`AppletOrder=28;7;22`） | 56 dp | `floating=1`、`panelOpacity=2`（半透明）、`panelVisibility=3`（最大化窗口可覆盖） |
| Dock | 29（新建） | kickoff + icontasks（`AppletOrder=30;31`） | 64 dp | `floating=1`、`panelLengthMode=1`（贴合内容并居中）、`panelOpacity=2`、`panelVisibility=0`（常显） |

Dock 的固定应用沿用原来的三个：`systemsettings` / `org.kde.discover` / `preferred://filemanager`。

**原来的 7 合 1 混合面板被拆开**：pager、marginsseparator、showdesktop 删除（触屏上分别是
虚拟桌面切换、固定间距、显示桌面，前两个对平板无意义，第三个与 Dock 语义冲突）。

## 2. 面板几何键实际在哪

Plasma 6 把面板**视图**属性放在 `~/.config/plasmashellrc`，不在 appletsrc：

```ini
[PlasmaViews][Panel 2]
floating=1
panelOpacity=2          ; 1=不透明 2=半透明 3=自适应
panelVisibility=3       ; 0=常显 1=自动隐藏 2=窗口可覆盖 3=窗口压到下面
[PlasmaViews][Panel 2][Defaults]
thickness=56
```

这是本轮踩到的第一个坑：只改 `plasma-org.kde.plasma.desktop-appletsrc` 里的 `location` 不会
改变面板视图，必须同时有 `plasmashellrc` 的高度/浮动/透明度，并且要**重启 plasmashell**
才会重建视图。

## 3. 本轮踩到的第二个坑：改完屏幕不刷新

重启 plasmashell 后，配置已经正确，但屏幕上仍然显示旧面板（旧时钟 5:04 还在，新时钟 5:23
同时存在）——旧面板的像素没有被清掉。

用 `kscreen-doctor --dpms off` + `--dpms on` 强制一次全屏重绘就干净了。之后所有截图验证
都走这个流程：

```bash
kscreen-doctor --dpms off; sleep 2; kscreen-doctor --dpms on; sleep 3
spectacle -b -n -f -o /tmp/shot.png
```

**这意味着以后每次改面板布局都必须强制重绘**，否则看到的是残影，容易误判成"没生效"。

## 4. 做了什么

| 项 | 改法 | 结果 |
|---|---|---|
| 顶部悬浮状态栏 | 复用原面板，`location=top`、56 dp、浮动、半透明 | 托盘 + 时钟靠右，见 `shots/wall-applied.png` |
| 底部 Dock | 脚本新建 `Panel("org.kde.panel")`，kickoff + icontasks | 4 个图标，圆角浮动，约 48 dp |
| 窗口装饰 | `kwinrc [org.kde.kdecoration2] BorderSize=4`、`BorderSizeAuto=false` | KWin 运行时报告 `borderSize: 3`（Large）；完整档位需会话重启 |
| 壁纸 | `scripts/make-wallpaper.py` 程序化生成（Catppuccin Mocha + 柔光） | `~/Pictures/catppuccin-touch.png` 1600×2560 |
| 输入法组 | fcitx5 `profile` 加入 `rime` | 备份在 `profile.bak` |
| Wayland IM 环境 | 新增 `~/.config/plasma-workspace/env/im.sh` | 下次登录生效 |

壁纸用程序生成而不是下载，是为了让 48 dp 以上的半透明面板背后有颜色变化，模糊才有层次；
原来的近黑壁纸让所有半透明看起来都一样黑。

## 5. 触控规格对照（对应用户 16.1）

| 规格要求 | 当前值 | 状态 |
|---|---|---|
| 普通交互热区 ≥ 48×48 dp | Dock 图标 ≈48 dp；托盘热区 = 面板高 56 dp | ✅ |
| 主要按钮 52–60 dp | Dock 高 64 dp，图标自适应 | ✅ |
| Dock 图标 44–52 dp | ≈48 dp | ✅ |
| 顶部面板高 48–56 dp | 56 dp | ✅ |
| 窗口控制按钮 ≥ 44×44 dp | `borderSize=3`（Large）时约 36–40 dp | ⚠️ 差一档，需会话重启把 4 档吃进去 |
| 控制中心开关 56–64 dp | Plasma 原生托盘弹窗，未改动 | ❌ 未调 |
| 避免密集菜单/狭窄滚动条 | 未处理（Dolphin 侧栏、系统设置列表仍偏小） | ❌ 未处理 |

## 6. 明确没做到的（不要当成完成）

1. **Panel Colorizer 没有安装**。设备 `pacman` 仓库里没有该包，也没有 gcc/cmake/make，
   无法本地编译 AUR 包（`plasma6-applets-panel-colorizer`，依赖 libplasma + layer-shell-qt）。
   当前的"玻璃感"只来自 Plasma 原生的 浮动 + 半透明 + KWin 模糊，不是完整的
   Panel Colorizer 预设。安装路径见 §7。
2. **触屏手势没有实现**。KWin 6.8 的三指/四指手势是**触控板**输入（libinput gesture events），
   触摸屏只有单指事件流，KWin 不把多指触摸映射成手势。三指上滑呼出总览在触屏上
   **不存在**，需要另写 KWin 脚本或第三方工具，本轮没有做。边缘滑动同理。
3. **没有做真机触控验收**。本轮所有结论来自配置读取 + 截图，没有一次手指点击。
   用户当时不在设备旁。
4. **虚拟键盘未验证**。`kwinrc [Wayland] InputMethod=org.kde.plasma.keyboard.desktop`、
   `VirtualKeyboardEnabled=true` 已配置，`plasma-keyboard 6.8.3` 已安装，但没有实际
   弹出/输入测试。
5. **Dock 目前是常显，不是自动隐藏**。原因是触屏上"边缘唤出"未经真机验证，
   常显更安全（P0 可靠性优先）。一条命令可切换，见 §7。
6. **Dock 没有做到真正悬浮留边**：截图显示它仍然贴着屏幕底边（圆角只在顶部）。
   脚本创建的面板没有拿到 floating 的四周内缩，未进一步排查。

## 7. 常用命令

```bash
# 切 Dock 自动隐藏 / 常显（改完必须重启 plasmashell + 强制重绘）
U='su -s /bin/sh mrr -c'
E='export XDG_RUNTIME_DIR=/run/user/1001; export WAYLAND_DISPLAY=wayland-1; export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus'
sed -i 's/panelVisibility=0/panelVisibility=1/' /home/mrr/.config/plasmashellrc   # 1=自动隐藏
su -s /bin/sh mrr -c "$E kquitapp6 plasmashell"; sleep 2
su -s /bin/sh mrr -c "$E setsid plasmashell --no-respawn >/tmp/pls.log 2>&1 &"
su -s /bin/sh mrr -c "$E kscreen-doctor --dpms off"; sleep 2
su -s /bin/sh mrr -c "$E kscreen-doctor --dpms on"

# 装 Panel Colorizer（需要先有编译环境，约 300 MB）
pacman -S --needed base-devel extra-cmake-modules layer-shell-qt python-dbus
git clone https://github.com/luisbocanegra/plasma-panel-colorizer && cd plasma-panel-colorizer && ./install.sh
# 装好后：面板右键 → 添加组件 → Panel Colorizer → 组件设置里选预设（Floating / Glass）

# 回滚整个面板布局
cp /home/mrr/.config/plasma-org.kde.plasma.desktop-appletsrc.bak-touch1 \
   /home/mrr/.config/plasma-org.kde.plasma.desktop-appletsrc
# 然后重启 plasmashell + 强制重绘（同上）
```

## 7.5 Panel Colorizer 落地（16.1 视觉语言：Glassmorphism）

原记录写「Panel Colorizer 无法安装（设备缺 gcc/cmake）」是**错的**。它是一个**纯 QML 的 Plasma applet**，`.plasmoid` 就是 zip，`kpackagetool6` 直接装，根本不需要编译器。缺编译器只影响它可选的 C++ 插件。

### 7.5.1 安装（纯 QML 部分）

```
宿主下载 → HTTP 8123 分发 → 设备：
  kpackagetool6 -t Plasma/Applet -i /tmp/pc.plasmoid
  # → ~/.local/share/plasma/plasmoids/luisbocanegra.panel.colorizer/
```

- 版本 v8.2.0（2026-11-25 发布），1 130 088 B，sha256 `631ede40…`
- 仓库：https://github.com/luisbocanegra/plasma-panel-colorizer （GPL-3.0，1.2k stars）
- `X-Plasma-API-Minimum-Version = 6.0`，设备 Plasma 6.8.3 满足
- QML 依赖全部已存在：`qt6-5compat`（Qt5Compat.GraphicalEffects）、`plasma5support`、`KF6 6.32`

装完 `addWidget("luisbocanegra.panel.colorizer")` 到两个面板，得到 widget id **32**（顶部栏）、**33**（Dock）。

### 7.5.2 C++ 插件（自定义模糊的前提）

`QML Plugin org.kde.plasma.panelcolorizer not found. Custom blur background will not work.` —— 这条日志说明只装 plasmoid 不够，模糊需要插件。

依赖安装（设备上）：`pacman -S --needed gcc cmake make extra-cmake-modules python-dbus python-gobject`
**试算确认全部 11 个包均为新增、无任何已装包被升级**，因此不构成 Arch 的部分升级风险。

```
cmake -B build -S . -DBUILD_PLUGIN=ON -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release
cmake --build build -j4 && cmake --install build
# → /usr/lib/qt6/qml/org/kde/plasma/panelcolorizer/libpanelcolorizerplugin.so
```

成功日志：`QML Plugin org.kde.plasma.panelcolorizer loaded`（每个实例一条，共 2 条）。

该插件的作用：把 PC 的圆角矩形转成 `QRegion` 通过 `panelElement.panelMask` 交给 PanelView，让**窗口形状和模糊区域都跟随圆角**。

### 7.5.3 关键坑：关掉原生背景会顺带杀掉模糊

这是整件事里唯一反直觉的地方，实测踩实：

```js
// utils.js
containmentItem.Plasmoid.backgroundHints = !nativePanelBackgroundEnabled
```

`nativePanel.background.enabled = false` → `backgroundHints = NoBackground` → PanelView 认为面板没有背景 → **不再向 KWin 请求模糊**。

表现：圆角、边框、阴影都对，唯独面板后面是「清晰透出来的内容」，不是磨砂。用棋盘格壁纸一眼可辨。

正确组合（来自上游 `presets/Translucent/settings.json`）：

| 键 | 值 | 原因 |
|---|---|---|
| `nativePanel.background.enabled` | **true** | 保住 blur 通道 |
| `nativePanel.background.opacity` | **0** | 但它自己什么都不画 |
| `nativePanel.background.shadow` | false | 阴影交给 PC |
| `panel.normal.backgroundColor.alpha` | 0.16（顶）/ 0.20（Dock） | 极薄色层 |
| `panel.normal.backgroundColor.sourceType` | **0** = Custom | 1 = System，会用调色板而不是 catppuccin 色 |
| `panel.normal.blurBehind` | true | |
| `panel.normal.radius` | 18 / 26 | |
| `panel.normal.border` | 1px, `#cba6f7` @0.30 | 玻璃边缘高光 |
| `panel.normal.shadow.background` | size 18, y+5, 黑 @0.50 | |
| `nativePanel.screenEdgeMargin` | 6 / 8 | 真正离开屏幕边缘 |

诊断顺序（下次可直接复用）：KRunner 搜索框区域是否模糊 → 验 KWin 整体 blur 是否工作；棋盘格壁纸 → 验面板自身是否模糊。

实测：KRunner 背后棋盘格糊成均匀灰 = **KWin blur 正常**（OpenGL ES / freedreno FD650 / Mesa 26.2.7），因此问题一定在面板侧。

### 7.5.4 幂等脚本

`pcz-apply.py`（在 `.scratch/plasma/`）：直接改 `appletsrc` 里 widget 32/33 的单行 `globalSettings` JSON，首次运行自动备份为 `.bak-pcz`。改完必须重启 plasmashell，再 `kscreen-doctor --dpms off/on` 强制重绘。

### 7.5.5 未持久化风险

| 项 | 位置 | 整镜像重建后 |
|---|---|---|
| plasmoid | `~/.local/share/plasma/plasmoids/` | **丢** |
| C++ 插件 | `/usr/lib/qt6/qml/org/kde/plasma/panelcolorizer/` | **丢** |
| 面板配置 | `~/.config/plasma-org.kde.plasma.desktop-appletsrc` | 取决于是否重铺 /etc、/home |
| GPU blurStrength | `~/.config/kwinrc [Effect-Blur]` 12 / 2 | **丢** |

要进镜像需要：`build-arch-rootfs` 里补 pacman 依赖 + 编译插件 + 拷贝 plasmoid。源码 tarball 已存 `.scratch/pcz/src-v8.2.0.tar.gz`（4.2 MB），不必联网。

## 8. 证据文件

| 文件 | 内容 |
|---|---|
| `.scratch/shots/shot.png` | 改造前的原始桌面 |
| `.scratch/shots/layout-v1.png` | 顶部状态栏 + 内容靠右成立 |
| `.scratch/shots/dock-visible.png` | Dock 常显，4 图标 |
| `.scratch/shots/dock-zoom.png` | Dock 放大：圆角、图标尺寸 |
| `.scratch/shots/wall-applied.png` | 新壁纸 + 最终布局 |
| `.scratch/shots/checker-test.png` | 棋盘格壁纸下的「无模糊」证据（改造前） |
| `.scratch/shots/pcz-glass3.png` | 同一张棋盘格，修正后棋盘格被糊成均匀灰 |
| `.scratch/shots/krunner-blur.png` | KRunner 对照：证明 KWin blur 本身正常 |
| `.scratch/shots/final.png` | 最终玻璃面板（深色壁纸） |
| `.scratch/plasma/pcz-apply.py` | 玻璃拟态幂等配置脚本 |
| `.scratch/pcz/` | v8.2.0 的 `.plasmoid` + 源码 tarball + 解包目录 |
| `.scratch/plasma/*.js` | 全部布局脚本（pass1/pass2/pass3/state/probe） |
| `.scratch/shot_server.py` | 截图回传端点（串口 115200 传图不现实，走 WiFi PUT） |
| `scripts/make-wallpaper.py` | 壁纸生成器 |

## 9. 真机触控验收清单（16.10，全部未测）

改完后请按顺序逐项打勾，任何一项失败都记录现象：

- [ ] 手指点击顶部托盘图标，弹出菜单尺寸是否够大
- [ ] 手指点击时钟，弹出日历
- [ ] 连续点击 Dock 4 个图标，能否启动/切换窗口
- [ ] Dock 上的运行中应用是否有可辨识的指示
- [ ] 手指拖窗口标题栏移动
- [ ] 手指拖窗口边缘改尺寸
- [ ] 点击最大化/关闭按钮（40 dp 是否够用）
- [ ] 左右分屏（拖到屏幕边缘自动吸附）
- [ ] 呼出窗口总览（触屏可用方式待定）
- [ ] 打开系统托盘展开的"控制中心"，拨动亮度/音量滑块
- [ ] 文本框聚焦时虚拟键盘是否自动弹出
- [ ] 虚拟键盘弹出后是否遮挡输入框
- [ ] 用虚拟键盘输入中文（需 rime 已启用）
- [ ] 竖屏 ↔ 横屏切换后，顶栏/Dock/窗口位置是否正确
- [ ] 全屏播放视频时顶栏是否让位
- [ ] 休眠唤醒后触摸是否正常
