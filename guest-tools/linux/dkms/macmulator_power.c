// SPDX-License-Identifier: GPL-2.0
/*
 * MacMulator Tools: a virtual AC adapter and battery for the battery of the Mac that runs the VM, and an hwmon device
 * with its temperatures and fans, which lm-sensors, psensor and the desktops read as any other.
 *
 * Kernels rarely have CONFIG_TEST_POWER, which does the same with fixed values. The values here are the parameters of
 * the module, which macmulator-sensors writes in /sys/module/macmulator_power/parameters each time MacMulator sends the
 * sensors of the Mac. The battery is not present until battery_present is set, so that a Mac without battery shows none.
 * The hwmon device is not there until the first write of hwmon_sensors, and is registered again when the sensors of
 * the snapshot change, as hwmon only decides which channels exist when it registers the device.
 */

#include <linux/err.h>
#include <linux/hwmon.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/power_supply.h>
#include <linux/slab.h>
#include <linux/string.h>

#define MACMULATOR_MAX_TEMPS 64
#define MACMULATOR_MAX_FANS 8
#define MACMULATOR_LABEL_SIZE 32

static int ac_online;
static int battery_present;
static int battery_status = POWER_SUPPLY_STATUS_UNKNOWN;
static int battery_capacity = 50;
/* Minutes, or -1 when the Mac does not know yet */
static int time_to_empty = -1;
static int time_to_full = -1;
static int cycle_count = -1;
/* Tenths of a degree Celsius, the unit of the power supply class */
static int temperature = INT_MIN;

static struct power_supply *ac_supply;
static struct power_supply *battery_supply;

static int set_and_notify(const char *value, const struct kernel_param *param)
{
	int old = *(int *)param->arg;
	int ret = param_set_int(value, param);

	if (ret)
		return ret;
	/*
	 * MacMulator sends the same values every few seconds: only a change is an event for udev, UPower and the desktop,
	 * which otherwise queue up behind the ones that mean something. The parameters are also set on the command line of
	 * modprobe, before the supplies exist
	 */
	if (*(int *)param->arg == old)
		return 0;
	if (ac_supply)
		power_supply_changed(ac_supply);
	if (battery_supply)
		power_supply_changed(battery_supply);
	return 0;
}

static const struct kernel_param_ops notify_ops = {
	.set = set_and_notify,
	.get = param_get_int,
};

module_param_cb(ac_online, &notify_ops, &ac_online, 0644);
MODULE_PARM_DESC(ac_online, "1 when the Mac is on AC power");
module_param_cb(battery_present, &notify_ops, &battery_present, 0644);
MODULE_PARM_DESC(battery_present, "1 when the Mac has a battery");
module_param_cb(battery_status, &notify_ops, &battery_status, 0644);
MODULE_PARM_DESC(battery_status, "POWER_SUPPLY_STATUS_*: 0 unknown, 1 charging, 2 discharging, 3 not charging, 4 full");
module_param_cb(battery_capacity, &notify_ops, &battery_capacity, 0644);
MODULE_PARM_DESC(battery_capacity, "Charge, in percent");
module_param_cb(time_to_empty, &notify_ops, &time_to_empty, 0644);
MODULE_PARM_DESC(time_to_empty, "Minutes to empty, -1 if unknown");
module_param_cb(time_to_full, &notify_ops, &time_to_full, 0644);
MODULE_PARM_DESC(time_to_full, "Minutes to full, -1 if unknown");
module_param_cb(cycle_count, &notify_ops, &cycle_count, 0644);
MODULE_PARM_DESC(cycle_count, "Charge cycles, -1 if unknown");
module_param_cb(temperature, &notify_ops, &temperature, 0644);
MODULE_PARM_DESC(temperature, "Battery temperature, in tenths of a degree Celsius");

static int clamped_capacity(void)
{
	return clamp(battery_capacity, 0, 100);
}

