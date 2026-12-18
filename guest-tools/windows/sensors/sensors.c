#include "sensors.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

BOOL sensors_directory_path(wchar_t *path, size_t size) {
    wchar_t data[MAX_PATH];
    DWORD length = GetEnvironmentVariableW(L"ProgramData", data, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
        wcscpy(data, L"C:\\ProgramData");
    }
    return _snwprintf(path, size, L"%ls\\MacMulator Tools", data) > 0;
}

BOOL sensors_file_path(wchar_t *path, size_t size) {
    DWORD length = GetEnvironmentVariableW(L"MACMULATOR_SENSORS_FILE", path, (DWORD)size);
    if (length > 0 && length < size) {
        return TRUE;
    }
    wchar_t directory[MAX_PATH];
    return sensors_directory_path(directory, MAX_PATH) && _snwprintf(path, size, L"%ls\\host-sensors", directory) > 0;
}

static void sensors_parse(const char *text, size_t length, SensorValues *values) {
    values->count = 0;
    size_t start = 0;
    while (start < length && values->count < SENSORS_MAX_VALUES) {
        size_t end = start;
        while (end < length && text[end] != '\n' && text[end] != '\r') {
            end++;
        }
        const char *equals = memchr(text + start, '=', end - start);
        if (equals) {
            size_t key_length = (size_t)(equals - (text + start));
            size_t value_length = end - (size_t)(equals - text) - 1;
            if (key_length > 0 && key_length < SENSORS_MAX_KEY && value_length < SENSORS_MAX_VALUE) {
                SensorValue *value = &values->values[values->count++];
                memcpy(value->key, text + start, key_length);
                value->key[key_length] = '\0';
                memcpy(value->value, equals + 1, value_length);
                value->value[value_length] = '\0';
            }
        }
        start = end + 1;
    }
}

static const char *sensors_get(const SensorValues *values, const char *key) {
    for (int i = 0; i < values->count; i++) {
        if (strcmp(values->values[i].key, key) == 0) {
            return values->values[i].value;
        }
    }
    return NULL;
}

BOOL sensors_read(SensorValues *values, LONGLONG *age) {
    values->count = 0;
    wchar_t path[MAX_PATH];
    if (!sensors_file_path(path, MAX_PATH)) {
        return FALSE;
    }
    // The service replaces the file at every snapshot: it must be able to while it is open here
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                              OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return FALSE;
    }
    FILETIME modified, now;
    static char text[SENSORS_MAX_SNAPSHOT];
    DWORD length = 0;
    BOOL read = GetFileTime(file, NULL, NULL, &modified) && ReadFile(file, text, sizeof(text), &length, NULL);
    CloseHandle(file);
    if (!read) {
        return FALSE;
    }
    GetSystemTimeAsFileTime(&now);
    ULARGE_INTEGER then_value = {.LowPart = modified.dwLowDateTime, .HighPart = modified.dwHighDateTime};
    ULARGE_INTEGER now_value = {.LowPart = now.dwLowDateTime, .HighPart = now.dwHighDateTime};
    if (age) {
        *age = ((LONGLONG)now_value.QuadPart - (LONGLONG)then_value.QuadPart) / 10000000;
    }
    sensors_parse(text, length, values);
    return TRUE;
}

BOOL sensors_read_fresh(SensorValues *values) {
    LONGLONG age = 0;
    if (!sensors_read(values, &age) || age >= SENSORS_STALE_SECONDS) {
        values->count = 0;
        return FALSE;
    }
    return TRUE;
}

static int integer(const SensorValues *values, const char *key, int fallback) {
    const char *value = sensors_get(values, key);
    return value ? atoi(value) : fallback;
}

