# 去 AVB：本机的实际状态与现成产物

> 结论先行：**这台机器不需要"去"**。顶层 `vbmeta` 早就是 `Flags=2`（校验关闭）、
> `Algorithm=NONE`（无签名）、零描述符。带签名的只有 5 个子 vbmeta，
> 而 OpenHarmony/Android 侧的 libavb 只要看到顶层 `VERIFICATION_DISABLED` 就整链跳过校验。
> 下面这些产物是**保险**，不是必需品。

## 1. 设备当前状态（avbtool 1.4.0 权威解析，源为 2026-11-26 设备实读备份）

| 分区 | Algorithm | Flags | 描述符 | 含义 |
|---|---|---|---|---|
| `vbmeta` | NONE | **2** | 无 | 顶层：校验已关、无签名 |
| `recovery_vbmeta` | NONE | **2** | 无 | 同上（我们自己造的） |
| `vbmeta_system` | SHA256_RSA2048 | 0 | hashtree 3,525,328,896 B | 有签名、校验开着 |
| `vbmeta_vendor` | SHA256_RSA2048 | 0 | hashtree 947,318,784 B | 同上 |
| `vbmeta_odm` | SHA256_RSA2048 | 0 | hashtree 635,641,856 B | 同上 |
| `vbmeta_cust` | SHA256_RSA2048 | 0 | hashtree 90,726,400 B | 同上 |
| `vbmeta_hw_product` | SHA256_RSA2048 | 0 | hashtree 2,369,454,080 B | 同上 |

关键点：`Flags` 的 bit1（值 2）= `VERIFICATION_DISABLED`，按 libavb 规范
**只对顶层 vbmeta 生效，且对整条链生效**。所以 5 个带签名的子 vbmeta 实际上
从来没有被校验过。

另外，我们自己编的那版 U-Boot：

```
CONFIG_LIBAVB is not set
```

即 Linux 启动路径**一行 AVB 代码都没有**。它只按 FIT 描述加载 kernel/ramdisk/dtb。

## 2. 如果需要彻底关（刷回原厂引导 / 起 Android 用）

不用私钥。做法是把每个 vbmeta 重建成 `Algorithm=NONE` + `Flags=3`
（bit0 `HASHTREE_DISABLED` + bit1 `VERIFICATION_DISABLED`），
**描述符原样保留**（`--include_descriptors_from_image`），结构仍然合法。

生成命令（已执行，产物在 `out/avb-disabled/`）：

```bash
AVB=out/research/linux-on-arm-matepad11/tools/vendor/avbtool/avbtool.py

# 有描述符的 5 个
python3 $AVB make_vbmeta_image --flags 3 --padding_size 1048576 \
    --include_descriptors_from_image out/_tmp/vbmeta/vbmeta_system.img \
    --output out/avb-disabled/vbmeta_system.img

# 无描述符的 2 个
python3 $AVB make_vbmeta_image --flags 3 --padding_size 1048576 \
    --output out/avb-disabled/vbmeta.img
```

校验：

```bash
python3 $AVB info_image --image out/avb-disabled/vbmeta_system.img
# Algorithm: NONE   Flags: 3   Descriptors: 与原镜像条数一致
```

## 3. 产物清单

`out/avb-disabled/`（同时复制到 `C:\mrr-backup\avb\`），每个都是 **1,048,576 B**（整分区大小）：

| 文件 | SHA-256（前 16） |
|---|---|
| `vbmeta.img` | `657e184dbd208d78` |
| `vbmeta_system.img` | `e8b5a6ff8eb913ab` |
| `vbmeta_vendor.img` | `19a1f1166e942973` |
| `vbmeta_odm.img` | `e91978c30e6fc279` |
| `vbmeta_cust.img` | `1efd1727a20ab721` |
| `vbmeta_hw_product.img` | `9996266e237ea992` |
| `recovery_vbmeta.img` | `657e184dbd208d78`（与 vbmeta 内容相同，都是空 vbmeta） |

完整的 `sha256sum` 在 `out/avb-disabled/SHA256SUMS`。

## 4. 刷写

```bash
fastboot flash vbmeta            out/avb-disabled/vbmeta.img
fastboot flash vbmeta_system     out/avb-disabled/vbmeta_system.img
fastboot flash vbmeta_vendor     out/avb-disabled/vbmeta_vendor.img
fastboot flash vbmeta_odm        out/avb-disabled/vbmeta_odm.img
fastboot flash vbmeta_cust       out/avb-disabled/vbmeta_cust.img
fastboot flash vbmeta_hw_product out/avb-disabled/vbmeta_hw_product.img
```

`recovery_vbmeta` **不要动**——它已经是我们自定义 FIT 配套的那份，刷了反而可能影响
`fastboot flash recovery` 后的启动。

## 5. 回滚

原厂 7 份都在 `C:\mrr-backup\partitions\vbmeta*.img.gz`，解压后直接刷回：

```bash
gunzip -c vbmeta_system.img.gz > vbmeta_system.img
fastboot flash vbmeta_system vbmeta_system.img
```

## 6. 什么时候才真的需要刷

| 场景 | 需要刷吗 |
|---|---|
| 只刷 super，之后回 Arch（recovery FIT 启动） | **不需要**，U-Boot 无 LIBVB |
| 刷 super 后要起 Android/OpenHarmony | 先不刷，能起就不刷；卡在 verity 报错再刷下面 5 个 |
| 刷回原厂 ABL 走官方 Android 引导 | 需要，但那时也应该刷回原厂 vbmeta |

> 注意：如果最终要回到"原厂完全体"，这 7 个文件必须全部刷回原厂版本，
> 否则官方 OTA / 恢复出厂会因 vbmeta 不匹配而失败。