static int ac_get_property(struct power_supply *psy, enum power_supply_property psp,
			   union power_supply_propval *val)
{
	switch (psp) {
	case POWER_SUPPLY_PROP_ONLINE:
		val->intval = ac_online ? 1 : 0;
		return 0;
	default:
		return -EINVAL;
	}
}

static int battery_get_property(struct power_supply *psy, enum power_supply_property psp,
				union power_supply_propval *val)
{
	int capacity = clamped_capacity();

	/* A battery that is not there only answers that it is not */
	if (!battery_present && psp != POWER_SUPPLY_PROP_PRESENT)
		return -ENODEV;

	switch (psp) {
	case POWER_SUPPLY_PROP_PRESENT:
		val->intval = battery_present ? 1 : 0;
		break;
	case POWER_SUPPLY_PROP_STATUS:
		val->intval = battery_status;
		break;
	case POWER_SUPPLY_PROP_CAPACITY:
		val->intval = capacity;
		break;
	case POWER_SUPPLY_PROP_CAPACITY_LEVEL:
		if (capacity >= 100)
			val->intval = POWER_SUPPLY_CAPACITY_LEVEL_FULL;
		else if (capacity > 20)
			val->intval = POWER_SUPPLY_CAPACITY_LEVEL_NORMAL;
		else if (capacity > 5)
			val->intval = POWER_SUPPLY_CAPACITY_LEVEL_LOW;
		else
			val->intval = POWER_SUPPLY_CAPACITY_LEVEL_CRITICAL;
		break;
	case POWER_SUPPLY_PROP_TECHNOLOGY:
		val->intval = POWER_SUPPLY_TECHNOLOGY_LION;
		break;
	case POWER_SUPPLY_PROP_HEALTH:
		val->intval = POWER_SUPPLY_HEALTH_GOOD;
		break;
	case POWER_SUPPLY_PROP_SCOPE:
		val->intval = POWER_SUPPLY_SCOPE_SYSTEM;
		break;
	case POWER_SUPPLY_PROP_MODEL_NAME:
		val->strval = "Battery of the Mac";
		break;
	case POWER_SUPPLY_PROP_MANUFACTURER:
		val->strval = "MacMulator";
		break;
	case POWER_SUPPLY_PROP_TIME_TO_EMPTY_NOW:
		if (time_to_empty < 0)
			return -ENODATA;
		/* Seconds */
		val->intval = time_to_empty * 60;
		break;
	case POWER_SUPPLY_PROP_TIME_TO_FULL_NOW:
		if (time_to_full < 0)
			return -ENODATA;
		val->intval = time_to_full * 60;
		break;
	case POWER_SUPPLY_PROP_CYCLE_COUNT:
		if (cycle_count < 0)
			return -ENODATA;
		val->intval = cycle_count;
		break;
	case POWER_SUPPLY_PROP_TEMP:
		if (temperature == INT_MIN)
			return -ENODATA;
		val->intval = temperature;
		break;
	default:
		return -EINVAL;
	}
	return 0;
}

static enum power_supply_property ac_properties[] = {
	POWER_SUPPLY_PROP_ONLINE,
};

static enum power_supply_property battery_properties[] = {
	POWER_SUPPLY_PROP_PRESENT,
	POWER_SUPPLY_PROP_STATUS,
	POWER_SUPPLY_PROP_CAPACITY,
	POWER_SUPPLY_PROP_CAPACITY_LEVEL,
	POWER_SUPPLY_PROP_TECHNOLOGY,
	POWER_SUPPLY_PROP_HEALTH,
	POWER_SUPPLY_PROP_SCOPE,
	POWER_SUPPLY_PROP_MODEL_NAME,
	POWER_SUPPLY_PROP_MANUFACTURER,
	POWER_SUPPLY_PROP_TIME_TO_EMPTY_NOW,
	POWER_SUPPLY_PROP_TIME_TO_FULL_NOW,
	POWER_SUPPLY_PROP_CYCLE_COUNT,
	POWER_SUPPLY_PROP_TEMP,
};

static char *ac_supplied_to[] = { "macmulator_battery" };

