// SPDX-License-Identifier: GPL-2.0-only
/* MRR-W29: paired RT8555, inherited power/mode configuration.
 * DS8555-01 pp7,15: 10-bit brightness must use ONE contiguous 04h/05h write.
 * The two vendor enable GPIOs and documented mode registers are restored on
 * probe so both halves survive warm boot/DPMS. No current, voltage or NVM
 * writes are performed.
 * Range is 0..brightness_limit, default 910 = the vendor hardware maximum
 * (the panel boots at the firmware value 74 and is only raised on request).
 * Zero/blank gates both LED outputs through the brightness registers while
 * retaining the shared panel bias/enable configuration for reliable wake.
 * Unload restores the exact initial brightness on both controllers.
 */
#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_address.h>

static struct i2c_client *clients[2];
static struct backlight_device *backlight;
static DEFINE_MUTEX(pair_lock);
static u8 initial[2][6];
static unsigned int ceiling = 910;
static unsigned int brightness_limit = 910;
module_param(brightness_limit, uint, 0444);
MODULE_PARM_DESC(brightness_limit, "Accepted brightness ceiling, 1..910 (default 910)");
static unsigned int last_requested;
static unsigned int last_power;
static bool faulted;
/* The W29 panel has one RT8555 per half.  The vendor DT calls these
 * hw_en_gpio=10 and dual_hw_en_gpio=154.  The old bring-up module never
 * asserted either line, so a warm boot could leave only one controller
 * powered even though both I2C adapters were present. */
static struct gpio_desc *enable_gpios[2];
/* In the v23 kernel's registration order the TLMM gpiochip starts at 546
 * (PMIC gpiochips occupy 512..545).  Vendor Huawei numbers 10 and 154 are
 * hardware offsets within that chip, not Linux global GPIO numbers. */
#define TLMM_GPIO_BASE 546

static const u8 init_regs[][2] = {
    {0x00, 0xc3}, {0x01, 0xc7}, {0x02, 0x92}, {0x03, 0x00},
    {0x08, 0x70}, {0x09, 0x7f}, {0x0a, 0x04}, {0x0b, 0x00},
    {0x0d, 0x00}, {0x0e, 0x00}, {0x50, 0x01},
};

static int write_reg(unsigned int i, u8 reg, u8 value)
{
    u8 bytes[] = {reg, value};
    int ret = i2c_master_send(clients[i], bytes, sizeof(bytes));
    return ret == sizeof(bytes) ? 0 : (ret < 0 ? ret : -EIO);
}

static int enable_pair(void)
{
    unsigned int i;
    int ret;

    for (i = 0; i < ARRAY_SIZE(enable_gpios); i++) {
        enable_gpios[i] = gpio_to_desc(TLMM_GPIO_BASE + (i ? 154 : 10));
        if (!enable_gpios[i]) {
            pr_err("mrr_rt8555: TLMM GPIO%d (global %d) is not registered; refusing half-lit panel\n",
                   i ? 154 : 10, TLMM_GPIO_BASE + (i ? 154 : 10));
            return -ENODEV;
        }
        ret = gpiod_direction_output(enable_gpios[i], 1);
        if (ret) {
            pr_err("mrr_rt8555: GPIO%d enable failed: %d\n", i ? 154 : 10, ret);
            return ret;
        }
    }
    msleep(30);
    return 0;
}

static int initialise_chip(unsigned int i)
{
    unsigned int n;
    int ret;

    /* Reapply only the documented RT8555 configuration.  Brightness is
     * intentionally left untouched so the firmware hand-off level survives. */
    for (n = 0; n < ARRAY_SIZE(init_regs); n++) {
        ret = write_reg(i, init_regs[n][0], init_regs[n][1]);
        if (ret)
            return ret;
    }
    return 0;
}

static int read_state(unsigned int i, u8 *state)
{
    u8 address = 0;
    struct i2c_msg messages[] = {
        {.addr = 0x31, .len = 1, .buf = &address},
        {.addr = 0x31, .flags = I2C_M_RD, .len = 6, .buf = state},
    };
    int ret = i2c_transfer(clients[i]->adapter, messages, ARRAY_SIZE(messages));
    return ret == ARRAY_SIZE(messages) ? 0 : (ret < 0 ? ret : -EIO);
}

static unsigned int level(const u8 *state)
{
    return state[4] | ((state[5] & 3) << 8);
}

static int write_verify(unsigned int i, const u8 *expected)
{
    u8 bytes[] = {4, expected[4], expected[5]}, actual[6];
    int ret = i2c_master_send(clients[i], bytes, sizeof(bytes));
    if (ret != sizeof(bytes)) return ret < 0 ? ret : -EIO;
    ret = read_state(i, actual);
    if (ret) return ret;
    if (memcmp(actual, expected, 4) || level(actual) != level(expected))
        return -EIO;
    return 0;
}

static int restore_pair(u8 state[2][6])
{
    int first = write_verify(0, state[0]);
    int second = write_verify(1, state[1]);
    return first ? first : second;
}

static int read_pair(u8 state[2][6])
{
    int ret;
    unsigned int i;
    for (i = 0; i < 2; i++) {
        ret = read_state(i, state[i]);
        if (ret) return ret;
        /* The status/configuration bytes can legitimately change during a
         * DPMS transition.  The immutable silicon signature is enough to
         * detect a wrong device; brightness writes below always touch both
         * controllers and restore the shared dimming mode first. */
        if (memcmp(state[i], initial[i], 4)) return -EIO;
    }
    /* A warm boot/DPMS can leave the two halves at different levels.  This
     * is the fault we are correcting; do not reject the pair before the
     * requested value has a chance to synchronize both controllers. */
    return 0;
}

