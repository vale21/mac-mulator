// MacMulator Tray: shows the battery and the sensors of the Mac that runs the VM in the notification area, as
// MacMulator Battery.app and MacMulator Sensors.app do in the menu bar of macOS guests. Windows only shows a battery of
// its kernel (a battery driver, or the ACPI battery of the firmware), and Qemu gives the VM none whose values MacMulator
// can change, so the battery of the Mac can't be a battery of Windows.
//
// It reads the snapshots that the MacMulator Sensors service keeps (sensors.h), and shows an icon for the battery when
// the Mac has one and Windows has none, and one for the temperatures and fans when MacMulator sends them (Enthusiast
// flavor). "Hide" in the menu of an icon hides it until MacMulator Tools (MacMulator Tools.exe, in the Start menu) shows
// it again. Started at logon by the Run key of HKLM.

#include "sensors.h"

#include <math.h>
#include <shellapi.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

#define WM_TRAY (WM_APP + 1)
#define REFRESH_TIMER 1
#define REFRESH_MILLISECONDS 2000
#define SERVICE_RETRY_MILLISECONDS 30000
#define BATTERY_ICON 1
#define SENSORS_ICON 2
#define COMMAND_HIDE 100
#define COMMAND_CELSIUS 101
#define COMMAND_FAHRENHEIT 102

enum {
    S_BATTERY,
    S_PERCENT,
    S_POWER_SOURCE,
    S_POWER_ADAPTER,
    S_UNTIL_FULL,
    S_REMAINING,
    S_CHARGING,
    S_NOT_CHARGING,
    S_CHARGED,
    S_CALCULATING,
    S_BATTERY_FROM_MAC,
    S_SENSORS,
    S_SENSORS_FROM_MAC,
    S_HIDE,
    S_COUNT,
};

static const wchar_t *english[S_COUNT] = {
    L"Battery", L"%d%%", L"Power Source: %ls", L"Power Adapter", L"%ls until full", L"%ls remaining", L"Charging",
    L"Not charging", L"Fully charged", L"Calculating time remaining…", L"Battery of the Mac that runs this VM",
    L"Sensors", L"Sensors of the Mac that runs this VM", L"Hide",
};

static const wchar_t *italian[S_COUNT] = {
    L"Batteria", L"%d%%", L"Alimentazione: %ls", L"Alimentatore", L"%ls alla carica completa", L"%ls rimanenti",
    L"In carica", L"Non in carica", L"Carica completa", L"Calcolo del tempo rimanente…",
    L"Batteria del Mac che esegue questa VM", L"Sensori", L"Sensori del Mac che esegue questa VM", L"Nascondi",
};

static const wchar_t *french[S_COUNT] = {
    L"Batterie", L"%d %%", L"Source d’alimentation : %ls", L"Adaptateur secteur", L"%ls avant la charge complète",
    L"%ls restantes", L"En charge", L"Pas en charge", L"Complètement chargée", L"Calcul du temps restant…",
    L"Batterie du Mac qui exécute cette VM", L"Capteurs", L"Capteurs du Mac qui exécute cette VM", L"Masquer",
};

static const wchar_t *german[S_COUNT] = {
    L"Batterie", L"%d %%", L"Stromquelle: %ls", L"Netzteil", L"%ls bis zur vollen Ladung", L"%ls verbleibend",
    L"Wird geladen", L"Wird nicht geladen", L"Vollständig geladen", L"Verbleibende Zeit wird berechnet …",
    L"Batterie des Macs, auf dem diese VM läuft", L"Sensoren", L"Sensoren des Macs, auf dem diese VM läuft",
    L"Ausblenden",
};

static const wchar_t *spanish[S_COUNT] = {
    L"Batería", L"%d %%", L"Fuente de alimentación: %ls", L"Adaptador de corriente", L"%ls hasta la carga completa",
    L"%ls restantes", L"Cargando", L"Sin cargar", L"Carga completa", L"Calculando el tiempo restante…",
    L"Batería del Mac que ejecuta esta VM", L"Sensores", L"Sensores del Mac que ejecuta esta VM", L"Ocultar",
};

