// MacMulator Tools, in the Start menu: a window with a switch for each icon of MacMulator Tray, to show again the ones
// that the user hid, as MacMulator Tools.app does for the menu bar of macOS guests. Where an icon is of no use its switch
// is off and dimmed, with the reason under it.

#include "sensors.h"

#include <stdio.h>
#include <string.h>
#include <wchar.h>

#define WINDOW_CLASS L"MacMulatorTools"
#define REFRESH_TIMER 1
#define REFRESH_MILLISECONDS 1000
#define ID_BATTERY 100
#define ID_SENSORS 101
#define ID_CLOSE 102
#define WIDTH 460

enum {
    S_VERSION,
    S_NOTIFICATION_AREA,
    S_BATTERY_TITLE,
    S_BATTERY_DETAIL,
    S_SENSORS_TITLE,
    S_SENSORS_DETAIL,
    S_SHOWN_BY_WINDOWS,
    S_NOT_IN_THIS_EDITION,
    S_HIDDEN_ICONS,
    S_NOT_SHARED,
    S_CLOSE,
    S_COUNT,
};

static const wchar_t *english[S_COUNT] = {
    L"Version %ls", L"Notification area", L"Battery", L"The battery of the Mac that runs this VM.", L"Sensors",
    L"The temperatures and the fans of the Mac that runs this VM.",
    L"Not needed in this VM: Windows shows a battery of its own.", L"Not available with this edition of MacMulator.",
    (L"Windows may keep new icons among the hidden icons of the taskbar: drag them to the taskbar, or turn them on in "
    L"Settings > Personalization > Taskbar."),
    L"MacMulator is not sending the battery or the sensors of the Mac to this VM.", L"Close",
};

static const wchar_t *italian[S_COUNT] = {
    L"Versione %ls", L"Area di notifica", L"Batteria", L"La batteria del Mac che esegue questa VM.", L"Sensori",
    L"Le temperature e le ventole del Mac che esegue questa VM.",
    L"Non serve in questa VM: Windows mostra già una batteria.", L"Non disponibile con questa edizione di MacMulator.",
    (L"Windows può tenere le nuove icone tra le icone nascoste della barra delle applicazioni: trascinale sulla barra, o "
    L"attivale in Impostazioni > Personalizzazione > Barra delle applicazioni."),
    L"MacMulator non sta inviando la batteria o i sensori del Mac a questa VM.", L"Chiudi",
};

static const wchar_t *french[S_COUNT] = {
    L"Version %ls", L"Zone de notification", L"Batterie", L"La batterie du Mac qui exécute cette VM.", L"Capteurs",
    L"Les températures et les ventilateurs du Mac qui exécute cette VM.",
    L"Inutile dans cette VM : Windows affiche déjà une batterie.", L"Non disponible avec cette édition de MacMulator.",
    (L"Windows peut garder les nouvelles icônes parmi les icônes cachées de la barre des tâches : faites-les glisser sur "
    L"la barre, ou activez-les dans Paramètres > Personnalisation > Barre des tâches."),
    L"MacMulator n’envoie pas la batterie ou les capteurs du Mac à cette VM.", L"Fermer",
};

static const wchar_t *german[S_COUNT] = {
    L"Version %ls", L"Infobereich", L"Batterie", L"Die Batterie des Macs, auf dem diese VM läuft.", L"Sensoren",
    L"Die Temperaturen und Lüfter des Macs, auf dem diese VM läuft.",
    L"In dieser VM nicht nötig: Windows zeigt bereits eine Batterie an.",
    L"Mit dieser Edition von MacMulator nicht verfügbar.",
    (L"Windows kann neue Symbole bei den ausgeblendeten Symbolen der Taskleiste lassen: Ziehen Sie sie auf die Taskleiste "
    L"oder aktivieren Sie sie unter Einstellungen > Personalisierung > Taskleiste."),
    L"MacMulator sendet die Batterie oder die Sensoren des Macs nicht an diese VM.", L"Schließen",
};

static const wchar_t *spanish[S_COUNT] = {
    L"Versión %ls", L"Área de notificación", L"Batería", L"La batería del Mac que ejecuta esta VM.", L"Sensores",
    L"Las temperaturas y los ventiladores del Mac que ejecuta esta VM.",
    L"No es necesario en esta VM: Windows ya muestra una batería.", L"No disponible con esta edición de MacMulator.",
    (L"Windows puede dejar los nuevos iconos entre los iconos ocultos de la barra de tareas: arrástralos a la barra, o "
    L"actívalos en Configuración > Personalización > Barra de tareas."),
    L"MacMulator no está enviando la batería ni los sensores del Mac a esta VM.", L"Cerrar",
};