BOOL sensors_battery(const SensorValues *values, Battery *battery) {
    memset(battery, 0, sizeof(*battery));
    battery->ac_online = integer(values, "ac.online", 1) == 1;
    battery->present = integer(values, "battery.present", 0) == 1 && sensors_get(values, "battery.percent");
    if (!battery->present) {
        return FALSE;
    }
    battery->percent = integer(values, "battery.percent", 0);
    battery->minutes_to_empty = integer(values, "battery.minutes_to_empty", -1);
    battery->minutes_to_full = integer(values, "battery.minutes_to_full", -1);
    battery->cycles = integer(values, "battery.cycles", -1);
    const char *temperature = sensors_get(values, "battery.temperature");
    if (temperature) {
        battery->has_temperature = TRUE;
        battery->temperature = strtod(temperature, NULL);
    }
    const char *state = sensors_get(values, "battery.state");
    if (state && strcmp(state, "charging") == 0) {
        battery->state = BATTERY_CHARGING;
    } else if (state && strcmp(state, "not_charging") == 0) {
        battery->state = BATTERY_NOT_CHARGING;
    } else if (state && strcmp(state, "charged") == 0) {
        battery->state = BATTERY_CHARGED;
    } else {
        battery->state = BATTERY_DISCHARGING;
    }
    return TRUE;
}

// Readable names for the temperature keys of the SMC, as guest-tools/macos/sensors/SensorNames.swift: Apple documents
// none of them, and each Mac model has its own. The ones of Intel Macs are known by name, others only by family, so the
// sensors of a family are numbered in the order of their keys. Any other key keeps its own name. Apple silicon Macs,
// which also send HID sensors, get one sensor for each part (sensors_temperatures).
static const struct {
    const char *key;
    const wchar_t *name;
} known_names[] = {
    {"TA0P", L"Ambient"}, {"TA0V", L"Ambient"}, {"TA1P", L"Ambient 2"},
    {"TB0T", L"Battery TS_MAX"}, {"TB1T", L"Battery 1"}, {"TB2T", L"Battery 2"}, {"TB3T", L"Battery 3"},
    {"TC0C", L"CPU Core 0"}, {"TC0D", L"CPU 1 Die"}, {"TC0E", L"CPU 1 Sensor 1"}, {"TC0F", L"CPU 1 Sensor 2"},
    {"TC0H", L"CPU 1 Heatsink"}, {"TC0P", L"CPU 1 Proximity"}, {"TC1P", L"CPU 2 Proximity"},
    {"TCGC", L"PECI GPU"}, {"TCSA", L"PECI SA"}, {"TCXC", L"PECI CPU"}, {"TCMX", L"CPU Maximum"},
    {"TCHP", L"Charger Proximity"},
    {"TG0D", L"GPU Die"}, {"TG0H", L"GPU Heatsink"}, {"TG0P", L"GPU Proximity"}, {"TG1D", L"GPU 2 Die"},
    {"TG1P", L"GPU 2 Proximity"}, {"TGDD", L"GPU Die"},
    {"TH0P", L"Disk Drive"}, {"TH0A", L"Disk Drive A"}, {"TH0B", L"Disk Drive B"}, {"TH0C", L"Disk Drive C"},
    {"TH0a", L"Disk Drive"}, {"TH0b", L"Disk Drive 2"}, {"TH0x", L"Disk Drive"},
    {"TI0P", L"Thunderbolt 1"}, {"TI1P", L"Thunderbolt 2"},
    {"TL0P", L"LCD Proximity"}, {"TLAV", L"LCD"}, {"TLBV", L"LCD 2"},
    {"TM0P", L"Memory Proximity"}, {"TM0S", L"Mem Bank A1"}, {"TM1S", L"Mem Bank A2"}, {"TM8S", L"Mem Bank B1"},
    {"TM9S", L"Mem Bank B2"},
    {"TN0D", L"Northbridge Die"}, {"TN0P", L"Northbridge Proximity"},
    {"TPCD", L"PCH Die"}, {"TP0P", L"PCH Proximity"},
    {"TW0P", L"Airport Proximity"},
    {"Ts0P", L"Palm Rest"}, {"Ts1P", L"Palm Rest 2"}, {"Ts0S", L"Memory Proximity"},
    {"TaLC", L"Airflow Left"}, {"TaRC", L"Airflow Right"}, {"TaLP", L"Airflow Left"}, {"TaRF", L"Airflow Right"},
};

static const struct {
    const char *prefix;
    const wchar_t *name;
} families[] = {
    {"Tp", L"CPU Performance Core"}, {"Te", L"CPU Efficiency Core"}, {"Tg", L"GPU"}, {"TC", L"CPU"}, {"TG", L"GPU"},
    {"TB", L"Battery"}, {"TM", L"Memory"}, {"Tm", L"Memory"}, {"TH", L"Disk Drive"}, {"Th", L"Heatpipe"},
    {"TW", L"Airport"}, {"Ts", L"Palm Rest"}, {"TA", L"Ambient"}, {"Ta", L"Airflow"}, {"TI", L"Thunderbolt"},
    {"TP", L"PCH"}, {"TN", L"Northbridge"}, {"TL", L"LCD"}, {"TV", L"Voltage Regulator"}, {"TS", L"System"},
};