static const wchar_t *portuguese[S_COUNT] = {
    L"Bateria", L"%d%%", L"Fonte de alimentação: %ls", L"Transformador", L"%ls até à carga completa", L"%ls restantes",
    L"A carregar", L"Sem carregar", L"Totalmente carregada", L"A calcular o tempo restante…",
    L"Bateria do Mac que executa esta VM", L"Sensores", L"Sensores do Mac que executa esta VM", L"Ocultar",
};

static const wchar_t **strings = english;
static HWND window;
static UINT taskbar_created;
static SensorValues values;
static Battery battery;
static BOOL has_battery;
static Temperature temperatures[SENSORS_MAX_TEMPERATURES];
static int temperature_count;
static Fan fans[SENSORS_MAX_FANS];
static int fan_count;
static BOOL shown[3];
static HICON icons[3];
// What the icons were drawn for, so that they are drawn again only when it changes
static wchar_t drawn[3][64];

static const wchar_t *hidden_setting(UINT icon) {
    return icon == BATTERY_ICON ? SETTING_HIDE_BATTERY : SETTING_HIDE_SENSORS;
}

static BOOL uses_fahrenheit(void) {
    DWORD measure = 0;
    GetLocaleInfoEx(LOCALE_NAME_USER_DEFAULT, LOCALE_IMEASURE | LOCALE_RETURN_NUMBER, (LPWSTR)&measure,
                    sizeof(measure) / sizeof(wchar_t));
    // 1: the U.S. system
    return settings_get(SETTING_FAHRENHEIT, measure == 1) != 0;
}

static BOOL light_taskbar(void) {
    DWORD value = 0, size = sizeof(value);
    return RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                        L"SystemUsesLightTheme", RRF_RT_REG_DWORD, NULL, &value, &size) == ERROR_SUCCESS &&
           value == 1;
}

// The icons are drawn here, in a 16 by 16 grid scaled to the size of the small icons, with 4 by 4 samples per pixel
typedef float (*Shape)(float x, float y, const void *context);

typedef struct {
    float x, y;
} Point;

static float clamp01(float value) {
    return value < 0 ? 0 : value > 1 ? 1 : value;
}

static float segment_distance(float x, float y, Point a, Point b) {
    float dx = b.x - a.x, dy = b.y - a.y;
    float length = dx * dx + dy * dy;
    float t = length > 0 ? clamp01(((x - a.x) * dx + (y - a.y) * dy) / length) : 0;
    float px = a.x + t * dx - x, py = a.y + t * dy - y;
    return sqrtf(px * px + py * py);
}

static BOOL inside_polygon(float x, float y, const Point *points, int count) {
    BOOL inside = FALSE;
    for (int i = 0, j = count - 1; i < count; j = i++) {
        if ((points[i].y > y) != (points[j].y > y) &&
            x < (points[j].x - points[i].x) * (y - points[i].y) / (points[j].y - points[i].y) + points[i].x) {
            inside = !inside;
        }
    }
    return inside;
}

static float polygon_distance(float x, float y, const Point *points, int count) {
    float distance = 1e9f;
    for (int i = 0, j = count - 1; i < count; j = i++) {
        float d = segment_distance(x, y, points[j], points[i]);
        distance = d < distance ? d : distance;
    }
    return inside_polygon(x, y, points, count) ? 0 : distance;
}

static BOOL inside_rectangle(float x, float y, float left, float top, float right, float bottom) {
    return x >= left && x < right && y >= top && y < bottom;
}

static const Point bolt[] = {{9.0f, 2.6f}, {4.6f, 8.8f}, {7.6f, 8.8f}, {6.6f, 13.4f}, {11.0f, 7.0f}, {8.0f, 7.0f}};

typedef struct {
    float level;
    BOOL bolt;
} BatteryShape;

// 1 where the icon is opaque; the fill is the part that turns red when the battery is low
static float battery_outline(float x, float y, const void *context) {
    const BatteryShape *shape = context;
    if (shape->bolt && polygon_distance(x, y, bolt, 6) < 1.0f) {
        return 0;
    }
    BOOL body = inside_rectangle(x, y, 0.5f, 4.0f, 13.5f, 12.0f) && !inside_rectangle(x, y, 1.7f, 5.2f, 12.3f, 10.8f);
    BOOL tip = inside_rectangle(x, y, 13.5f, 6.4f, 15.3f, 9.6f);
    return body || tip;
}

