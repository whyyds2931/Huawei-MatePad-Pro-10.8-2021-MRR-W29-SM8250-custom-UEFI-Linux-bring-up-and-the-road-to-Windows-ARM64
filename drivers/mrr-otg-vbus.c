// SPDX-License-Identifier: GPL-2.0-only
/* MRR-W29 external RT6160 + wired isolation + OTG load switch.
 * Vendor references: tps63810.c, ovp_switch.c, vbus_channel_boost_gpio.c.
 * This is deliberately not the PM8150B internal boost regulator.
 */
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/i2c.h>
#include <linux/iio/consumer.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/power_supply.h>
#include <linux/regulator/driver.h>
#include <linux/regulator/of_regulator.h>
#include <linux/workqueue.h>

struct mrr_vbus {
	struct i2c_client *client;
	struct gpio_desc *boost, *gate, *cutoff, *ocp;
	struct iio_channel *vbus_adc;
	struct regulator_dev *rdev;
	struct mutex lock;
	struct delayed_work check;
	bool enabled, fault, stopping;
};

static void mrr_off(struct mrr_vbus *v)
{
	gpiod_set_value_cansleep(v->gate, 0);
	usleep_range(10000, 12000);
	gpiod_set_value_cansleep(v->boost, 0);
	gpiod_set_value_cansleep(v->cutoff, 0);
	v->enabled = false;
}

static int mrr_battery_ok(void)
{
	struct power_supply *psy = power_supply_get_by_name("qcom-battery");
	union power_supply_propval val;
	int ret;
	if (!psy) return -EPROBE_DEFER;
	ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_VOLTAGE_NOW, &val);
	if (!ret && val.intval < 3550000) ret = -EPERM;
	if (!ret) {
		ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_TEMP, &val);
		if (!ret && (val.intval < 100 || val.intval > 450)) ret = -EPERM;
	}
	power_supply_put(psy);
	return ret;
}

static int mrr_enable(struct regulator_dev *rdev)
{
	struct mrr_vbus *v = rdev_get_drvdata(rdev);
	int ret, status = -1, uv = -1;
	const char *stage = "state";
	mutex_lock(&v->lock);
	if (v->enabled) { ret = 0; goto out; }
	if (v->fault || v->stopping) { ret = -EIO; goto out; }
	/* Refuse to source into an already powered input. */
	stage = "vbus-interlock";
	ret = iio_read_channel_processed(v->vbus_adc, &uv);
	if (ret < 0) goto out;
	if (uv > 800000) { ret = -EBUSY; goto out; }
	stage = "battery";
	ret = mrr_battery_ok();
	if (ret) goto out;
	stage = "ocp";
	ret = gpiod_get_value_cansleep(v->ocp);
	if (ret != 0) { ret = ret < 0 ? ret : -EIO; goto out; }
	gpiod_set_value_cansleep(v->cutoff, 1);
	msleep(100);
	gpiod_set_value_cansleep(v->boost, 1);
	usleep_range(1000, 2000);
	stage = "chip-id";
	ret = i2c_smbus_read_byte_data(v->client, 3);
	if (ret != 0xa8) { ret = ret < 0 ? ret : -ENODEV; goto off; }
	/* VSEL is wired low. RT6160: (5200000 - 2025000) / 25000 = 127. */
	stage = "voltage-write";
	ret = i2c_smbus_write_byte_data(v->client, 4, 127);
	if (ret < 0) goto off;
	stage = "voltage-readback";
	ret = i2c_smbus_read_byte_data(v->client, 4);
	if (ret != 127) { ret = ret < 0 ? ret : -EIO; goto off; }
	msleep(10);
	stage = "status";
	status = i2c_smbus_read_byte_data(v->client, 2);
	/* Vendor tps63810_power_good(): bit 0 is active-high NOT-good. */
	if (status < 0 || (status & GENMASK(4, 0))) {
		ret = status < 0 ? status : -EIO; goto off;
	}
	gpiod_set_value_cansleep(v->gate, 1);
	v->enabled = true;
	dev_info(&v->client->dev, "OTG output enabled: status=0x%02x input_before_uv=%d\n", status, uv);
	schedule_delayed_work(&v->check, msecs_to_jiffies(100));
	ret = 0;
	goto out;
off:
	mrr_off(v);
out:
	if (ret)
		dev_err_ratelimited(&v->client->dev,
			"OTG enable failed: stage=%s ret=%d vbus_uv=%d status=%d\n",
			stage, ret, uv, status);
	mutex_unlock(&v->lock);
	return ret;
}

static int mrr_disable(struct regulator_dev *rdev)
{
	struct mrr_vbus *v = rdev_get_drvdata(rdev);
	mutex_lock(&v->lock);
	mrr_off(v);
	v->fault = false; /* explicit TCPM disable rearms the next attachment */
	mutex_unlock(&v->lock);
	return 0;
}

static int mrr_is_enabled(struct regulator_dev *rdev)
{
	struct mrr_vbus *v = rdev_get_drvdata(rdev);
	return READ_ONCE(v->enabled);
}

static bool mrr_check_locked(struct mrr_vbus *v)
{
	int status, ocp;
	if (!v->enabled || v->stopping) return false;
	ocp = gpiod_get_value_cansleep(v->ocp);
	status = i2c_smbus_read_byte_data(v->client, 2);
	if (ocp != 0 || status < 0 || (status & GENMASK(4, 0))) {
		mrr_off(v);
		v->fault = true;
		dev_err(&v->client->dev, "OTG shut down: ocp=%d status=%d\n", ocp, status);
		return true;
	}
	return false;
}