static const wchar_t *portuguese[S_COUNT] = {
    L"Versão %ls", L"Área de notificação", L"Bateria", L"A bateria do Mac que executa esta VM.", L"Sensores",
    L"As temperaturas e as ventoinhas do Mac que executa esta VM.",
    L"Não é necessário nesta VM: o Windows já mostra uma bateria.", L"Não disponível com esta edição do MacMulator.",
    (L"O Windows pode manter os novos ícones entre os ícones ocultos da barra de tarefas: arraste-os para a barra, ou "
    L"ative-os em Definições > Personalização > Barra de tarefas."),
    L"O MacMulator não está a enviar a bateria nem os sensores do Mac para esta VM.", L"Fechar",
};

typedef enum {
    AVAILABLE,
    SHOWN_BY_WINDOWS,
    NOT_IN_THIS_EDITION,
} Availability;

static const wchar_t **strings = english;
static HINSTANCE instance;
static HWND window, battery_switch, sensors_switch, battery_detail, sensors_detail, hidden_note, shared_note, close_button;
static HWND gray_labels[8];
static int gray_label_count;
static HFONT title_font, section_font, text_font, note_font;
static HICON large_icon;
static wchar_t version[64] = L"?";
static UINT dpi = 96;
static Availability battery_availability = AVAILABLE, sensors_availability = AVAILABLE;
static BOOL shared = TRUE;

static int scaled(int value) {
    return MulDiv(value, (int)dpi, 96);
}

// The VERSION file of the install folder, the one that MacMulator shows: this is in its Sensors folder
static void read_version(void) {
    wchar_t path[MAX_PATH];
    DWORD length = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
        return;
    }
    for (int separators = 0; length > 0 && separators < 2; length--) {
        if (path[length - 1] == L'\\' && ++separators == 2) {
            break;
        }
    }
    if (length == 0 || _snwprintf(path + length, MAX_PATH - length, L"VERSION") < 0) {
        return;
    }
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return;
    }
    char text[64];
    DWORD read = 0;
    if (ReadFile(file, text, sizeof(text) - 1, &read, NULL) && read > 0) {
        while (read > 0 && (text[read - 1] == '\n' || text[read - 1] == '\r' || text[read - 1] == ' ')) {
            read--;
        }
        text[read] = '\0';
        if (read > 0) {
            MultiByteToWideChar(CP_UTF8, 0, text, -1, version, 64);
        }
    }
    CloseHandle(file);
}

