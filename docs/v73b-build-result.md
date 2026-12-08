# v73b 构建与打包结果：恢复 MRR-Kona Machine Driver

日期：2026-11-16 23:01
上游审计：`docs/v73b-preflight-audit.md`
状态：**已构建、已打包，未刷机**（设备当前在 v73a shell）
证据标签：【源码】【构建】【设备】【推测】

---

## 0. 一句话

审计报告预测的三处坑全部避开了：composite 只写 `mrr-kona.o`（没有 `multiple definition`）、`HELLO_SHOTS=0` 配了真正的守卫（反汇编证明 `probe` 不再入队）、`CONFIG_SND_SOC_MRR_KONA=y` 在 `olddefconfig` 后断言通过。构建 1 分 15 秒（增量），产物 `out/candidate-v73b-mrr-kona/` + `out/dualboot-mrr-w29-v73b/`。

---

## 1. 实际改动（与审计 §9 逐字一致）

| # | 文件 | 动作 | 证据 |
|---|---|---|---|
| 1 | `sound/soc/qcom/mrr-kona.c` | 新增，319 行 / 9654 B | 【源码】sha256 `a9b7d02a…3e68`，脚本内断言 |
| 2 | `sound/soc/qcom/Kconfig` | `+config SND_SOC_MRR_KONA`（含空行共 11 行），插在 `SND_SOC_SC7280` 块之后、`SND_SOC_X1E80100` 之前 | 【源码】`v73b-source.diff` |
| 3 | `sound/soc/qcom/Makefile` | `+snd-soc-mrr-kona-y := mrr-kona.o`（第 29 行）、`+obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o`（第 44 行） | 【源码】同上 |
| 4 | `net/qrtr/smd.c` | `QRTR_DIAG_HELLO_SHOTS 1→0` + `probe` 内 5 行注释 + `if (QRTR_DIAG_HELLO_SHOTS)` 守卫 | 【源码】同上 |
| 5 | `kernel.config` | `+CONFIG_SND_SOC_MRR_KONA=y` | 【构建】`kernel.config.diff` 只有这一行 |

**没有** `common.o`/`sdw.o` 进 composite。这是与历史 `apply-mrr-kona-driver.py` 唯一的有意偏离，理由见审计 §3.4——`=y` 下它们已在 `snd-soc-qcom-common.o` 里，重复写必然链接失败。

`of_match_table` 的 5 条重复 compatible 按推荐保留原样，未裁。

---

## 2. 构建断言（全部通过）

| 断言 | 结果 |
|---|---|
| `mrr-kona.c` 校验和 | 【构建】`a9b7d02a…3e68` ✅ |
| `snd-soc-mrr-kona-y` 精确等于 `mrr-kona.o`，且不含 `common.o`/`sdw.o` | ✅ |
| `SND_SOC_MRR_KONA` 在 Kconfig 中恰好 1 次 | ✅ |
| `olddefconfig` 后 `CONFIG_SND_SOC_MRR_KONA=y` 且非 `=m` | ✅ |
| 10 个依赖全部 `=y`（COMMON/SDW/QDSP6/APR/SOUNDWIRE/WCD938X/OFFLOAD_UTILS/LPI×2） | ✅ |
| `System.map` 含 `mrr_kona_platform_probe`（`t`）、`snd_mrr_kona_dt_match`、`snd_mrr_kona_driver` | ✅ |
| `qcom_snd_parse_of` 在 `System.map` 中**恰好 1 次** | ✅ 无重复定义 |
| 未产出 `*mrr-kona*.ko` | ✅ |
| 编译无 warning | 【构建】`build.log` 1.2 KB，无 `warning:` |

### 2.1 配置 delta

相对 v73a（即本次唯一功能变量）：

```
+CONFIG_SND_SOC_MRR_KONA=y
```

相对 stable-v1（说明本轮把历史漂移也一并修回来了）：

