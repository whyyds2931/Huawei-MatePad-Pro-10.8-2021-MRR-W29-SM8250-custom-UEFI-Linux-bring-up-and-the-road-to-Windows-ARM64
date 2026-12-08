// SPDX-License-Identifier: GPL-2.0-only
/* Read-only, bounded SMP2P evidence collection. Never modifies SMEM/IRQs. */
#include <linux/module.h>
#include <linux/delay.h>
#include <linux/io.h>
#include <linux/soc/qcom/smem.h>

static int __init mrr_snapshot_init(void)
{
	void *item;
	size_t size;
	u32 previous = ~0U, value, flags;
	unsigned int sample, i, n;
	char name[17];

	item = qcom_smem_get(3, 481, &size);
	if (IS_ERR(item)) return PTR_ERR(item);
	if (size < 20) return -EINVAL;
	pr_info("MRR SMP2P snapshot: size=%zu magic=%08x version=%u flags=%08x\n",
		size, readl(item), readb(item + 4), readl(item + 16));
	n = readw(item + 14);
	if (n > 16 || size < 20 + n * 20) return -EINVAL;
	for (i = 0; i < n; i++) {
		memcpy_fromio(name, item + 20 + i * 20, 16);
		name[16] = 0;
		pr_info("MRR SMP2P entry %u: %s = %08x\n", i, name,
			readl(item + 36 + i * 20));
		if (!strcmp(name, "slave-kernel")) break;
	}
	if (i == n) return -ENOENT;
	for (sample = 0; sample < 60; sample++) {
		value = readl(item + 36 + i * 20);
		flags = readl(item + 16);
		if (value != previous || sample == 59)
			pr_info("MRR SMP2P sample %u: slave-kernel=%08x flags=%08x\n",
				sample, value, flags);
		previous = value;
		msleep(50);
	}
	pr_info("MRR SMP2P snapshot finished (60 samples, 50 ms interval)\n");
	return 0;
}
static void __exit mrr_snapshot_exit(void) { }
module_init(mrr_snapshot_init);
module_exit(mrr_snapshot_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("MRR read-only bounded SMP2P snapshot");
