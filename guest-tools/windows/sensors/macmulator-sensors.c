// Shows the sensors of the Mac that MacMulator sends to this VM. "macmulator-sensors --raw" shows the file as it is.

#include "sensors.h"

#include <shellapi.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

// A console gets UTF-16, so that "°C" shows whatever its code page; a pipe or a file gets UTF-8
static void print(HANDLE output, const wchar_t *format, ...) {
    wchar_t text[512];
    va_list arguments;
    va_start(arguments, format);
    int length = _vsnwprintf(text, sizeof(text) / sizeof(text[0]) - 1, format, arguments);
    va_end(arguments);
    if (length < 0) {
        length = (int)(sizeof(text) / sizeof(text[0]) - 1);
    }
    text[length] = L'\0';
    DWORD mode, written;
    if (GetConsoleMode(output, &mode)) {
        WriteConsoleW(output, text, (DWORD)length, &written, NULL);
        return;
    }
    char utf8[2048];
    int size = WideCharToMultiByte(CP_UTF8, 0, text, length, utf8, sizeof(utf8), NULL, NULL);
    WriteFile(output, utf8, (DWORD)size, &written, NULL);
}

static const wchar_t *state_name(BatteryState state) {
    switch (state) {
    case BATTERY_CHARGING:
        return L"charging";
    case BATTERY_NOT_CHARGING:
        return L"not_charging";
    case BATTERY_CHARGED:
        return L"charged";
    default:
        return L"discharging";
    }
}

int main(void) {
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    HANDLE error = GetStdHandle(STD_ERROR_HANDLE);
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    BOOL raw = argv && argc > 1 && wcscmp(argv[1], L"--raw") == 0;

    static SensorValues values;
    LONGLONG age = 0;
    if (!sensors_read(&values, &age)) {
        print(error, L"MacMulator has not sent the sensors of the Mac yet: wait a few seconds, and check that the VM shares them.\n");
        return 1;
    }
    if (raw) {
        for (int i = 0; i < values.count; i++) {
            wchar_t key[SENSORS_MAX_KEY], value[SENSORS_MAX_VALUE];
            MultiByteToWideChar(CP_UTF8, 0, values.values[i].key, -1, key, SENSORS_MAX_KEY);
            MultiByteToWideChar(CP_UTF8, 0, values.values[i].value, -1, value, SENSORS_MAX_VALUE);
            print(output, L"%ls=%ls\n", key, value);
        }
        return 0;
    }

    if (age > SENSORS_STALE_SECONDS) {
        print(output, L"Warning: the last update was %lld seconds ago: MacMulator may have stopped sharing the sensors\n", age);
    }
    Battery battery;
    if (sensors_battery(&values, &battery)) {
        wchar_t line[256];
        int length = swprintf(line, 256, L"Battery: %d%% (%ls)", battery.percent, state_name(battery.state));
        if (battery.minutes_to_empty >= 0) {
            length += swprintf(line + length, 256 - length, L", %d min left", battery.minutes_to_empty);
        }
        if (battery.minutes_to_full >= 0) {
            length += swprintf(line + length, 256 - length, L", %d min to full", battery.minutes_to_full);
        }
        if (battery.cycles >= 0) {
            length += swprintf(line + length, 256 - length, L", %d cycles", battery.cycles);
        }
        if (battery.has_temperature) {
            swprintf(line + length, 256 - length, L", %.1f °C", battery.temperature);
        }
        print(output, L"%ls\n", line);
    } else {
        print(output, L"Battery: none\n");
    }
    print(output, L"Power: %ls\n", battery.ac_online ? L"AC" : L"battery");

    static Temperature temperatures[SENSORS_MAX_TEMPERATURES];
    int temperature_count = sensors_temperatures(&values, temperatures, SENSORS_MAX_TEMPERATURES);
    if (temperature_count > 0) {
        print(output, L"Temperatures:\n");
        for (int i = 0; i < temperature_count; i++) {
            // With the key, unless the name has it already
            wchar_t name[96], key[SENSORS_MAX_KEY];
            MultiByteToWideChar(CP_UTF8, 0, temperatures[i].key, -1, key, SENSORS_MAX_KEY);
            if (wcscmp(key, temperatures[i].name) == 0 || wcschr(temperatures[i].name, L'(')) {
                swprintf(name, 96, L"%ls", temperatures[i].name);
            } else {
                swprintf(name, 96, L"%ls (%ls)", temperatures[i].name, key);
            }
            print(output, L"  %-30ls %6.1f °C\n", name, temperatures[i].celsius);
        }
    }
    Fan fans[SENSORS_MAX_FANS];
    int fan_count = sensors_fans(&values, fans, SENSORS_MAX_FANS);
    if (fan_count > 0) {
        print(output, L"Fans:\n");
        for (int i = 0; i < fan_count; i++) {
            if (fans[i].has_min && fans[i].has_max) {
                print(output, L"  Fan %d: %.0f rpm  (%.0f-%.0f)\n", fans[i].index, fans[i].rpm, fans[i].min, fans[i].max);
            } else {
                print(output, L"  Fan %d: %.0f rpm\n", fans[i].index, fans[i].rpm);
            }
        }
    }
    return 0;
}