```
-CONFIG_PINCTRL_LPASS_LPI=m            <- v73a 已改
+CONFIG_PINCTRL_LPASS_LPI=y
-CONFIG_PINCTRL_SM8250_LPASS_LPI=m     <- v73a 已改
+CONFIG_PINCTRL_SM8250_LPASS_LPI=y
```

`stable-v1` 原本就带 `CONFIG_SND_SOC_MRR_KONA=y`，所以 `vs-stable` 里看不到它——这反过来印证了审计 §3.1 的判断：这行是 v70 之后被 `olddefconfig` 丢弃的，本轮只是恢复。

### 2.2 HELLO 守卫的二进制级证据【构建】

审计说"`SHOTS=0` 本身不会停发"，所以只看源码不够。反汇编 `~/matepad-linux-build/net/qrtr/smd.o`：

```
<qcom_smd_qrtr_probe>:
  1e8: bl devm_kmalloc
  20c: bl qrtr_endpoint_register
  254: bl timer_init_key          <- INIT_DELAYED_WORK() 的展开
```

**没有 `queue_delayed_work_on` / `schedule_delayed_work` 任何重定位。** 守卫在编译期把整块消除，`probe` 永远不入队。

同时 `qcom_smd_qrtr_hello_work` 函数体仍在（`INIT_DELAYED_WORK` 取了地址），内部 `bl qrtr_endpoint_send_hello` 也还在——符合"保留可观测结构、只关入口"的设计，但无任何路径会执行它。

预期效果：v73a 的 1 条 `qrtr: HELLO`、4 条 `idr_alloc failed: -28`、以及第二次 `Adding APR/GPR dev`×4 全部消失。

---

## 3. 产物

### 3.1 内核 `out/candidate-v73b-mrr-kona/`

| 文件 | 大小 | sha256 |
|---|---|---|
| `Image-mrr-w29` | 55,087,616 | `c93edb53af833acb…5f7d7295` |
| `Image-mrr-w29.gz` | 16,663,789 | `87994c5e4e7fe2e14…4d709225` |
| `…capture-v71-pd.dtb` | 133,752 | `8abdbd8fad52367f…d6784906`（与 v73a 相同） |
| `kernel.config` / `.diff` / `.vs-stable.diff` | — | 见 §2.1 |
| `v73b-source.diff` | 5,565 | 四处改动的完整 diff + 副本行数/校验和 |

### 3.2 recovery FIT `out/dualboot-mrr-w29-v73b/`

| 文件 | 大小 | sha256 |
|---|---|---|
| `recovery-mrr-w29.img` | 100,663,296 | `4a92cc2662c56768…c27749e9` |
| `recovery_vbmeta-mrr-w29-unlocked.img` | 1,048,576 | `fa71290ab285fb16…18540d58`（与 v73a/v72b 同一份） |

FIT：offset `0x2000000`，size 36,004,768 B；kernel load/entry `0xa0000000`；ramdisk `0xc0000000`；fdt `0x96000000`；ramdisk/dtb 与 v73a 逐字节相同。

`mkimage -l` 校验的三个 hash 与 `DUALBOOT-MANIFEST.txt` 一致。

### 3.3 端到端校验【构建】

```
dd 出 recovery offset 32 MiB 起的 36,004,768 B -> cmp 与 linux.fit 完全一致
dumpimage 抽 kernel -> gzip -dc -> cmp 与 Image-mrr-w29 逐字节相同
                    -> sha256 c93edb53… 等于 MANIFEST 记录
```

即：写进 recovery 分区的那颗内核，就是这次编出来的那颗。

---

## 4. 刷机（已就绪，未执行）

```powershell
# 设备进 fastboot 后
powershell -ExecutionPolicy Bypass -File H:\matepad-linux\scripts\flash-dualboot-recovery-v73b.ps1 -ConfirmFlash
```

