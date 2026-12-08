// SPDX-License-Identifier: GPL-2.0-only
/* One-boot diagnostic: expose the two documented backlight I2C buses.
 * No I2C transfers, client creation, reset GPIO, bias or LED writes here.
 * The template's incompatible KTZ8866 child is disabled BEFORE the bus can
 * probe. Removing ICC dependencies retains the same firmware-vote assumption
 * as the tested touch bus. No exit function: reboot discards these live-DT
 * changes; unloading while buses are in use would be unsafe.
 */
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_address.h>
#include <linux/of_platform.h>
#include <linux/platform_device.h>

static struct of_changeset changes;

static int validate_bus(struct device_node *np, resource_size_t address)
{
    struct platform_device *pdev;
    struct resource resource;
    int ret;
    if (!np || !of_device_is_compatible(np, "qcom,geni-i2c"))
        return -ENODEV;
    ret = of_address_to_resource(np, 0, &resource);
    if (ret || resource.start != address || resource_size(&resource) != 0x4000)
        return -EINVAL;
    pdev = of_find_device_by_node(np);
    if (pdev) {
        device_lock(&pdev->dev);
        ret = pdev->dev.driver ? -EBUSY : 0;
        device_unlock(&pdev->dev);
        put_device(&pdev->dev);
        if (ret) return ret;
    }
    if (!of_find_property(np, "interconnects", NULL) ||
        !of_find_property(np, "interconnect-names", NULL))
        return -EINVAL;
    return 0;
}

static int remove_icc(struct device_node *np)
{
    int ret;
    ret = of_changeset_remove_property(&changes, np,
              of_find_property(np, "interconnects", NULL));
    if (ret) return ret;
    return of_changeset_remove_property(&changes, np,
              of_find_property(np, "interconnect-names", NULL));
}

static int __init mrr_backlight_bus_init(void)
{
    struct device_node *primary, *secondary, *child, *placeholder;
    int ret;
    unsigned int children = 0;
    if (!of_machine_is_compatible("huawei,mrr-w29-va")) return -ENODEV;
    primary = of_find_node_by_path("/soc@0/geniqup@ac0000/i2c@a8c000");
    secondary = of_find_node_by_path("/soc@0/geniqup@9c0000/i2c@988000");
    placeholder = of_find_node_by_path("/soc@0/geniqup@ac0000/i2c@a8c000/backlight@11");
    ret = validate_bus(primary, 0xa8c000);
    if (ret) goto out;
    ret = validate_bus(secondary, 0x988000);
    if (ret) goto out;
    if (!placeholder || !of_device_is_compatible(placeholder, "kinetic,ktz8866")) {
        ret = -EINVAL; goto out;
    }
    /* Fail closed if another board revision adds unexpected children. */
    for_each_child_of_node(primary, child) children++;
    if (children != 1 || of_get_child_count(secondary)) { ret = -EINVAL; goto out; }
    of_changeset_init(&changes);
    ret = of_changeset_update_prop_string(&changes, placeholder, "status", "disabled");
    if (!ret) ret = remove_icc(primary);
    if (!ret) ret = remove_icc(secondary);
    if (!ret) ret = of_changeset_update_prop_string(&changes, secondary, "status", "okay");
    if (ret) { of_changeset_destroy(&changes); goto out; }
    ret = of_changeset_apply(&changes);
    if (ret) {
        pr_err("MRR backlight bus changeset failed: %d; inspect live DT before proceeding\n", ret);
        /* Preserve allocation if a notifier failed after a partial apply. */
        goto out;
    }
    pr_info("MRR backlight buses: template KTZ8866 disabled, ICC removed; no controller writes\n");
out:
    if (ret) pr_err("MRR backlight bus setup stopped: %d\n", ret);
    of_node_put(placeholder);
    of_node_put(secondary);
    of_node_put(primary);
    return ret;
}
module_init(mrr_backlight_bus_init);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("MRR-W29 one-boot backlight bus diagnostic; reboot to remove");
