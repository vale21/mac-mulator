#include "smc-sensors.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The format of SMCMacMulator.cpp: the 4 characters of the key, and the 2 bytes of the value as the SMC has it
#define RECORD_SIZE 6
#define MAX_RECORDS 128
#define MAX_FANS 10

struct records {
    uint8_t bytes[MAX_RECORDS * RECORD_SIZE];
    size_t count;
};

static void add_record(struct records *records, const char *key, uint8_t high, uint8_t low) {
    if (records->count == MAX_RECORDS) {
        return;
    }
    uint8_t *record = records->bytes + records->count++ * RECORD_SIZE;
    memcpy(record, key, 4);
    record[4] = high;
    record[5] = low;
}

// Big endian fixed point, with this number of bits after the point
static void add_fixed_point(struct records *records, const char *key, double value, int fraction_bits, long maximum) {
    long fixed = lround(value * (1 << fraction_bits));
    if (fixed < 0) {
        fixed = 0;
    }
    if (fixed > maximum) {
        fixed = maximum;
    }
    add_record(records, key, (uint8_t)(fixed >> 8), (uint8_t)fixed);
}

static void read_line(struct records *records, const char *line, int temperatures, int *fan_count) {
    const char *equals = strchr(line, '=');
    if (!equals) {
        return;
    }
    char *end = NULL;
    double value = strtod(equals + 1, &end);
    if (end == equals + 1 || *end != '\0' || !isfinite(value)) {
        return;
    }
    size_t name_length = (size_t)(equals - line);
    // temp.TC0P=52.3, with the key of the SMC of the Mac
    if (temperatures) {
        if (name_length == 9 && strncmp(line, "temp.T", 6) == 0) {
            // sp78, which has a sign
            add_fixed_point(records, line + 5, value, 8, INT16_MAX);
        }
        return;
    }
    // fan.0.rpm=2160, with min and max
    if (name_length == 9 && strncmp(line, "fan.", 4) == 0 && line[4] >= '0' && line[4] <= '9' && line[5] == '.') {
        int fan = line[4] - '0';
        const char *suffix = strncmp(line + 6, "rpm", 3) == 0 ? "Ac" : strncmp(line + 6, "min", 3) == 0 ? "Mn"
            : strncmp(line + 6, "max", 3) == 0 ? "Mx" : NULL;
        if (!suffix) {
            return;
        }
        char key[5] = {'F', line[4], suffix[0], suffix[1], '\0'};
        // fpe2, which has none
        add_fixed_point(records, key, value, 2, UINT16_MAX);
        if (fan + 1 > *fan_count) {
            *fan_count = fan + 1;
        }
    }
}

static void read_lines(struct records *records, const char *snapshot, size_t length, int temperatures, int *fan_count) {
    const char *end = snapshot + length;
    while (snapshot < end) {
        const char *newline = memchr(snapshot, '\n', (size_t)(end - snapshot));
        size_t line_length = (size_t)((newline ? newline : end) - snapshot);
        char line[64];
        if (line_length < sizeof(line)) {
            memcpy(line, snapshot, line_length);
            line[line_length] = '\0';
            read_line(records, line, temperatures, fan_count);
        }
        snapshot += line_length + 1;
    }
}

// The fans first: the Mac may have more temperatures than the records, which must not leave the fans out
static void read_snapshot(struct records *records, const char *snapshot, size_t length) {
    int fan_count = 0;
    records->count = 0;
    read_lines(records, snapshot, length, 0, &fan_count);
    if (fan_count > 0) {
        add_record(records, "FNum", (uint8_t)fan_count, 0);
    }
    read_lines(records, snapshot, length, 1, &fan_count);
}

// Sets a property of the plugin. It is not there in Apple VMs, nor in Qemu VMs started by a MacMulator without it
static kern_return_t set_property(CFStringRef name, const void *bytes, size_t length) {
    io_service_t service = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching("SMCMacMulator"));
    if (service == IO_OBJECT_NULL) {
        return kIOReturnNoDevice;
    }
    kern_return_t result = kIOReturnNoMemory;
    CFDataRef data = CFDataCreate(NULL, bytes, (CFIndex)length);
    if (data) {
        const void *keys[] = {name};
        const void *values[] = {data};
        CFDictionaryRef properties = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        if (properties) {
            result = IORegistryEntrySetCFProperties(service, properties);
            CFRelease(properties);
        }
        CFRelease(data);
    }
    IOObjectRelease(service);
    return result;
}

static void report(const char *what, kern_return_t result, kern_return_t *last_result) {
    if (result != *last_result && result != kIOReturnNoDevice) {
        fprintf(stderr, "SMCMacMulator, %s: 0x%x\n", what, result);
    }
    *last_result = result;
}

void smc_sensors_update(const char *snapshot, size_t length) {
    static kern_return_t last_result = KERN_SUCCESS;
    struct records records;
    read_snapshot(&records, snapshot, length);
    if (records.count > 0) {
        report("sensors", set_property(CFSTR("Sensors"), records.bytes, records.count * RECORD_SIZE), &last_result);
    }
}

// BatteryRecord of opencore/SMCMacMulator/Battery.hpp
struct battery_record {
    uint16_t version;
    uint16_t flags;
    uint16_t voltage;
    int16_t current;
    uint16_t remaining_capacity;
    uint16_t full_capacity;
    uint16_t design_capacity;
    uint16_t cycles;
    uint16_t temperature;
    uint16_t minutes_to_empty;
    uint16_t minutes_to_full;
};
_Static_assert(sizeof(struct battery_record) == 22, "Must be the one of the plugin");