static const struct power_supply_desc ac_desc = {
	.name = "macmulator_ac",
	.type = POWER_SUPPLY_TYPE_MAINS,
	.properties = ac_properties,
	.num_properties = ARRAY_SIZE(ac_properties),
	.get_property = ac_get_property,
};

static const struct power_supply_desc battery_desc = {
	.name = "macmulator_battery",
	.type = POWER_SUPPLY_TYPE_BATTERY,
	.properties = battery_properties,
	.num_properties = ARRAY_SIZE(battery_properties),
	.get_property = battery_get_property,
};

/*
 * The sensors that the hwmon device has: a new layout is a new device. The device keeps a pointer to its layout, so
 * that the labels it prints never change under it
 */
struct macmulator_hwmon_layout {
	int temp_count;
	int fan_count;
	u32 fan_has_min;
	u32 fan_has_max;
	char temp_labels[MACMULATOR_MAX_TEMPS][MACMULATOR_LABEL_SIZE];
	char fan_labels[MACMULATOR_MAX_FANS][MACMULATOR_LABEL_SIZE];
};

struct macmulator_hwmon_values {
	long temps[MACMULATOR_MAX_TEMPS];
	long fan_rpm[MACMULATOR_MAX_FANS];
	long fan_min[MACMULATOR_MAX_FANS];
	long fan_max[MACMULATOR_MAX_FANS];
};

static struct platform_device *hwmon_parent;
static struct device *hwmon_device;
static struct macmulator_hwmon_layout *hwmon_layout;
static struct macmulator_hwmon_values hwmon_values;
/* Serializes the writes of hwmon_sensors and the registrations of the device */
static DEFINE_MUTEX(hwmon_update_lock);
/* Only guards hwmon_values: readers never wait for a registration, which waits for the readers */
static DEFINE_MUTEX(hwmon_values_lock);
static bool hwmon_stopping;

static u32 hwmon_temp_config[MACMULATOR_MAX_TEMPS + 1];
static u32 hwmon_fan_config[MACMULATOR_MAX_FANS + 1];

static const struct hwmon_channel_info hwmon_temp_info = {
	.type = hwmon_temp,
	.config = hwmon_temp_config,
};

static const struct hwmon_channel_info hwmon_fan_info = {
	.type = hwmon_fan,
	.config = hwmon_fan_config,
};

static const struct hwmon_channel_info *hwmon_info[] = {
	&hwmon_temp_info,
	&hwmon_fan_info,
	NULL,
};

static umode_t macmulator_hwmon_is_visible(const void *data, enum hwmon_sensor_types type, u32 attr, int channel)
{
	const struct macmulator_hwmon_layout *layout = data;

	switch (type) {
	case hwmon_temp:
		return channel < layout->temp_count ? 0444 : 0;
	case hwmon_fan:
		if (channel >= layout->fan_count)
			return 0;
		if (attr == hwmon_fan_min && !(layout->fan_has_min & BIT(channel)))
			return 0;
		if (attr == hwmon_fan_max && !(layout->fan_has_max & BIT(channel)))
			return 0;
		return 0444;
	default:
		return 0;
	}
}

static int macmulator_hwmon_read(struct device *dev, enum hwmon_sensor_types type, u32 attr, int channel, long *val)
{
	int ret = 0;

	mutex_lock(&hwmon_values_lock);
	if (type == hwmon_temp && attr == hwmon_temp_input && channel < MACMULATOR_MAX_TEMPS)
		*val = hwmon_values.temps[channel];
	else if (type == hwmon_fan && attr == hwmon_fan_input && channel < MACMULATOR_MAX_FANS)
		*val = hwmon_values.fan_rpm[channel];
	else if (type == hwmon_fan && attr == hwmon_fan_min && channel < MACMULATOR_MAX_FANS)
		*val = hwmon_values.fan_min[channel];
	else if (type == hwmon_fan && attr == hwmon_fan_max && channel < MACMULATOR_MAX_FANS)
		*val = hwmon_values.fan_max[channel];
	else
		ret = -EOPNOTSUPP;
	mutex_unlock(&hwmon_values_lock);
	return ret;
}