static void mrr_check(struct work_struct *work)
{
	struct mrr_vbus *v = container_of(to_delayed_work(work), struct mrr_vbus, check);
	bool fault;
	mutex_lock(&v->lock);
	fault = mrr_check_locked(v);
	if (v->enabled && !v->stopping)
		schedule_delayed_work(&v->check, msecs_to_jiffies(100));
	mutex_unlock(&v->lock);
	if (fault)
		regulator_notifier_call_chain(v->rdev, REGULATOR_EVENT_FAIL, NULL);
}

static irqreturn_t mrr_ocp_irq(int irq, void *data)
{
	struct mrr_vbus *v = data;
	bool fault;
	mutex_lock(&v->lock);
	fault = mrr_check_locked(v);
	mutex_unlock(&v->lock);
	if (fault)
		regulator_notifier_call_chain(v->rdev, REGULATOR_EVENT_OVER_CURRENT, NULL);
	return IRQ_HANDLED;
}

static const struct regulator_ops mrr_ops = {
	.enable = mrr_enable, .disable = mrr_disable, .is_enabled = mrr_is_enabled,
	.list_voltage = regulator_list_voltage_linear,
};
static const struct regulator_desc mrr_desc = {
	.name = "mrr-otg-vbus", .type = REGULATOR_VOLTAGE, .owner = THIS_MODULE,
	.ops = &mrr_ops, .n_voltages = 1, .min_uV = 5200000,
};

static void mrr_cleanup(void *data)
{
	struct mrr_vbus *v = data;
	mutex_lock(&v->lock);
	v->stopping = true;
	mrr_off(v);
	mutex_unlock(&v->lock);
	cancel_delayed_work_sync(&v->check);
}

static int mrr_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct regulator_config cfg = {};
	struct mrr_vbus *v;
	int id, irq, ret;
	v = devm_kzalloc(dev, sizeof(*v), GFP_KERNEL);
	if (!v) return -ENOMEM;
	v->client = client;
	mutex_init(&v->lock);
	INIT_DELAYED_WORK(&v->check, mrr_check);
	v->vbus_adc = devm_iio_channel_get(dev, "vbus");
	if (IS_ERR(v->vbus_adc)) return dev_err_probe(dev, PTR_ERR(v->vbus_adc), "VBUS ADC\n");
	v->gate = devm_gpiod_get(dev, "output", GPIOD_OUT_LOW);
	if (IS_ERR(v->gate)) return PTR_ERR(v->gate);
	v->boost = devm_gpiod_get(dev, "enable", GPIOD_OUT_LOW);
	if (IS_ERR(v->boost)) return PTR_ERR(v->boost);
	v->cutoff = devm_gpiod_get(dev, "cutoff", GPIOD_OUT_LOW);
	if (IS_ERR(v->cutoff)) return PTR_ERR(v->cutoff);
	v->ocp = devm_gpiod_get(dev, "ocp", GPIOD_IN);
	if (IS_ERR(v->ocp)) return PTR_ERR(v->ocp);
	/* Identification only, with the output gate already held low. */
	gpiod_set_value_cansleep(v->boost, 1);
	usleep_range(1000, 2000);
	id = i2c_smbus_read_byte_data(client, 3);
	gpiod_set_value_cansleep(v->boost, 0);
	if (id != 0xa8) return dev_err_probe(dev, id < 0 ? id : -ENODEV, "RT6160 ID=%d\n", id);
	cfg.dev = dev; cfg.of_node = dev->of_node; cfg.driver_data = v;
	cfg.init_data = of_get_regulator_init_data(dev, dev->of_node, &mrr_desc);
	v->rdev = devm_regulator_register(dev, &mrr_desc, &cfg);
	if (IS_ERR(v->rdev)) return PTR_ERR(v->rdev);
	ret = devm_add_action_or_reset(dev, mrr_cleanup, v);
	if (ret) return ret;
	irq = gpiod_to_irq(v->ocp);
	if (irq < 0) return irq;
	ret = devm_request_threaded_irq(dev, irq, NULL, mrr_ocp_irq,
		IRQF_TRIGGER_FALLING | IRQF_ONESHOT, "mrr-otg-ocp", v);
	if (ret) return ret;
	i2c_set_clientdata(client, v);
	dev_info(dev, "RT6160 OTG ready; output OFF, sink interlock and OCP armed\n");
	return 0;
}

/* Never let an OTG load silently lose protection across system suspend. */
static int mrr_suspend(struct device *dev)
{
	struct mrr_vbus *v = dev_get_drvdata(dev);
	return READ_ONCE(v->enabled) ? -EBUSY : 0;
}
static DEFINE_SIMPLE_DEV_PM_OPS(mrr_pm, mrr_suspend, NULL);
static void mrr_shutdown(struct i2c_client *client) { mrr_cleanup(i2c_get_clientdata(client)); }
static const struct of_device_id mrr_ids[] = {
	{ .compatible = "huawei,mrr-rt6160-otg" }, {}
};
MODULE_DEVICE_TABLE(of, mrr_ids);
static struct i2c_driver mrr_driver = {
	.driver = { .name = "mrr-otg-vbus", .of_match_table = mrr_ids, .pm = pm_sleep_ptr(&mrr_pm) },
	.probe = mrr_probe, .shutdown = mrr_shutdown,
};
module_i2c_driver(mrr_driver);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("MRR RT6160 OTG supply with wired isolation and OCP");