static int get_brightness(struct backlight_device *bd)
{
    u8 state[2][6];
    int ret;
    mutex_lock(&pair_lock);
    ret = read_pair(state);
    if (!ret) ret = level(state[0]);
    mutex_unlock(&pair_lock);
    return ret;
}

static int update_status(struct backlight_device *bd)
{
    unsigned int requested = backlight_get_brightness(bd), target = requested;
    u8 previous[2][6], desired[2][6];
    int ret, rollback;
    unsigned int i;

    mutex_lock(&pair_lock);
    if (faulted) { ret = -EIO; goto out; }
    if (requested > ceiling) { ret = -ERANGE; goto out; }
    /* Original vendor workaround for silicon flicker codes. Always round
     * down so the requested/inherited brightness ceiling is never exceeded. */
    if (target && (!(target & 15) || (target & 255) == 255)) target--;
    ret = read_pair(previous);
    if (ret) goto out;
    /* Keep the vendor's dynamic-dimming mode synchronized.  A controller
     * that lost 0x08 during DPMS otherwise makes only its half respond. */
    ret = write_reg(0, 0x08, 0x70);
    if (!ret) ret = write_reg(1, 0x08, 0x70);
    if (ret) goto out;
    memcpy(desired, previous, sizeof(desired));
    for (i = 0; i < 2; i++) {
        desired[i][4] = target & 255;
        desired[i][5] = (previous[i][5] & 0xfc) | (target >> 8);
    }
    for (i = 0; i < 2; i++) {
        ret = write_verify(i, desired[i]);
        if (ret) {
            rollback = restore_pair(previous);
            if (rollback) faulted = true;
            pr_err("mrr_rt8555: write failed %d; pair rollback %d%s\n",
                   ret, rollback, faulted ? "; updates disabled" : "");
            goto out;
        }
    }
out:
    if (ret) {
        bd->props.brightness = last_requested;
        bd->props.power = last_power;
    } else {
        /* Keep the requested on-level across bl_power and PM blanking. */
        last_requested = bd->props.brightness;
        last_power = bd->props.power;
    }
    mutex_unlock(&pair_lock);
    return ret;
}

static const struct backlight_ops operations = {
    .options = BL_CORE_SUSPENDRESUME,
    .update_status = update_status,
    .get_brightness = get_brightness,
};

static void release_clients(void)
{
    unsigned int i;
    for (i = 0; i < 2; i++) {
        if (clients[i]) i2c_unregister_device(clients[i]);
        clients[i] = NULL;
    }
}

static int __init mrr_rt8555_init(void)
{
    const int buses[] = {11, 2};
    const resource_size_t addresses[] = {0xa8c000, 0x988000};
    struct backlight_properties properties = {0};
    unsigned int i;
    int ret = -ENODEV;

    if (!of_machine_is_compatible("huawei,mrr-w29-va")) return -ENODEV;
    ret = enable_pair();
    if (ret) return ret;
    for (i = 0; i < 2; i++) {
        struct i2c_adapter *adapter = i2c_get_adapter(buses[i]);
        struct resource resource;
        if (!adapter) { ret = -ENODEV; goto fail; }
        ret = of_address_to_resource(adapter->dev.of_node, 0, &resource);
        if (ret || resource.start != addresses[i] || resource_size(&resource) != 0x4000 ||
            !i2c_check_functionality(adapter, I2C_FUNC_I2C)) {
            i2c_put_adapter(adapter);
            ret = -ENODEV;
            goto fail;
        }
        clients[i] = i2c_new_dummy_device(adapter, 0x31);
        i2c_put_adapter(adapter);
        if (IS_ERR(clients[i])) {
            ret = PTR_ERR(clients[i]); clients[i] = NULL; goto fail;
        }
        ret = initialise_chip(i);
        if (ret) goto fail;
        ret = read_state(i, initial[i]);
        if (ret) goto fail;
        if (initial[i][0] != 0xc3 || initial[i][1] != 0xc7 ||
            initial[i][2] != 0x92 || initial[i][3] ||
            level(initial[i]) < 8 || level(initial[i]) > 910) {
            ret = -EINVAL; goto fail;
        }
    }
    ceiling = brightness_limit;
    if (!ceiling || ceiling > 910) ceiling = 910;
    last_requested = level(initial[0]);
    properties.type = BACKLIGHT_RAW;
    properties.max_brightness = ceiling;
    /* Report the real current level (firmware value) so registration cannot
     * force a brightness jump; userspace raises it afterwards. */
    properties.brightness = last_requested;
    backlight = backlight_device_register("mrr_rt8555_diag", &clients[0]->dev,
                                         NULL, &operations, &properties);
    if (IS_ERR(backlight)) { ret = PTR_ERR(backlight); goto fail; }
    pr_info("mrr_rt8555: paired RT8555 backlight registered, GPIO10/GPIO154 high, dimming=0x70, range 0..%u, blank support v1\n", ceiling);
    return 0;
fail:
    release_clients();
    return ret;
}

static void __exit mrr_rt8555_exit(void)
{
    int ret;
    backlight_device_unregister(backlight);
    mutex_lock(&pair_lock);
    ret = restore_pair(initial);
    mutex_unlock(&pair_lock);
    if (ret) pr_err("mrr_rt8555: initial brightness restore FAILED: %d\n", ret);
    else pr_info("mrr_rt8555: both initial brightness values restored and verified\n");
    release_clients();
}
module_init(mrr_rt8555_init);
module_exit(mrr_rt8555_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("MRR-W29 paired RT8555 bring-up backlight, inherited brightness ceiling");