static float battery_fill(float x, float y, const void *context) {
    const BatteryShape *shape = context;
    if (shape->bolt && polygon_distance(x, y, bolt, 6) < 1.0f) {
        return 0;
    }
    return inside_rectangle(x, y, 2.8f, 6.3f, 2.8f + 8.4f * shape->level, 9.7f);
}

static float battery_bolt(float x, float y, const void *context) {
    const BatteryShape *shape = context;
    return shape->bolt && inside_polygon(x, y, bolt, 6);
}

// The "gauge" symbol of the macOS tools: a dial with dots along its upper half and a tapered needle pointing up
static const Point needle[] = {{7.35f, 9.7f}, {8.65f, 9.7f}, {8.2f, 5.3f}, {7.8f, 5.3f}};

static float gauge(float x, float y, const void *context) {
    (void)context;
    Point center = {8.0f, 8.0f};
    float radius = segment_distance(x, y, center, center);
    BOOL ring = radius > 6.3f && radius < 7.5f;
    // Angles from the right, counterclockwise (y grows downwards)
    static const float dots[] = {150.0f, 120.0f, 90.0f, 60.0f, 30.0f};
    BOOL dot = FALSE;
    for (int i = 0; i < 5 && !dot; i++) {
        float angle = dots[i] * 3.14159265f / 180;
        Point position = {8.0f + 4.4f * cosf(angle), 8.0f - 4.4f * sinf(angle)};
        dot = segment_distance(x, y, position, position) < 0.7f;
    }
    return ring || dot || polygon_distance(x, y, needle, 4) < 0.3f;
}

// Layers drawn one over the other, each with its color: 0x00RRGGBB
static HICON draw_icon(const Shape *shapes, const COLORREF *colors, const void *context, int layers) {
    int size = GetSystemMetrics(SM_CXSMICON);
    BITMAPV5HEADER header = {0};
    header.bV5Size = sizeof(header);
    header.bV5Width = size;
    header.bV5Height = -size;
    header.bV5Planes = 1;
    header.bV5BitCount = 32;
    header.bV5Compression = BI_BITFIELDS;
    header.bV5RedMask = 0x00FF0000;
    header.bV5GreenMask = 0x0000FF00;
    header.bV5BlueMask = 0x000000FF;
    header.bV5AlphaMask = 0xFF000000;
    void *bits = NULL;
    HDC screen = GetDC(NULL);
    HBITMAP color = CreateDIBSection(screen, (BITMAPINFO *)&header, DIB_RGB_COLORS, &bits, NULL, 0);
    ReleaseDC(NULL, screen);
    if (!color) {
        return NULL;
    }
    DWORD *pixels = bits;
    float scale = 16.0f / (float)size;
    for (int py = 0; py < size; py++) {
        for (int px = 0; px < size; px++) {
            float red = 0, green = 0, blue = 0, alpha = 0;
            for (int layer = 0; layer < layers; layer++) {
                float coverage = 0;
                for (int sy = 0; sy < 4; sy++) {
                    for (int sx = 0; sx < 4; sx++) {
                        coverage += shapes[layer](((float)px + (sx + 0.5f) / 4) * scale, ((float)py + (sy + 0.5f) / 4) * scale, context);
                    }
                }
                coverage /= 16;
                red = red * (1 - coverage) + GetRValue(colors[layer]) * coverage;
                green = green * (1 - coverage) + GetGValue(colors[layer]) * coverage;
                blue = blue * (1 - coverage) + GetBValue(colors[layer]) * coverage;
                alpha = alpha * (1 - coverage) + coverage;
            }
            // Not premultiplied: the colors are of the layers, the alpha is their coverage
            if (alpha > 0) {
                red /= alpha;
                green /= alpha;
                blue /= alpha;
            }
            pixels[py * size + px] = ((DWORD)(alpha * 255 + 0.5f) << 24) | ((DWORD)(red + 0.5f) << 16) |
                                     ((DWORD)(green + 0.5f) << 8) | (DWORD)(blue + 0.5f);
        }
    }
    HBITMAP mask = CreateBitmap(size, size, 1, 1, NULL);
    ICONINFO info = {.fIcon = TRUE, .hbmMask = mask, .hbmColor = color};
    HICON icon = CreateIconIndirect(&info);
    DeleteObject(mask);
    DeleteObject(color);
    return icon;
}