脚本自带三重前置检查：产物 sha256 对比 `DUALBOOT-SHA256SUMS`、序列号 `UDT6R21714000933` 必须在 fastboot 列表里、缺文件直接中止。只写 `recovery` 与 `recovery_vbmeta`，不碰 boot/patch/userdata。

不加 `-ConfirmFlash` 为 dry run。

---

## 5. 验收判据（分层，别把后层当前提）

| 层 | 判据 | 命令 |
|---|---|---|
| L0 | 进 shell，无 RCU stall | `uname -r; uptime` |
| L1 | `MRR Kona machine: four-slot TDM at 6144000 Hz` | `dmesg \| grep -i "MRR Kona"` |
| L2 | 卡出现 | `cat /proc/asound/cards` |
| L3 | `debugfs/asoc/<card>/` 有 4 条 pcm | `ls /sys/kernel/debug/asoc/*/` |
| L4 | `WCD Capture` 绑定 `wcd938x-sdw-tx`/`SDW Pin0`/`tx_macro_tx1` | `cat /sys/kernel/debug/asoc/<card>/dais` |

干净度三项：`qrtr: HELLO` → 0、`idr_alloc failed` → 0、`Adding APR/GPR dev` → 4。

**目标只是"卡存在"，不是"出声"。** 若注册失败，先看错误串归属：

| 错误串 | 归属 | 处置 |
|---|---|---|
| `mbhc initialization failed` / `Failed to request … WD interrupt` / `wait for init timeout` | wcd938x | 【推测】首次执行 `wcd938x_soc_codec_probe`，属 codec 问题，**不要改 machine driver** |
| `Failed to set jack: %d` | `common.c:225` + `wcd_mbhc_start` | 同上 |
| `pinctrl` 相关 | `sound` 节点 `pinctrl-0` | 审计 §5.4，与 machine driver 无关 |
| `codec dai not found` / `error getting cpu dai name` | `qcom_snd_parse_of()` | 这才是 machine driver 侧，回看审计 §5 |

---

## 6. 回滚

| 目标 | 目录 | recovery sha256 |
|---|---|---|
| v73a（上一版） | `out/dualboot-mrr-w29-v73a/` | `dec81d35…119f` |
| v72b | `out/dualboot-mrr-w29-v72b/` | `9656e857…3560` |
| v61（稳定基线） | `out/dualboot-mrr-w29-v61/` | `8f90b669…1eb0` |

三者 vbmeta 同为 `fa71290a…0d58`，回滚只需刷 recovery 一个分区。

源码树回滚：

```sh
git -C ~/matepad-linux-kernel checkout -- sound/soc/qcom/Kconfig sound/soc/qcom/Makefile net/qrtr/smd.c
rm -f ~/matepad-linux-kernel/sound/soc/qcom/mrr-kona.c
```

`~/matepad-linux-build/sound/soc/qcom/` 下 v69 模块时代的 `snd-soc-mrr-kona.{ko,o,mod,mod.c,mod.o}` 已由构建脚本删除（它们会让"未产生 .ko"的断言失效）。源码树内 `sound/soc/qcom/mrr-kona.o`（36296 B，v38 残留）未动，不参与 `O=` 构建。

---

## 7. 脚本

| 脚本 | 作用 |
|---|---|
| `scripts/build-candidate-v73b-mrr-kona.sh` | 装驱动、改 Kconfig/Makefile/smd.c、config 断言、编译、链接断言、产出候选目录 |
| `scripts/build-dualboot-recovery-v73b.sh` | 打 FIT + recovery + vbmeta、内嵌 FIT 回读校验、清单 |
| `scripts/flash-dualboot-recovery-v73b.ps1` | 刷机（默认 dry run，需 `-ConfirmFlash`） |

`scripts/apply-mrr-kona-driver.py` **未使用也未修改**——它的 Makefile 写法是 `=m` 时代的，`=y` 下必须不同。