static int macmulator_hwmon_read_string(struct device *dev, enum hwmon_sensor_types type, u32 attr, int channel,
					const char **str)
{
	const struct macmulator_hwmon_layout *layout = dev_get_drvdata(dev);

	if (type == hwmon_temp && attr == hwmon_temp_label && channel < layout->temp_count)
		*str = layout->temp_labels[channel];
	else if (type == hwmon_fan && attr == hwmon_fan_label && channel < layout->fan_count)
		*str = layout->fan_labels[channel];
	else
		return -EOPNOTSUPP;
	return 0;
}

static const struct hwmon_ops macmulator_hwmon_ops = {
	.is_visible = macmulator_hwmon_is_visible,
	.read = macmulator_hwmon_read,
	.read_string = macmulator_hwmon_read_string,
};

static const struct hwmon_chip_info macmulator_hwmon_chip = {
	.ops = &macmulator_hwmon_ops,
	.info = hwmon_info,
};

static void copy_label(char *destination, const char *label)
{
	int i;

	strscpy(destination, label, MACMULATOR_LABEL_SIZE);
	for (i = 0; destination[i]; i++)
		if (destination[i] < ' ' || destination[i] > '~')
			destination[i] = '_';
}

/*
 * One sensor per line, fields separated by "|": "t|<label>|<millidegrees>" or "f|<label>|<rpm>|<min>|<max>", with -1
 * for a minimum or a maximum that the Mac does not have. Lines that do not parse, and sensors past the maximums, are
 * left out
 */
static void parse_sensors(char *text, struct macmulator_hwmon_layout *layout, struct macmulator_hwmon_values *values)
{
	char *line;

	while ((line = strsep(&text, "\n")) != NULL) {
		char *kind = strsep(&line, "|");
		char *label = strsep(&line, "|");
		char *value = strsep(&line, "|");
		long number;

		if (!kind || !label || !value || !*label || kstrtol(value, 10, &number))
			continue;
		if (!strcmp(kind, "t") && layout->temp_count < MACMULATOR_MAX_TEMPS) {
			copy_label(layout->temp_labels[layout->temp_count], label);
			values->temps[layout->temp_count++] = number;
		} else if (!strcmp(kind, "f") && layout->fan_count < MACMULATOR_MAX_FANS) {
			char *minimum = strsep(&line, "|");
			char *maximum = strsep(&line, "|");
			int fan = layout->fan_count++;
			long limit;

			copy_label(layout->fan_labels[fan], label);
			values->fan_rpm[fan] = number;
			if (minimum && !kstrtol(minimum, 10, &limit) && limit >= 0) {
				layout->fan_has_min |= BIT(fan);
				values->fan_min[fan] = limit;
			}
			if (maximum && !kstrtol(maximum, 10, &limit) && limit >= 0) {
				layout->fan_has_max |= BIT(fan);
				values->fan_max[fan] = limit;
			}
		}
	}
}

static void unregister_hwmon(void)
{
	if (hwmon_device)
		hwmon_device_unregister(hwmon_device);
	hwmon_device = NULL;
	kfree(hwmon_layout);
	hwmon_layout = NULL;
}