static COLORREF foreground(void) {
    return light_taskbar() ? RGB(0, 0, 0) : RGB(255, 255, 255);
}

static BOOL is_low(void) {
    return !battery.ac_online && battery.percent <= 10;
}

static HICON battery_icon(void) {
    BatteryShape shape = {
        .level = clamp01((float)battery.percent / 100),
        .bolt = battery.state == BATTERY_CHARGING || battery.state == BATTERY_CHARGED || battery.ac_online,
    };
    Shape shapes[] = {battery_outline, battery_fill, battery_bolt};
    COLORREF colors[] = {foreground(), is_low() ? RGB(232, 17, 35) : foreground(), foreground()};
    return draw_icon(shapes, colors, &shape, 3);
}

static HICON sensors_icon(void) {
    Shape shapes[] = {gauge};
    COLORREF colors[] = {foreground()};
    return draw_icon(shapes, colors, NULL, 1);
}

static void format_percent(wchar_t *text, size_t size) {
    swprintf(text, size, strings[S_PERCENT], battery.percent);
}

static void format_time(int minutes, wchar_t *text, size_t size) {
    swprintf(text, size, L"%d:%02d", minutes / 60, minutes % 60);
}

static void format_status(wchar_t *text, size_t size) {
    wchar_t time[16];
    switch (battery.state) {
    case BATTERY_CHARGED:
        wcsncpy(text, strings[S_CHARGED], size);
        break;
    case BATTERY_NOT_CHARGING:
        wcsncpy(text, strings[S_NOT_CHARGING], size);
        break;
    case BATTERY_CHARGING:
        if (battery.minutes_to_full <= 0) {
            wcsncpy(text, strings[S_CHARGING], size);
            break;
        }
        format_time(battery.minutes_to_full, time, 16);
        swprintf(text, size, strings[S_UNTIL_FULL], time);
        break;
    default:
        if (battery.minutes_to_empty <= 0) {
            wcsncpy(text, strings[S_CALCULATING], size);
            break;
        }
        format_time(battery.minutes_to_empty, time, 16);
        swprintf(text, size, strings[S_REMAINING], time);
    }
    text[size - 1] = L'\0';
}

static void format_temperature(double celsius, wchar_t *text, size_t size) {
    if (uses_fahrenheit()) {
        swprintf(text, size, L"%.0f °F", celsius * 9 / 5 + 32);
    } else {
        swprintf(text, size, L"%.0f °C", celsius);
    }
}

static void tooltip(UINT icon, wchar_t *text, size_t size) {
    wchar_t first[64], second[128];
    if (icon == BATTERY_ICON) {
        format_percent(first, 64);
        format_status(second, 128);
        swprintf(text, size, L"%ls: %ls\n%ls", strings[S_BATTERY], first, second);
        return;
    }
    int length = swprintf(text, size, L"%ls", strings[S_SENSORS]);
    int hottest = -1;
    for (int i = 0; i < temperature_count; i++) {
        if (hottest < 0 || temperatures[i].celsius > temperatures[hottest].celsius) {
            hottest = i;
        }
    }
    if (hottest >= 0 && length > 0) {
        format_temperature(temperatures[hottest].celsius, first, 64);
        length += swprintf(text + length, size - (size_t)length, L"\n%ls: %ls", temperatures[hottest].name, first);
    }
    for (int i = 0; i < fan_count && length > 0 && i < 2; i++) {
        length += swprintf(text + length, size - (size_t)length, L"\nFan %d: %.0f rpm", fans[i].index + 1, fans[i].rpm);
    }
    text[size - 1] = L'\0';
}

