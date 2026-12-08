// SPDX-License-Identifier: GPL-2.0-only
/* Diagnostic GT7382 input driver for MRR-W29. Uses firmware's existing
 * configuration; never downloads firmware or changes configuration/NVM.
 * Polls only while an input reader is open. IRQ, suspend and pen are pending.
 * Protocol: Huawei HarmonyOS 4 source, tpkit/3_0/panel/gt8x/gtx8.c.
 */
#include <linux/delay.h>
#include <linux/i2c.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/module.h>
#include "gt7382-frame.h"

struct mrr_touch {
    struct i2c_client *client;
    struct input_dev *input;
    unsigned int failures;
};

static int mrr_read(struct i2c_client *c, u16 reg, u8 *data, u16 len)
{
    u8 address[] = {reg >> 8, reg & 255};
    struct i2c_msg msg[] = {
        {.addr = c->addr, .len = 2, .buf = address},
        {.addr = c->addr, .flags = I2C_M_RD, .len = len, .buf = data},
    };
    int ret = i2c_transfer(c->adapter, msg, 2);
    return ret == 2 ? 0 : ret < 0 ? ret : -EIO;
}

static void mrr_release(struct mrr_touch *ts)
{
    input_mt_sync_frame(ts->input);
    input_sync(ts->input);
}

static void mrr_poll(struct input_dev *input)
{
    struct mrr_touch *ts = input_get_drvdata(input);
    struct mrr_contact contacts[MRR_TOUCH_MAX];
    u8 b[MRR_TOUCH_BYTES] = {0}, ack[] = {0x82, 0x4e, 0};
    unsigned int n, length, i;
    int ret, slot;

    ret = mrr_read(ts->client, 0x824e, b, 17);
    if (ret) goto failed;
    if (!(b[0] & 0x80)) return;
    n = b[0] & 15;
    if (!(b[0] & 0x20) && n > 1 && n <= MRR_TOUCH_MAX) {
        length = 3 + n * 8;
        ret = mrr_read(ts->client, 0x824e + 17, b + 17, length - 17);
        if (ret) goto failed;
    }
    ret = mrr_decode(b, sizeof(b), contacts, &n);
    /* Acknowledge only a ready event; this is the sole controller write. */
    if (i2c_master_send(ts->client, ack, sizeof(ack)) != sizeof(ack))
        goto failed;
    if (ret) {
        if (ret == 2) { mrr_release(ts); return; }
        goto failed;
    }
    ts->failures = 0;
    /* Free disappeared keys before assigning new ones (including ten-contact
     * replacement). Hardware trace IDs are not Linux slot numbers. */
    for (i = 0; i < MRR_TOUCH_MAX; i++) {
        unsigned int j;
        struct input_mt_slot *s = &input->mt->slots[i];
        if (!input_mt_is_active(s)) continue;
        for (j = 0; j < n; j++)
            if (contacts[j].width && contacts[j].id == s->key) break;
        if (j == n) {
            input_mt_slot(input, i);
            input_mt_report_slot_state(input, MT_TOOL_FINGER, false);
        }
    }
    for (i = 0; i < n; i++) {
        if (!contacts[i].width) continue;
        slot = input_mt_get_slot_by_key(input, contacts[i].id);
        if (slot < 0) continue;
        input_mt_slot(input, slot);
        input_mt_report_slot_state(input, MT_TOOL_FINGER, true);
        input_report_abs(input, ABS_MT_POSITION_X, contacts[i].x);
        input_report_abs(input, ABS_MT_POSITION_Y, contacts[i].y);
        input_report_abs(input, ABS_MT_TOUCH_MAJOR, contacts[i].width);
    }
    mrr_release(ts); /* DROP_UNUSED releases slots absent in this frame. */
    return;
failed:
    /* Avoid a stuck finger after a lost release or corrupt packet stream. */
    if (++ts->failures >= 3) mrr_release(ts);
    dev_warn_ratelimited(&ts->client->dev, "touch transfer/frame error\n");
}

static int mrr_probe(struct i2c_client *c)
{
    struct mrr_touch *ts;
    u8 pid[4] = {0};
    int ret, attempt;
    if (c->addr != 0x5d || !i2c_check_functionality(c->adapter, I2C_FUNC_I2C))
        return -ENODEV;
    /* v12 registered at 0.21s, before the controller returned its PID;
     * the identical driver bound successfully later. Wait for the running
     * firmware without resetting it or writing configuration. */
    for (attempt = 0; attempt < 20; attempt++) {
        ret = mrr_read(c, 0x8240, pid, sizeof(pid));
        if (!ret && !memcmp(pid, "7382", 4)) break;
        if (attempt == 0)
            dev_info(&c->dev, "waiting for PID: ret=%d bytes=%*ph\n", ret, 4, pid);
        msleep(100);
    }
    if (attempt == 20)
        return dev_err_probe(&c->dev, ret ? ret : -ENODEV,
                             "GT7382 PID not ready: %*ph\n", 4, pid);
    dev_info(&c->dev, "PID 7382 ready on attempt %d\n", attempt + 1);
    ts = devm_kzalloc(&c->dev, sizeof(*ts), GFP_KERNEL);
    if (!ts) return -ENOMEM;
    ts->client = c;
    ts->input = devm_input_allocate_device(&c->dev);
    if (!ts->input) return -ENOMEM;
    ts->input->name = "MRR-W29 GT7382 diagnostic touch";
    ts->input->id.bustype = BUS_I2C;
    input_set_drvdata(ts->input, ts);
    input_set_abs_params(ts->input, ABS_MT_POSITION_X, 0, 1599, 0, 0);
    input_set_abs_params(ts->input, ABS_MT_POSITION_Y, 0, 2559, 0, 0);
    input_set_abs_params(ts->input, ABS_MT_TOUCH_MAJOR, 0, 65535, 0, 0);
    ret = input_mt_init_slots(ts->input, MRR_TOUCH_MAX,
                             INPUT_MT_DIRECT | INPUT_MT_DROP_UNUSED);
    if (ret) return ret;
    ret = input_setup_polling(ts->input, mrr_poll);
    if (ret) return ret;
    /* 20 ms (50 Hz) was slower than the controller's report rate, which both
     * quantised finger motion and let a press frame be overwritten by the
     * following move frame -> KWin logged "touch move that never has been
     * down" and dropped the stroke. 6 ms (166 Hz) keeps the readout ahead of
     * the panel refresh; one worst-case 100-byte I2C frame is ~2.5 ms. */
    input_set_poll_interval(ts->input, 6);
    ret = input_register_device(ts->input);
    if (!ret) dev_info(&c->dev, "GT7382 verified, diagnostic finger input ready\n");
    return ret;
}

static const struct i2c_device_id mrr_ids[] = {
    { "mrr_gt7382", 0 }, { }
};
MODULE_DEVICE_TABLE(i2c, mrr_ids);
static struct i2c_driver mrr_driver = {
    .driver.name = "mrr_gt7382",
    .probe = mrr_probe,
    .id_table = mrr_ids,
};
module_i2c_driver(mrr_driver);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("MRR-W29 GT7382 diagnostic finger input, no firmware writes");