static HFONT font(int points, int weight) {
    return CreateFontW(-MulDiv(points, (int)dpi, 72), 0, 0, 0, weight, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                       OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
}

static void make_fonts(void) {
    HFONT fonts[] = {title_font, section_font, text_font, note_font};
    for (size_t i = 0; i < sizeof(fonts) / sizeof(fonts[0]); i++) {
        if (fonts[i]) {
            DeleteObject(fonts[i]);
        }
    }
    title_font = font(15, FW_SEMIBOLD);
    section_font = font(9, FW_SEMIBOLD);
    text_font = font(9, FW_NORMAL);
    note_font = font(8, FW_NORMAL);
    if (large_icon) {
        DestroyIcon(large_icon);
    }
    large_icon = LoadImageW(instance, MAKEINTRESOURCEW(1), IMAGE_ICON, scaled(64), scaled(64), LR_DEFAULTCOLOR);
}

static HWND control(const wchar_t *class_name, const wchar_t *text, DWORD style, int id, HFONT control_font) {
    HWND handle = CreateWindowExW(0, class_name, text, WS_CHILD | WS_VISIBLE | style, 0, 0, 0, 0, window,
                                  (HMENU)(INT_PTR)id, instance, NULL);
    SendMessageW(handle, WM_SETFONT, (WPARAM)control_font, FALSE);
    return handle;
}

static HWND gray_label(const wchar_t *text, HFONT label_font) {
    HWND label = control(L"STATIC", text, SS_LEFT | SS_NOPREFIX, 0, label_font);
    if (gray_label_count < (int)(sizeof(gray_labels) / sizeof(gray_labels[0]))) {
        gray_labels[gray_label_count++] = label;
    }
    return label;
}

static BOOL is_gray(HWND handle) {
    for (int i = 0; i < gray_label_count; i++) {
        if (gray_labels[i] == handle) {
            return TRUE;
        }
    }
    return FALSE;
}

// The height of a text that wraps in a width
static int text_height(HWND handle, int width) {
    wchar_t text[512];
    GetWindowTextW(handle, text, 512);
    HDC dc = GetDC(handle);
    HFONT previous = SelectObject(dc, (HFONT)SendMessageW(handle, WM_GETFONT, 0, 0));
    RECT bounds = {0, 0, width, 0};
    DrawTextW(dc, text, -1, &bounds, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
    SelectObject(dc, previous);
    ReleaseDC(handle, dc);
    return bounds.bottom;
}

static HWND name_label, version_label, section_label;

// Places the controls for the DPI of the window, and returns the height of its content
static int lay_out(void) {
    int margin = scaled(20), width = scaled(WIDTH) - 2 * margin, indent = scaled(20);
    int text_x = margin + scaled(64) + scaled(12);
    MoveWindow(name_label, text_x, margin + scaled(8), width - text_x + margin, scaled(28), FALSE);
    MoveWindow(version_label, text_x, margin + scaled(38), width - text_x + margin, scaled(18), FALSE);
    int y = margin + scaled(64) + scaled(20);
    MoveWindow(section_label, margin, y, width, scaled(18), FALSE);
    y += scaled(26);

    HWND rows[][2] = {{battery_switch, battery_detail}, {sensors_switch, sensors_detail}};
    for (int i = 0; i < 2; i++) {
        MoveWindow(rows[i][0], margin, y, width, scaled(20), FALSE);
        y += scaled(22);
        int height = text_height(rows[i][1], width - indent);
        MoveWindow(rows[i][1], margin + indent, y, width - indent, height, FALSE);
        y += height + scaled(14);
    }
    int height = text_height(hidden_note, width);
    MoveWindow(hidden_note, margin, y, width, height, FALSE);
    y += height + scaled(10);
    if (!shared) {
        height = text_height(shared_note, width);
        MoveWindow(shared_note, margin, y, width, height, FALSE);
        y += height + scaled(10);
    }
    ShowWindow(shared_note, shared ? SW_HIDE : SW_SHOW);
    y += scaled(6);
    MoveWindow(close_button, margin + width - scaled(96), y, scaled(96), scaled(28), FALSE);
    return y + scaled(28) + margin;
}

static void resize(void) {
    int height = lay_out();
    RECT bounds = {0, 0, scaled(WIDTH), height};
    AdjustWindowRectExForDpi(&bounds, (DWORD)GetWindowLongPtrW(window, GWL_STYLE), FALSE,
                             (DWORD)GetWindowLongPtrW(window, GWL_EXSTYLE), dpi);
    SetWindowPos(window, NULL, 0, 0, bounds.right - bounds.left, bounds.bottom - bounds.top, SWP_NOMOVE | SWP_NOZORDER);
    InvalidateRect(window, NULL, TRUE);
}

static void set_fonts(void) {
    SendMessageW(name_label, WM_SETFONT, (WPARAM)title_font, FALSE);
    SendMessageW(version_label, WM_SETFONT, (WPARAM)text_font, FALSE);
    SendMessageW(section_label, WM_SETFONT, (WPARAM)section_font, FALSE);
    SendMessageW(battery_switch, WM_SETFONT, (WPARAM)text_font, FALSE);
    SendMessageW(sensors_switch, WM_SETFONT, (WPARAM)text_font, FALSE);
    SendMessageW(battery_detail, WM_SETFONT, (WPARAM)note_font, FALSE);
    SendMessageW(sensors_detail, WM_SETFONT, (WPARAM)note_font, FALSE);
    SendMessageW(hidden_note, WM_SETFONT, (WPARAM)note_font, FALSE);
    SendMessageW(shared_note, WM_SETFONT, (WPARAM)note_font, FALSE);
    SendMessageW(close_button, WM_SETFONT, (WPARAM)text_font, FALSE);
}

static const wchar_t *detail(Availability availability, int available_detail) {
    switch (availability) {
    case SHOWN_BY_WINDOWS:
        return strings[S_SHOWN_BY_WINDOWS];
    case NOT_IN_THIS_EDITION:
        return strings[S_NOT_IN_THIS_EDITION];
    default:
        return strings[available_detail];
    }
}

// The switches follow the settings, which MacMulator Tray changes too, and the snapshots of the sensors
static void refresh(void) {
    static SensorValues values;
    static Temperature temperatures[SENSORS_MAX_TEMPERATURES];
    Fan fans[SENSORS_MAX_FANS];
    BOOL fresh = sensors_read_fresh(&values);
    BOOL has_sensors = sensors_temperatures(&values, temperatures, SENSORS_MAX_TEMPERATURES) > 0 ||
                       sensors_fans(&values, fans, SENSORS_MAX_FANS) > 0;
    Availability battery_now = windows_has_battery() ? SHOWN_BY_WINDOWS : AVAILABLE;
    // A snapshot without them comes from the App Store flavor, which does not read the SMC
    Availability sensors_now = fresh && !has_sensors ? NOT_IN_THIS_EDITION : AVAILABLE;
    BOOL layout_changed = battery_now != battery_availability || sensors_now != sensors_availability || fresh != shared;
    battery_availability = battery_now;
    sensors_availability = sensors_now;
    shared = fresh;

    SetWindowTextW(battery_detail, detail(battery_availability, S_BATTERY_DETAIL));
    SetWindowTextW(sensors_detail, detail(sensors_availability, S_SENSORS_DETAIL));
    EnableWindow(battery_switch, battery_availability == AVAILABLE);
    EnableWindow(sensors_switch, sensors_availability == AVAILABLE);
    BOOL battery_shown = battery_availability == AVAILABLE && !settings_get(SETTING_HIDE_BATTERY, 0);
    BOOL sensors_shown = sensors_availability == AVAILABLE && !settings_get(SETTING_HIDE_SENSORS, 0);
    SendMessageW(battery_switch, BM_SETCHECK, battery_shown ? BST_CHECKED : BST_UNCHECKED, 0);
    SendMessageW(sensors_switch, BM_SETCHECK, sensors_shown ? BST_CHECKED : BST_UNCHECKED, 0);
    if (layout_changed) {
        resize();
    }
}

// MacMulator Tray, from the same folder, unless it runs: it only starts at logon, and the user may have ended it
static void start_tray(void) {
    HWND tray = FindWindowW(TRAY_WINDOW_CLASS, NULL);
    if (tray) {
        PostMessageW(tray, WM_TRAY_SETTINGS_CHANGED, 0, 0);
        return;
    }
    wchar_t path[MAX_PATH];
    DWORD length = GetModuleFileNameW(NULL, path, MAX_PATH);
    wchar_t *separator = length > 0 && length < MAX_PATH ? wcsrchr(path, L'\\') : NULL;
    if (!separator || _snwprintf(separator + 1, MAX_PATH - (size_t)(separator + 1 - path), L"macmulator-tray.exe") < 0) {
        return;
    }
    STARTUPINFOW startup = {.cb = sizeof(startup)};
    PROCESS_INFORMATION process;
    if (CreateProcessW(path, NULL, NULL, NULL, FALSE, 0, NULL, NULL, &startup, &process)) {
        CloseHandle(process.hThread);
        CloseHandle(process.hProcess);
    }
}

static void toggled(HWND toggle) {
    BOOL shown = SendMessageW(toggle, BM_GETCHECK, 0, 0) == BST_CHECKED;
    settings_set(toggle == battery_switch ? SETTING_HIDE_BATTERY : SETTING_HIDE_SENSORS, !shown);
    start_tray();
}

static void create_controls(void) {
    wchar_t text[96];
    _snwprintf(text, 96, strings[S_VERSION], version);
    text[95] = L'\0';
    name_label = control(L"STATIC", L"MacMulator Tools", SS_LEFT | SS_NOPREFIX, 0, title_font);
    version_label = gray_label(text, text_font);
    section_label = control(L"STATIC", strings[S_NOTIFICATION_AREA], SS_LEFT | SS_NOPREFIX, 0, section_font);
    battery_switch = control(L"BUTTON", strings[S_BATTERY_TITLE], BS_AUTOCHECKBOX | WS_TABSTOP, ID_BATTERY, text_font);
    battery_detail = gray_label(strings[S_BATTERY_DETAIL], note_font);
    sensors_switch = control(L"BUTTON", strings[S_SENSORS_TITLE], BS_AUTOCHECKBOX | WS_TABSTOP, ID_SENSORS, text_font);
    sensors_detail = gray_label(strings[S_SENSORS_DETAIL], note_font);
    hidden_note = gray_label(strings[S_HIDDEN_ICONS], note_font);
    shared_note = gray_label(strings[S_NOT_SHARED], note_font);
    close_button = control(L"BUTTON", strings[S_CLOSE], BS_DEFPUSHBUTTON | WS_TABSTOP, ID_CLOSE, text_font);
}

static LRESULT CALLBACK window_procedure(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    switch (message) {
    case WM_PAINT: {
        PAINTSTRUCT paint;
        HDC dc = BeginPaint(hwnd, &paint);
        if (large_icon) {
            DrawIconEx(dc, scaled(20), scaled(20), large_icon, scaled(64), scaled(64), 0, NULL, DI_NORMAL);
        }
        EndPaint(hwnd, &paint);
        return 0;
    }
    case WM_CTLCOLORSTATIC: {
        HDC dc = (HDC)wparam;
        SetBkColor(dc, GetSysColor(COLOR_WINDOW));
        SetTextColor(dc, GetSysColor(is_gray((HWND)lparam) ? COLOR_GRAYTEXT : COLOR_WINDOWTEXT));
        return (LRESULT)GetSysColorBrush(COLOR_WINDOW);
    }
    case WM_COMMAND:
        switch (LOWORD(wparam)) {
        case ID_BATTERY:
        case ID_SENSORS:
            if (HIWORD(wparam) == BN_CLICKED) {
                toggled((HWND)lparam);
            }
            return 0;
        case ID_CLOSE:
        case IDCANCEL:
            DestroyWindow(hwnd);
            return 0;
        }
        break;
    case WM_TIMER:
        refresh();
        return 0;
    case WM_DPICHANGED: {
        dpi = HIWORD(wparam);
        make_fonts();
        set_fonts();
        const RECT *suggested = (const RECT *)lparam;
        SetWindowPos(hwnd, NULL, suggested->left, suggested->top, 0, 0, SWP_NOSIZE | SWP_NOZORDER);
        resize();
        return 0;
    }
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

int WINAPI WinMain(HINSTANCE current, HINSTANCE previous, LPSTR command_line, int show) {
    (void)previous;
    (void)command_line;
    instance = current;
    // One window: the Start menu brings it to the front again
    HWND running = FindWindowW(WINDOW_CLASS, NULL);
    if (running) {
        ShowWindow(running, SW_RESTORE);
        SetForegroundWindow(running);
        return 0;
    }
    strings = localized_strings(english, italian, french, german, spanish, portuguese);
    read_version();

    WNDCLASSEXW window_class = {
        .cbSize = sizeof(window_class),
        .lpfnWndProc = window_procedure,
        .hInstance = instance,
        .hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW),
        .hbrBackground = (HBRUSH)(COLOR_WINDOW + 1),
        .lpszClassName = WINDOW_CLASS,
        .hIcon = LoadImageW(instance, MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXICON),
                            GetSystemMetrics(SM_CYICON), LR_DEFAULTCOLOR),
        .hIconSm = LoadImageW(instance, MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXSMICON),
                              GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR),
    };
    if (!RegisterClassExW(&window_class)) {
        return 1;
    }
    window = CreateWindowExW(0, WINDOW_CLASS, L"MacMulator Tools", WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX,
                             CW_USEDEFAULT, CW_USEDEFAULT, 100, 100, NULL, NULL, instance, NULL);
    if (!window) {
        return 1;
    }
    // Opened because the icons are missing, maybe: the service may have stopped
    sensors_service_ensure_running();
    dpi = GetDpiForWindow(window);
    make_fonts();
    create_controls();
    refresh();
    resize();

    // In the middle of the screen of the mouse
    RECT bounds;
    GetWindowRect(window, &bounds);
    POINT cursor;
    GetCursorPos(&cursor);
    MONITORINFO monitor = {.cbSize = sizeof(monitor)};
    if (GetMonitorInfoW(MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY), &monitor)) {
        int x = (monitor.rcWork.left + monitor.rcWork.right - (bounds.right - bounds.left)) / 2;
        int y = (monitor.rcWork.top + monitor.rcWork.bottom - (bounds.bottom - bounds.top)) / 2;
        SetWindowPos(window, NULL, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER);
    }
    SetTimer(window, REFRESH_TIMER, REFRESH_MILLISECONDS, NULL);
    ShowWindow(window, show);
    UpdateWindow(window);

    MSG message;
    while (GetMessageW(&message, NULL, 0, 0) > 0) {
        if (!IsDialogMessageW(window, &message)) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    return 0;
}