static void update_icon(UINT icon, BOOL show) {
    NOTIFYICONDATAW data = {.cbSize = sizeof(data), .hWnd = window, .uID = icon};
    if (!show) {
        if (shown[icon]) {
            Shell_NotifyIconW(NIM_DELETE, &data);
            shown[icon] = FALSE;
        }
        return;
    }
    wchar_t state[64];
    if (icon == BATTERY_ICON) {
        swprintf(state, 64, L"%d %d %d %d", battery.percent, battery.state, battery.ac_online, light_taskbar());
    } else {
        swprintf(state, 64, L"%d", light_taskbar());
    }
    if (!icons[icon] || wcscmp(state, drawn[icon]) != 0) {
        HICON fresh = icon == BATTERY_ICON ? battery_icon() : sensors_icon();
        if (fresh) {
            if (icons[icon]) {
                DestroyIcon(icons[icon]);
            }
            icons[icon] = fresh;
            wcscpy(drawn[icon], state);
        }
    }
    data.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE | NIF_SHOWTIP;
    data.uCallbackMessage = WM_TRAY;
    data.hIcon = icons[icon];
    tooltip(icon, data.szTip, sizeof(data.szTip) / sizeof(data.szTip[0]));
    if (shown[icon]) {
        Shell_NotifyIconW(NIM_MODIFY, &data);
        return;
    }
    if (Shell_NotifyIconW(NIM_ADD, &data)) {
        data.uVersion = NOTIFYICON_VERSION_4;
        Shell_NotifyIconW(NIM_SETVERSION, &data);
        shown[icon] = TRUE;
    }
}

// Without snapshots the service may have stopped: nothing else would start it again before the next boot
static void start_service_if_needed(void) {
    static ULONGLONG last_attempt;
    ULONGLONG now = GetTickCount64();
    if (last_attempt == 0 || now - last_attempt >= SERVICE_RETRY_MILLISECONDS) {
        last_attempt = now;
        sensors_service_ensure_running();
    }
}

static void refresh(void) {
    if (!sensors_read_fresh(&values)) {
        values.count = 0;
        start_service_if_needed();
    }
    has_battery = sensors_battery(&values, &battery) && !windows_has_battery();
    temperature_count = sensors_temperatures(&values, temperatures, SENSORS_MAX_TEMPERATURES);
    fan_count = sensors_fans(&values, fans, SENSORS_MAX_FANS);
    update_icon(BATTERY_ICON, has_battery && !settings_get(hidden_setting(BATTERY_ICON), 0));
    update_icon(SENSORS_ICON, (temperature_count > 0 || fan_count > 0) && !settings_get(hidden_setting(SENSORS_ICON), 0));
}

static void append_information(HMENU menu, const wchar_t *text) {
    AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, text);
}

static void append_value(HMENU menu, const wchar_t *name, const wchar_t *value) {
    wchar_t text[160];
    swprintf(text, 160, L"%ls\t%ls", name, value);
    AppendMenuW(menu, MF_STRING, 0, text);
}

static HMENU battery_menu(void) {
    HMENU menu = CreatePopupMenu();
    wchar_t text[160], value[128];
    format_percent(value, 128);
    append_value(menu, strings[S_BATTERY], value);
    SetMenuDefaultItem(menu, 0, TRUE);
    swprintf(text, 160, strings[S_POWER_SOURCE], battery.ac_online ? strings[S_POWER_ADAPTER] : strings[S_BATTERY]);
    append_information(menu, text);
    format_status(value, 128);
    append_information(menu, value);
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    append_information(menu, strings[S_BATTERY_FROM_MAC]);
    AppendMenuW(menu, MF_STRING, COMMAND_HIDE, strings[S_HIDE]);
    return menu;
}

