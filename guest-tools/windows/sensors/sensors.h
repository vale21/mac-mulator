// The last snapshot of the sensors of the Mac, that the MacMulator Sensors service keeps in
// %ProgramData%\MacMulator Tools\host-sensors (see docs/host-sensors.md): "key=value" lines.
// MACMULATOR_SENSORS_FILE replaces the path, for testing.

#ifndef MACMULATOR_SENSORS_H
#define MACMULATOR_SENSORS_H

#include <windows.h>

#define SENSORS_MAX_VALUES 512
#define SENSORS_MAX_KEY 48
#define SENSORS_MAX_VALUE 32
#define SENSORS_MAX_SNAPSHOT 16384
#define SENSORS_MAX_TEMPERATURES 256
#define SENSORS_MAX_FANS 16
// Older snapshots are not shown: MacMulator sends one every 5 seconds while it shares the sensors
#define SENSORS_STALE_SECONDS 30

typedef struct {
    char key[SENSORS_MAX_KEY];
    char value[SENSORS_MAX_VALUE];
} SensorValue;

typedef struct {
    SensorValue values[SENSORS_MAX_VALUES];
    int count;
} SensorValues;

typedef enum {
    BATTERY_CHARGING,
    BATTERY_DISCHARGING,
    BATTERY_NOT_CHARGING,
    BATTERY_CHARGED,
} BatteryState;

typedef struct {
    BOOL ac_online;
    BOOL present;
    int percent;
    BatteryState state;
    int minutes_to_empty;
    int minutes_to_full;
    int cycles;
    BOOL has_temperature;
    double temperature;
} Battery;

typedef struct {
    char key[SENSORS_MAX_KEY];
    wchar_t name[64];
    double celsius;
} Temperature;

typedef struct {
    int index;
    double rpm;
    BOOL has_min;
    double min;
    BOOL has_max;
    double max;
} Fan;

BOOL sensors_directory_path(wchar_t *path, size_t size);
BOOL sensors_file_path(wchar_t *path, size_t size);
// FALSE when there is no snapshot. The age is in seconds
BOOL sensors_read(SensorValues *values, LONGLONG *age);
// FALSE when there is no snapshot, or it is stale: old values would be misleading
BOOL sensors_read_fresh(SensorValues *values);
BOOL sensors_battery(const SensorValues *values, Battery *battery);
// Sorted by name, and named as in the menu bar of macOS guests
int sensors_temperatures(const SensorValues *values, Temperature *temperatures, int max);
int sensors_fans(const SensorValues *values, Fan *fans, int max);

// The settings of the user, shared by MacMulator Tray and MacMulator Tools: HideBattery, HideSensors, Fahrenheit
#define SETTING_HIDE_BATTERY L"HideBattery"
#define SETTING_HIDE_SENSORS L"HideSensors"
#define SETTING_FAHRENHEIT L"Fahrenheit"
// The hidden window of MacMulator Tray, which MacMulator Tools tells when the settings change
#define TRAY_WINDOW_CLASS L"MacMulatorTray"
#define WM_TRAY_SETTINGS_CHANGED (WM_APP + 2)

DWORD settings_get(const wchar_t *name, DWORD fallback);
void settings_set(const wchar_t *name, DWORD value);
// The service that keeps the snapshots (macmulator-sensors-service.c)
#define SENSORS_SERVICE_NAME L"MacMulatorSensors"
// Starts the service when it is stopped, which the installer lets the users do. TRUE when it runs, or was started
BOOL sensors_service_ensure_running(void);

// Whether Windows has a battery of its own, which makes the one of the Mac useless. MACMULATOR_IGNORE_SYSTEM_BATTERY
// ignores it, for testing on a PC that has one
BOOL windows_has_battery(void);

// The strings of the language of the user interface, English when it is none of the others
const wchar_t **localized_strings(const wchar_t **english, const wchar_t **italian, const wchar_t **french, const wchar_t **german,
                                 const wchar_t **spanish, const wchar_t **portuguese);

#endif