#define FAMILY_COUNT ((int)(sizeof(families) / sizeof(families[0])))

// Apple silicon Macs: the keys of the chip are points of measure, not one per core (an M1 Pro with 6 + 2 cores has 11
// Tp and 3 Te keys), so each part is one sensor, the hottest of its keys and HID sensors
static const struct {
    const char *prefix;
    const wchar_t *name;
} apple_silicon_parts[] = {
    {"Tp", L"CPU Performance Cores"}, {"Te", L"CPU Efficiency Cores"}, {"Tg", L"GPU"}, {"Tm", L"Memory"}, {"TH", L"Disk Drive"},
};

// Only these HID sensors are shown: the others are the power managers of the chip (PMU tdie, tdev...), which say little.
// The snapshot has "_" for the spaces of their names
static const struct {
    const char *prefix;
    const wchar_t *name;
} hid_parts[] = {
    {"pACC_MTR_Temp_Sensor", L"CPU Performance Cores"}, {"eACC_MTR_Temp_Sensor", L"CPU Efficiency Cores"},
    {"GPU_MTR_Temp_Sensor", L"GPU"}, {"ANE_MTR_Temp_Sensor", L"Neural Engine"}, {"ISP_MTR_Temp_Sensor", L"Image Processor"},
    {"SOC_MTR_Temp_Sensor", L"SoC"}, {"PMGR_SOC_Die_Temp_Sensor", L"SoC Die"}, {"NAND", L"SSD NAND I/O"},
    {"gas_gauge_battery", L"Gas Gauge Battery"},
};

static const wchar_t *known_name(const char *key) {
    for (size_t k = 0; k < sizeof(known_names) / sizeof(known_names[0]); k++) {
        if (strcmp(known_names[k].key, key) == 0) {
            return known_names[k].name;
        }
    }
    return NULL;
}

static const wchar_t *apple_silicon_key_name(const char *key) {
    for (size_t p = 0; p < sizeof(apple_silicon_parts) / sizeof(apple_silicon_parts[0]); p++) {
        if (strncmp(key, apple_silicon_parts[p].prefix, strlen(apple_silicon_parts[p].prefix)) == 0) {
            return apple_silicon_parts[p].name;
        }
    }
    return known_name(key);
}

static const wchar_t *apple_silicon_hid_name(const char *sensor) {
    for (size_t p = 0; p < sizeof(hid_parts) / sizeof(hid_parts[0]); p++) {
        if (_strnicmp(sensor, hid_parts[p].prefix, strlen(hid_parts[p].prefix)) == 0) {
            return hid_parts[p].name;
        }
    }
    return NULL;
}

// Keeps the hottest value of each part. The name is the key too, so that it is shown alone
static int add_part(Temperature *temperatures, int count, int max, const wchar_t *name, double celsius) {
    for (int i = 0; i < count; i++) {
        if (wcscmp(temperatures[i].name, name) == 0) {
            if (celsius > temperatures[i].celsius) {
                temperatures[i].celsius = celsius;
            }
            return count;
        }
    }
    if (count == max) {
        return count;
    }
    wcscpy(temperatures[count].name, name);
    WideCharToMultiByte(CP_UTF8, 0, name, -1, temperatures[count].key, SENSORS_MAX_KEY, NULL, NULL);
    temperatures[count].celsius = celsius;
    return count + 1;
}

// The keys are ASCII: letters and digits
static void widen(const char *text, wchar_t *wide, size_t size) {
    size_t i = 0;
    for (; text[i] && i + 1 < size; i++) {
        wide[i] = (wchar_t)(unsigned char)text[i];
    }
    wide[i] = L'\0';
}

static int compare_keys(const void *a, const void *b) {
    return strcmp(((const Temperature *)a)->key, ((const Temperature *)b)->key);
}