static HMENU sensors_menu(void) {
    HMENU menu = CreatePopupMenu();
    AppendMenuW(menu, MF_STRING, 0, strings[S_SENSORS]);
    SetMenuDefaultItem(menu, 0, TRUE);
    wchar_t value[64], name[32];
    if (temperature_count > 0) {
        AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
        for (int i = 0; i < temperature_count; i++) {
            format_temperature(temperatures[i].celsius, value, 64);
            append_value(menu, temperatures[i].name, value);
        }
    }
    if (fan_count > 0) {
        AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
        for (int i = 0; i < fan_count; i++) {
            swprintf(name, 32, L"Fan %d", fans[i].index + 1);
            swprintf(value, 64, L"%.0f rpm", fans[i].rpm);
            append_value(menu, name, value);
        }
    }
    if (temperature_count > 0) {
        AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
        AppendMenuW(menu, MF_STRING, COMMAND_CELSIUS, L"°C");
        AppendMenuW(menu, MF_STRING, COMMAND_FAHRENHEIT, L"°F");
        UINT unit = uses_fahrenheit() ? COMMAND_FAHRENHEIT : COMMAND_CELSIUS;
        CheckMenuRadioItem(menu, COMMAND_CELSIUS, COMMAND_FAHRENHEIT, unit, MF_BYCOMMAND);
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, NULL);
    append_information(menu, strings[S_SENSORS_FROM_MAC]);
    AppendMenuW(menu, MF_STRING, COMMAND_HIDE, strings[S_HIDE]);
    return menu;
}

static void show_menu(UINT icon, int x, int y) {
    refresh();
    if (!shown[icon]) {
        return;
    }
    HMENU menu = icon == BATTERY_ICON ? battery_menu() : sensors_menu();
    // Without it the menu would not close when the user clicks elsewhere
    SetForegroundWindow(window);
    UINT flags = TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON |
                 (GetSystemMetrics(SM_MENUDROPALIGNMENT) ? TPM_RIGHTALIGN : TPM_LEFTALIGN) | TPM_BOTTOMALIGN;
    UINT command = (UINT)TrackPopupMenuEx(menu, flags, x, y, window, NULL);
    PostMessageW(window, WM_NULL, 0, 0);
    DestroyMenu(menu);
    switch (command) {
    case COMMAND_HIDE:
        settings_set(hidden_setting(icon), 1);
        break;
    case COMMAND_CELSIUS:
    case COMMAND_FAHRENHEIT:
        settings_set(SETTING_FAHRENHEIT, command == COMMAND_FAHRENHEIT);
        break;
    default:
        return;
    }
    refresh();
}

static LRESULT CALLBACK window_procedure(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == taskbar_created && taskbar_created) {
        // Explorer started again: the icons are gone
        shown[BATTERY_ICON] = shown[SENSORS_ICON] = FALSE;
        refresh();
        return 0;
    }
    switch (message) {
    case WM_TIMER:
        refresh();
        return 0;
    case WM_SETTINGCHANGE:
    case WM_DISPLAYCHANGE:
        // The theme of the taskbar, or the size of the icons
        drawn[BATTERY_ICON][0] = drawn[SENSORS_ICON][0] = L'\0';
        refresh();
        return 0;
    case WM_TRAY_SETTINGS_CHANGED:
        refresh();
        return 0;
    case WM_TRAY:
        switch (LOWORD(lparam)) {
        case WM_CONTEXTMENU:
        case NIN_SELECT:
        case NIN_KEYSELECT:
            show_menu(HIWORD(lparam), (short)LOWORD(wparam), (short)HIWORD(wparam));
            break;
        }
        return 0;
    case WM_DESTROY:
        update_icon(BATTERY_ICON, FALSE);
        update_icon(SENSORS_ICON, FALSE);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE previous, LPSTR command_line, int show) {
    (void)previous;
    (void)command_line;
    (void)show;
    HANDLE instance_mutex = CreateMutexW(NULL, FALSE, L"Local\\MacMulatorTray");
    if (instance_mutex && GetLastError() == ERROR_ALREADY_EXISTS) {
        return 0;
    }

    strings = localized_strings(english, italian, french, german, spanish, portuguese);
    WNDCLASSW window_class = {.lpfnWndProc = window_procedure, .hInstance = instance, .lpszClassName = TRAY_WINDOW_CLASS};
    if (!RegisterClassW(&window_class)) {
        return 1;
    }
    // A hidden top-level window: a message-only one would not get TaskbarCreated
    window = CreateWindowExW(0, TRAY_WINDOW_CLASS, L"MacMulator Tools", WS_OVERLAPPED, 0, 0, 0, 0, NULL, NULL, instance, NULL);
    if (!window) {
        return 1;
    }
    taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
    SetTimer(window, REFRESH_TIMER, REFRESH_MILLISECONDS, NULL);
    refresh();

    MSG message;
    while (GetMessageW(&message, NULL, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return 0;
}