#define BATTERY_PRESENT 1
#define BATTERY_ON_AC 2
#define BATTERY_CHARGING 4
#define BATTERY_FULL 8
#define UNKNOWN_MINUTES 0xFFFF
#ifndef MINIMUM_PERCENT
#define MINIMUM_PERCENT 5
#endif

static int copy_value(const char *snapshot, size_t length, const char *key, char *value, size_t size) {
    size_t key_length = strlen(key);
    const char *end = snapshot + length;
    while (snapshot < end) {
        const char *newline = memchr(snapshot, '\n', (size_t)(end - snapshot));
        size_t line_length = (size_t)((newline ? newline : end) - snapshot);
        if (line_length > key_length && line_length - key_length <= size && snapshot[key_length] == '=' &&
            memcmp(snapshot, key, key_length) == 0) {
            memcpy(value, snapshot + key_length + 1, line_length - key_length - 1);
            value[line_length - key_length - 1] = '\0';
            return 1;
        }
        snapshot += line_length + 1;
    }
    return 0;
}

// The value if it is a number in the range, or the missing one
static long get_number(const char *snapshot, size_t length, const char *key, long minimum, long maximum, long missing) {
    char text[32];
    if (!copy_value(snapshot, length, key, text, sizeof(text))) {
        return missing;
    }
    char *end = NULL;
    double value = strtod(text, &end);
    return end == text || *end != '\0' || !(value >= minimum && value <= maximum) ? missing : lround(value);
}

// The VM must show the percentage of the Mac, but macOS does not show the one of the capacity: over 20% it stretches it, so
// that 95% is already 100% (measured in Sequoia). This is the opposite
static double capacity_percent(long percent) {
    return percent <= 20 || percent == 100 ? percent : 20 + (percent - 20) * 75 / 80.0;
}

static int read_battery(struct battery_record *battery, const char *snapshot, size_t length) {
    memset(battery, 0, sizeof(*battery));
    battery->version = 1;
    long percent = get_number(snapshot, length, "battery.percent", 0, 100, -1);
    char state[32];
    if (get_number(snapshot, length, "battery.present", 0, 1, 0) != 1 || percent < 0 ||
        !copy_value(snapshot, length, "battery.state", state, sizeof(state))) {
        battery->flags = BATTERY_ON_AC;
        return 0;
    }
    int on_ac = get_number(snapshot, length, "ac.online", 0, 1, strcmp(state, "discharging") != 0) == 1;
    int charging = on_ac && strcmp(state, "charging") == 0;
    int full = on_ac && strcmp(state, "charged") == 0;
    battery->flags = (uint16_t)(BATTERY_PRESENT | (on_ac ? BATTERY_ON_AC : 0) | (charging ? BATTERY_CHARGING : 0) | (full ? BATTERY_FULL : 0));

    // At a critical level macOS puts the VM to sleep, see keep_awake: the Mac will do it for both
    if (percent < MINIMUM_PERCENT) {
        percent = MINIMUM_PERCENT;
    }
    // A MacMulator of before these values does not send them: the ones of a common battery
    long full_capacity = get_number(snapshot, length, "battery.full_capacity", 1, 30000, 5000);
    long design_capacity = get_number(snapshot, length, "battery.design_capacity", 1, 30000, full_capacity);
    // macOS recommends to service a battery under 80%, but the Mac has its own ways to say that one is good
    char health[16];
    if (copy_value(snapshot, length, "battery.health", health, sizeof(health)) && strcmp(health, "good") == 0 &&
        design_capacity > full_capacity * 5 / 4) {
        design_capacity = full_capacity * 5 / 4;
    }
    battery->full_capacity = (uint16_t)full_capacity;
    battery->design_capacity = (uint16_t)design_capacity;
    battery->remaining_capacity = (uint16_t)ceil(full_capacity * capacity_percent(percent) / 100.0);
    battery->voltage = (uint16_t)get_number(snapshot, length, "battery.voltage", 1, 30000, 11400);
    battery->current = (int16_t)get_number(snapshot, length, "battery.current", -30000, 30000, 0);
    battery->cycles = (uint16_t)get_number(snapshot, length, "battery.cycles", 0, 30000, 0);
    battery->temperature = (uint16_t)(get_number(snapshot, length, "battery.temperature", -40, 150, 25) * 10 + 2732);
    battery->minutes_to_empty = (uint16_t)get_number(snapshot, length, "battery.minutes_to_empty", 0, 30000, UNKNOWN_MINUTES);
    battery->minutes_to_full = (uint16_t)get_number(snapshot, length, "battery.minutes_to_full", 0, 30000, UNKNOWN_MINUTES);
    return 1;
}

// On battery macOS soon goes to sleep when nobody uses it, but a Qemu VM does not wake up from there with the keyboard or
// the mouse. The Mac that runs it has its own battery settings
static void keep_awake(int on_battery) {
    static IOPMAssertionID assertion = kIOPMNullAssertionID;
    if (on_battery && assertion == kIOPMNullAssertionID) {
        if (IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep, kIOPMAssertionLevelOn,
                                        CFSTR("MacMulator: the VM can't wake up from sleep"), &assertion) != kIOReturnSuccess) {
            assertion = kIOPMNullAssertionID;
        }
    } else if (!on_battery && assertion != kIOPMNullAssertionID) {
        IOPMAssertionRelease(assertion);
        assertion = kIOPMNullAssertionID;
    }
}

void smc_battery_update(const char *snapshot, size_t length) {
    static kern_return_t last_result = KERN_SUCCESS;
    struct battery_record battery;
    int present = read_battery(&battery, snapshot, length);
    kern_return_t result = set_property(CFSTR("Battery"), &battery, sizeof(battery));
    report("battery", result, &last_result);
    keep_awake(present && result == KERN_SUCCESS && !(battery.flags & BATTERY_ON_AC));
}