static int compare_names(const void *a, const void *b) {
    const wchar_t *first = ((const Temperature *)a)->name;
    const wchar_t *second = ((const Temperature *)b)->name;
    int result = CompareStringEx(LOCALE_NAME_USER_DEFAULT, NORM_IGNORECASE | SORT_DIGITSASNUMBERS, first, -1, second, -1,
                                 NULL, NULL, 0);
    return result == 0 ? wcscmp(first, second) : result - CSTR_EQUAL;
}

static void name_temperatures(Temperature *temperatures, int count) {
    qsort(temperatures, (size_t)count, sizeof(Temperature), compare_keys);
    int family_of[SENSORS_MAX_TEMPERATURES];
    for (int i = 0; i < count; i++) {
        const char *key = temperatures[i].key;
        size_t length = strlen(key);
        family_of[i] = -1;
        const wchar_t *known = known_name(key);
        if (known) {
            wcscpy(temperatures[i].name, known);
            continue;
        }
        // TC1C...TC9C: the cores of an Intel CPU. Th1H, Th2H...: the heatpipes
        if (length == 4 && strncmp(key, "TC", 2) == 0 && key[3] == 'C' && key[2] >= '1' && key[2] <= '9') {
            swprintf(temperatures[i].name, 64, L"CPU Core %d", key[2] - '0');
            continue;
        }
        if (length == 4 && strncmp(key, "Th", 2) == 0 && key[3] == 'H' && key[2] >= '0' && key[2] <= '9') {
            swprintf(temperatures[i].name, 64, L"Heatpipe %d", key[2] - '0');
            continue;
        }
        size_t longest = 0;
        for (int f = 0; f < FAMILY_COUNT; f++) {
            size_t prefix = strlen(families[f].prefix);
            if (prefix > longest && strncmp(key, families[f].prefix, prefix) == 0) {
                longest = prefix;
                family_of[i] = f;
            }
        }
        if (family_of[i] < 0) {
            widen(key, temperatures[i].name, 64);
        }
    }
    for (int f = 0; f < FAMILY_COUNT; f++) {
        int members = 0;
        for (int i = 0; i < count; i++) {
            members += family_of[i] == f;
        }
        int number = 0;
        for (int i = 0; i < count; i++) {
            if (family_of[i] != f) {
                continue;
            }
            if (members == 1) {
                wcscpy(temperatures[i].name, families[f].name);
            } else {
                swprintf(temperatures[i].name, 64, L"%ls %d", families[f].name, ++number);
            }
        }
    }
    // Two keys with the same name, e.g. TA0P and TA0V, or a family member and a known name: the key tells them apart
    BOOL duplicate[SENSORS_MAX_TEMPERATURES] = {0};
    for (int i = 0; i < count; i++) {
        for (int j = i + 1; j < count; j++) {
            if (wcscmp(temperatures[i].name, temperatures[j].name) == 0) {
                duplicate[i] = duplicate[j] = TRUE;
            }
        }
    }
    for (int i = 0; i < count; i++) {
        if (duplicate[i]) {
            wchar_t name[64], key[SENSORS_MAX_KEY];
            widen(temperatures[i].key, key, SENSORS_MAX_KEY);
            swprintf(name, 64, L"%ls (%ls)", temperatures[i].name, key);
            wcscpy(temperatures[i].name, name);
        }
    }
    qsort(temperatures, (size_t)count, sizeof(Temperature), compare_names);
}

int sensors_temperatures(const SensorValues *values, Temperature *temperatures, int max) {
    int count = 0;
    if (max > SENSORS_MAX_TEMPERATURES) {
        max = SENSORS_MAX_TEMPERATURES;
    }
    BOOL apple_silicon = FALSE;
    for (int i = 0; i < values->count && !apple_silicon; i++) {
        apple_silicon = strncmp(values->values[i].key, "sensor.", 7) == 0;
    }
    if (apple_silicon) {
        for (int i = 0; i < values->count; i++) {
            const SensorValue *value = &values->values[i];
            const wchar_t *name = NULL;
            int index;
            char suffix[16], key[SENSORS_MAX_KEY];
            if (strncmp(value->key, "temp.", 5) == 0) {
                name = apple_silicon_key_name(value->key + 5);
            } else if (sscanf(value->key, "sensor.%d.%15s", &index, suffix) == 2 && strcmp(suffix, "celsius") == 0) {
                snprintf(key, sizeof(key), "sensor.%d.name", index);
                const char *sensor = sensors_get(values, key);
                name = sensor ? apple_silicon_hid_name(sensor) : NULL;
            }
            if (name) {
                count = add_part(temperatures, count, max, name, strtod(value->value, NULL));
            }
        }
        qsort(temperatures, (size_t)count, sizeof(Temperature), compare_names);
        return count;
    }
    for (int i = 0; i < values->count && count < max; i++) {
        const SensorValue *value = &values->values[i];
        if (strncmp(value->key, "temp.", 5) == 0 && value->key[5]) {
            strcpy(temperatures[count].key, value->key + 5);
            temperatures[count].celsius = strtod(value->value, NULL);
            count++;
        }
    }
    name_temperatures(temperatures, count);
    return count;
}

