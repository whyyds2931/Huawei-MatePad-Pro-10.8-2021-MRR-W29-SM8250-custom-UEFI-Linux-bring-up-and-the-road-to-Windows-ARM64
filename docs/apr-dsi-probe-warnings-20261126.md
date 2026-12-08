# APR 重复服务与 DSI PLL probe 警告：修复方案 — 2026-11-26

内核仍为 mic4-smp2p13 #31（`7.2.0-g9814fb2a88ea-dirty`），本文只记录方案，
**未改代码、未编译、未刷机**。本轮设备 `systemctl --failed` 为 0，音频与
显示均正常，两条都是错误路径上的日志噪音。

## 现象

冷启动 boot（09:45:48 起，同一天串口与 journal 一致）：

```
[4.577608] qcom,apr 17300000.remoteproc:glink-edge.apr_audio_svc.-1.-1: idr_alloc failed: -28
[4.578136] qcom,apr ...: Failed to add apr 3 svc
[4.579101] ... Failed to add apr 4 svc
[4.580101] ... Failed to add apr 7 svc
[4.581049] ... Failed to add apr 8 svc

[8.525296] DSI PLL(0) lock failed, status=0x00000000
[8.526300] PLL(0) lock failed
[8.527218] WARNING: drivers/clk/clk.c:1188 at clk_core_disable+0xa4/0xac, CPU#4: kworker/u32:0/12
[8.527411] WARNING: drivers/clk/clk.c:1047 at clk_core_unprepare+0xe4/0x104
[8.532652] 第二轮 DSI PLL(0) lock failed / PLL(0) lock failed
[8.53x]    dsi0_phy_pll_out_dsiclk already disabled / already unprepared
```

## 根因一：APR 服务重复注册返回 -28

`-28` 是 `ENOSPC`，不是内存不足。上游 `drivers/soc/qcom/apr.c:457`：

```c
ret = idr_alloc(&apr->svcs_idr, svc, svc_id, svc_id + 1, GFP_ATOMIC);
```

这是精确区间分配：`[svc_id, svc_id+1)` 一旦被占用就直接 `-ENOSPC`。

触发点是 `apr_pd_status()`（`apr.c:577`）：每次保护域状态 UP 都会调用
`of_register_apr_devices(apr->dev, svc_path)`（`apr.c:514`），而
`apr_add_device()` 没有“该 svc_id 已注册则跳过”的幂等判断。本机 SLPI 与
ADSP 两个域先后 UP，3/4/7/8 这四个音频服务在第一次注册成功之后，第二次
再进 idr_alloc 就被拒。

影响：无。`device_register` 成功的第一个实例已经在用，后续失败只落在
`apr->svcs_idr` 上并打一行 err。音频路由、四功放与麦克风链路均正常。

## 根因二：probe 阶段点 DSI PLL，速率还是初值

`drivers/gpu/drm/msm/dsi/phy/dsi_phy_10nm.c`：

- `dsi_pll_10nm_vco_prepare()`（:335）先
  `dsi_pll_10nm_vco_set_rate(hw, pll_10nm->vco_current_rate, 0)`，再起 PLL；
- `dsi_pll_10nm_lock_status()`（:280）轮询
  `REG_DSI_10nm_PHY_PLL_COMMON_STATUS_ONE` 的 `BIT(0)`，超时 5000 µs；
- 调用栈是 `dsi_phy_driver_probe+0x2e8`，即 probe 期间就 prepare PLL，
  此时面板模式还没下发，`vco_current_rate` 仍是初值。

`status=0x00000000` 表示状态寄存器一个位都没有置起，属于配置无效而非“锁得
慢”。失败后 `goto error`（:377）只返回 `rc`，没有回滚本函数里已打开的
PLL bias / global clk；clk core 继续按错误路径 `disable/unprepare`，
`enable_count` 为 0 于是触发 `clk.c:1188` 与 `clk.c:1047` 的 WARN，并打印
`dsi0_phy_pll_out_dsiclk already disabled / already unprepared`。