static int set_hwmon_sensors(const char *value, const struct kernel_param *param)
{
	struct macmulator_hwmon_layout *layout;
	struct macmulator_hwmon_values *values;
	char *text;
	int ret = 0;

	/* On the command line of modprobe there is no device yet: the first snapshot comes a few seconds later */
	if (!hwmon_parent)
		return 0;
	layout = kzalloc(sizeof(*layout), GFP_KERNEL);
	values = kzalloc(sizeof(*values), GFP_KERNEL);
	text = kstrdup(value, GFP_KERNEL);
	if (!layout || !values || !text) {
		ret = -ENOMEM;
		goto out;
	}
	parse_sensors(text, layout, values);

	mutex_lock(&hwmon_update_lock);
	if (hwmon_stopping) {
		mutex_unlock(&hwmon_update_lock);
		goto out;
	}
	if (hwmon_layout && !memcmp(layout, hwmon_layout, sizeof(*layout))) {
		mutex_lock(&hwmon_values_lock);
		hwmon_values = *values;
		mutex_unlock(&hwmon_values_lock);
		mutex_unlock(&hwmon_update_lock);
		goto out;
	}
	unregister_hwmon();
	mutex_lock(&hwmon_values_lock);
	hwmon_values = *values;
	mutex_unlock(&hwmon_values_lock);
	if (layout->temp_count || layout->fan_count) {
		struct device *device = hwmon_device_register_with_info(&hwmon_parent->dev, "macmulator", layout,
									&macmulator_hwmon_chip, NULL);

		if (IS_ERR(device)) {
			ret = PTR_ERR(device);
		} else {
			hwmon_device = device;
			hwmon_layout = layout;
			layout = NULL;
		}
	}
	mutex_unlock(&hwmon_update_lock);
out:
	kfree(layout);
	kfree(values);
	kfree(text);
	return ret;
}

static const struct kernel_param_ops hwmon_sensors_ops = {
	.set = set_hwmon_sensors,
};

module_param_cb(hwmon_sensors, &hwmon_sensors_ops, NULL, 0200);
MODULE_PARM_DESC(hwmon_sensors, "Temperatures and fans of the Mac: lines of t|label|millidegrees or f|label|rpm|min|max");

static int __init macmulator_hwmon_init(void)
{
	int i;

	for (i = 0; i < MACMULATOR_MAX_TEMPS; i++)
		hwmon_temp_config[i] = HWMON_T_INPUT | HWMON_T_LABEL;
	for (i = 0; i < MACMULATOR_MAX_FANS; i++)
		hwmon_fan_config[i] = HWMON_F_INPUT | HWMON_F_LABEL | HWMON_F_MIN | HWMON_F_MAX;
	hwmon_parent = platform_device_register_simple("macmulator-sensors", PLATFORM_DEVID_NONE, NULL, 0);
	if (IS_ERR(hwmon_parent)) {
		int ret = PTR_ERR(hwmon_parent);

		hwmon_parent = NULL;
		return ret;
	}
	return 0;
}

static void macmulator_hwmon_exit(void)
{
	mutex_lock(&hwmon_update_lock);
	hwmon_stopping = true;
	unregister_hwmon();
	mutex_unlock(&hwmon_update_lock);
	platform_device_unregister(hwmon_parent);
	hwmon_parent = NULL;
}

static int __init macmulator_power_init(void)
{
	struct power_supply_config ac_config = {
		.supplied_to = ac_supplied_to,
		.num_supplicants = ARRAY_SIZE(ac_supplied_to),
	};
	struct power_supply_config battery_config = {};
	int ret = macmulator_hwmon_init();

	if (ret)
		return ret;
	ac_supply = power_supply_register(&hwmon_parent->dev, &ac_desc, &ac_config);
	if (IS_ERR(ac_supply)) {
		ret = PTR_ERR(ac_supply);
		ac_supply = NULL;
		macmulator_hwmon_exit();
		return ret;
	}
	battery_supply = power_supply_register(&hwmon_parent->dev, &battery_desc, &battery_config);
	if (IS_ERR(battery_supply)) {
		ret = PTR_ERR(battery_supply);
		battery_supply = NULL;
		power_supply_unregister(ac_supply);
		ac_supply = NULL;
		macmulator_hwmon_exit();
		return ret;
	}
	return 0;
}

static void __exit macmulator_power_exit(void)
{
	power_supply_unregister(battery_supply);
	power_supply_unregister(ac_supply);
	battery_supply = NULL;
	ac_supply = NULL;
	macmulator_hwmon_exit();
}

module_init(macmulator_power_init);
module_exit(macmulator_power_exit);

MODULE_DESCRIPTION("Virtual battery, temperatures and fans of the Mac, from MacMulator Tools");
MODULE_AUTHOR("MacMulator");
MODULE_LICENSE("GPL");