static int compare_fans(const void *a, const void *b) {
    return ((const Fan *)a)->index - ((const Fan *)b)->index;
}

int sensors_fans(const SensorValues *values, Fan *fans, int max) {
    int count = 0;
    for (int i = 0; i < values->count && count < max; i++) {
        const SensorValue *value = &values->values[i];
        int index;
        char suffix[8];
        if (sscanf(value->key, "fan.%d.%7s", &index, suffix) == 2 && strcmp(suffix, "rpm") == 0) {
            Fan *fan = &fans[count++];
            memset(fan, 0, sizeof(*fan));
            fan->index = index;
            fan->rpm = strtod(value->value, NULL);
            char key[SENSORS_MAX_KEY];
            snprintf(key, sizeof(key), "fan.%d.min", index);
            const char *limit = sensors_get(values, key);
            if (limit) {
                fan->has_min = TRUE;
                fan->min = strtod(limit, NULL);
            }
            snprintf(key, sizeof(key), "fan.%d.max", index);
            limit = sensors_get(values, key);
            if (limit) {
                fan->has_max = TRUE;
                fan->max = strtod(limit, NULL);
            }
        }
    }
    qsort(fans, (size_t)count, sizeof(Fan), compare_fans);
    return count;
}

#define SETTINGS_KEY L"Software\\MacMulator\\Tools"

DWORD settings_get(const wchar_t *name, DWORD fallback) {
    DWORD value = 0, size = sizeof(value);
    if (RegGetValueW(HKEY_CURRENT_USER, SETTINGS_KEY, name, RRF_RT_REG_DWORD, NULL, &value, &size) != ERROR_SUCCESS) {
        return fallback;
    }
    return value;
}

void settings_set(const wchar_t *name, DWORD value) {
    RegSetKeyValueW(HKEY_CURRENT_USER, SETTINGS_KEY, name, REG_DWORD, &value, sizeof(value));
}

BOOL windows_has_battery(void) {
    if (GetEnvironmentVariableW(L"MACMULATOR_IGNORE_SYSTEM_BATTERY", NULL, 0) > 0) {
        return FALSE;
    }
    SYSTEM_POWER_STATUS power;
    // 128: no system battery, 255: unknown
    return GetSystemPowerStatus(&power) && power.BatteryFlag != 128 && power.BatteryFlag != 255;
}

BOOL sensors_service_ensure_running(void) {
    SC_HANDLE manager = OpenSCManagerW(NULL, NULL, SC_MANAGER_CONNECT);
    if (!manager) {
        return FALSE;
    }
    SC_HANDLE service = OpenServiceW(manager, SENSORS_SERVICE_NAME, SERVICE_QUERY_STATUS | SERVICE_START);
    BOOL running = FALSE;
    if (service) {
        SERVICE_STATUS status;
        if (QueryServiceStatus(service, &status)) {
            running = status.dwCurrentState != SERVICE_STOPPED || StartServiceW(service, 0, NULL);
        }
        CloseServiceHandle(service);
    }
    CloseServiceHandle(manager);
    return running;
}

const wchar_t **localized_strings(const wchar_t **english, const wchar_t **italian, const wchar_t **french, const wchar_t **german,
                                 const wchar_t **spanish, const wchar_t **portuguese) {
    switch (PRIMARYLANGID(GetUserDefaultUILanguage())) {
    case LANG_ITALIAN:
        return italian;
    case LANG_FRENCH:
        return french;
    case LANG_GERMAN:
        return german;
    case LANG_SPANISH:
        return spanish;
    case LANG_PORTUGUESE:
        return portuguese;
    default:
        return english;
    }
}