影响：无。真正 mode set 时 PLL 会按 1600×2560 的有效速率重新配置并锁上，
KWin 输出 DSI-1 正常，两轮 DPMS（Off/On）也通过。

## 修复方案

### A. APR 幂等注册（推荐，改动最小）

`apr_add_device()` 在 `idr_alloc` 之前先查重：

```c
idr_preload(GFP_ATOMIC);
spin_lock(&apr->svcs_lock);
if (idr_find(&apr->svcs_idr, svc_id)) {
        spin_unlock(&apr->svcs_lock);
        idr_preload_end();
        /* already registered by an earlier PD-up or apr_probe() */
        return 0;
}
ret = idr_alloc(&apr->svcs_idr, svc, svc_id, svc_id + 1, GFP_ATOMIC);
spin_unlock(&apr->svcs_lock);
idr_preload_end();
```

要点：`idr_find` 与 `idr_alloc` 都必须在同一把 `svcs_lock` 内，否则仍有
竞态；返回 0 而不是 `-ENOSPC`，让上层 `of_register_apr_devices()` 不再打印
`Failed to add apr N svc`。

### B. APR 侧兜底（不改驱动、只降噪）

若不想动 `apr.c`，可在 `of_register_apr_devices()` 的调用处把
`apr_add_device()` 返回 `-ENOSPC` 视为“已存在”并降为 debug 级别。缺点是
掩盖了真正的内存/IDR 耗尽错误，不推荐单独使用。

### C. DSI PLL：probe 不点 PLL，错误路径不碰未使能时钟

两处小改，任选其一即可消掉全部 DSI 警告：

1. `dsi_phy_driver_probe()` 里去掉对 `dsi0_phy_pll_out_*` 的
   `clk_prepare_enable()`，PLL 只在 mode set 的 `dsi_phy_enable()` 路径点；
   若 probe 确实需要探测 PHY，可先读 `REG_DSI_10nm_PHY_PLL_COMMON_STATUS_ONE`
   判断上电状态，而不是起 PLL。
2. 若保留 probe 预点：`vco_current_rate == 0` 时直接返回 `-EINVAL`（或跳过
   lock 检查），并在 `dsi_pll_10nm_vco_prepare()` 的 `error:` 分支
   `dsi_pll_disable_pll_bias()` 回滚，避免 clk core 对未使能时钟
   `disable/unprepare`。

推荐 1，因为它同时消除 WARN 与 `already disabled` 两条副作用日志。

## 验证方法（改完后）

- 启动日志断言：`dmesg | grep -E "idr_alloc failed|Failed to add apr|DSI PLL|PLL\(0\) lock failed|clk_core_(disable|unprepare)"`
  应为空。
- 功能回归：`systemctl --failed` 为 0；`aplay` 与桌面应用出声；
  `kscreen-doctor -o` 输出 DSI-1 1600×2560；DPMS Off/On 一轮，
  `/sys/class/backlight/mrr_rt8555_diag/bl_power` 归一。
- 不要为验证这两条去动 SLPI/ADSP 的重启，也不要 unbind Type-C
  （已知 teardown Oops）。

## 风险与边界

- A/C 都要重编 `Image`，属于中改动；不重编就只能保留现在的日志噪音。
- 本轮镜像构建（rootfs → `mke2fs -d` 镜像 → 写回 userdata）被安全策略按
  “可能格式化、永久丢数据”硬拦截，未执行。需要时按
  `scripts/build-arch-rootfs.sh desktop` → `build-arch-image.sh` →
  `verify-arch-image.sh` 手动跑，产物出来再接手核对。
- 本文两条修复与 powerdevilrc/sleep mask/kscreenlockerrc 的镜像固化是
  两条独立线，互不依赖。

证据：本轮串口 `dmesg`/`journalctl -b -p warning` 输出；代码行号取自
`linux/drivers/soc/qcom/apr.c`、`linux/drivers/gpu/drm/msm/dsi/phy/dsi_phy_10nm.c`。
