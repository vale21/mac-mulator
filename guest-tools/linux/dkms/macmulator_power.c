// SPDX-License-Identifier: GPL-2.0
/*
 * MacMulator Tools: a virtual AC adapter and battery for the battery of the Mac that runs the VM.
 *
 * Kernels rarely have CONFIG_TEST_POWER, which does the same with fixed values. The values here are the parameters of
 * the module, which macmulator-sensors writes in /sys/module/macmulator_power/parameters each time MacMulator sends the
 * sensors of the Mac. The battery is not present until battery_present is set, so that a Mac without battery shows none.
 */

#include <linux/err.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/power_supply.h>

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

static int __init macmulator_power_init(void)
{
	struct power_supply_config ac_config = {
		.supplied_to = ac_supplied_to,
		.num_supplicants = ARRAY_SIZE(ac_supplied_to),
	};
	struct power_supply_config battery_config = {};

	ac_supply = power_supply_register(NULL, &ac_desc, &ac_config);
	if (IS_ERR(ac_supply)) {
		int ret = PTR_ERR(ac_supply);

		ac_supply = NULL;
		return ret;
	}
	battery_supply = power_supply_register(NULL, &battery_desc, &battery_config);
	if (IS_ERR(battery_supply)) {
		int ret = PTR_ERR(battery_supply);

		battery_supply = NULL;
		power_supply_unregister(ac_supply);
		ac_supply = NULL;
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
}

module_init(macmulator_power_init);
module_exit(macmulator_power_exit);

MODULE_DESCRIPTION("Virtual AC adapter and battery for the battery of the Mac, from MacMulator Tools");
MODULE_AUTHOR("MacMulator");
MODULE_LICENSE("GPL");
