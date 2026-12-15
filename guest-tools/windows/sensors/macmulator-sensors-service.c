// MacMulator Sensors service: keeps the last snapshot of the sensors of the Mac that runs the VM in
// %ProgramData%\MacMulator Tools\host-sensors, where "macmulator-sensors" shows it and MacMulator Tray reads it for the
// notification area.
//
// A snapshot is a "macmulator-sensors 1" line, key=value lines, and an empty line. MacMulator writes them on a virtio
// serial port, which the virtio-win serial driver shows as \\.\Global\macmulator.sensors. The port is there only if
// MacMulator gave the VM the port when it started it, and the reads end while MacMulator is not connected to it: the
// service opens it again every 2 seconds.
//
// "macmulator-sensors-service.exe --console" runs it in a console, for testing. MACMULATOR_SENSORS_PORT replaces the
// port, MACMULATOR_SENSORS_FILE the file.

#include "sensors.h"

#include <aclapi.h>
#include <sddl.h>
#include <shellapi.h>
#include <stdio.h>
#include <string.h>

#define SERVICE_NAME SENSORS_SERVICE_NAME
#define DEFAULT_PORT L"\\\\.\\Global\\macmulator.sensors"
#define RETRY_MILLISECONDS 2000
#define MAX_LINE 256
// SYSTEM and the administrators write, the users read
#define DIRECTORY_SDDL L"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;FRFX;;;BU)"

static SERVICE_STATUS_HANDLE status_handle;
static SERVICE_STATUS status;
static HANDLE stop_event;
static wchar_t port_path[MAX_PATH] = DEFAULT_PORT;
static wchar_t file_path[MAX_PATH];
static wchar_t temporary_path[MAX_PATH];

static int is_key_character(int c) {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '.' || c == '_';
}

static int is_value_character(int c) {
    return is_key_character(c) || c == '-';
}

// Only keys and values made of known characters get past: a snapshot is data for people and scripts to read
static int is_valid_line(const char *line) {
    const char *equals = strchr(line, '=');
    if (!equals || equals == line) {
        return 0;
    }
    for (const char *c = line; c < equals; c++) {
        if (!is_key_character((unsigned char)*c)) {
            return 0;
        }
    }
    for (const char *c = equals + 1; *c; c++) {
        if (!is_value_character((unsigned char)*c)) {
            return 0;
        }
    }
    return 1;
}

// Only SYSTEM and the administrators may own it: an owner can always change the DACL again
static BOOL is_trusted_owner(PSID owner) {
    return owner && (IsWellKnownSid(owner, WinLocalSystemSid) || IsWellKnownSid(owner, WinBuiltinAdministratorsSid));
}

// A folder that a user made before the service, or a link to somewhere else, could redirect what SYSTEM writes
static BOOL secure_existing_directory(const wchar_t *directory, PACL dacl) {
    HANDLE handle = CreateFileW(directory, READ_CONTROL | WRITE_DAC, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (handle == INVALID_HANDLE_VALUE) {
        return FALSE;
    }
    BY_HANDLE_FILE_INFORMATION information;
    PSID owner = NULL;
    PSECURITY_DESCRIPTOR current = NULL;
    BOOL trusted = GetFileInformationByHandle(handle, &information) &&
                   (information.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) &&
                   !(information.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) &&
                   GetSecurityInfo(handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION, &owner, NULL, NULL, NULL, &current) ==
                       ERROR_SUCCESS &&
                   is_trusted_owner(owner) &&
                   SetSecurityInfo(handle, SE_FILE_OBJECT, DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                                   NULL, NULL, dacl, NULL) == ERROR_SUCCESS;
    LocalFree(current);
    CloseHandle(handle);
    return trusted;
}

// The users must not be able to put their own values in the folder, which they could in %ProgramData%. FALSE when the
// folder cannot be trusted: nothing is published then
static BOOL prepare_directory(void) {
    if (GetEnvironmentVariableW(L"MACMULATOR_SENSORS_FILE", NULL, 0) > 0) {
        return TRUE;
    }
    wchar_t directory[MAX_PATH];
    PSECURITY_DESCRIPTOR descriptor = NULL;
    if (!sensors_directory_path(directory, MAX_PATH) ||
        !ConvertStringSecurityDescriptorToSecurityDescriptorW(DIRECTORY_SDDL, SDDL_REVISION_1, &descriptor, NULL)) {
        return FALSE;
    }
    SECURITY_ATTRIBUTES attributes = {.nLength = sizeof(attributes), .lpSecurityDescriptor = descriptor};
    BOOL trusted = CreateDirectoryW(directory, &attributes);
    if (!trusted && GetLastError() == ERROR_ALREADY_EXISTS) {
        BOOL present = FALSE, defaulted = FALSE;
        PACL dacl = NULL;
        trusted = GetSecurityDescriptorDacl(descriptor, &present, &dacl, &defaulted) && present &&
                  secure_existing_directory(directory, dacl);
    }
    LocalFree(descriptor);
    return trusted;
}

// Written whole and moved in place, so that a reader never sees half of it
static void publish(const char *snapshot, size_t length) {
    HANDLE file = CreateFileW(temporary_path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        return;
    }
    DWORD written = 0;
    BOOL complete = WriteFile(file, snapshot, (DWORD)length, &written, NULL) && written == length;
    CloseHandle(file);
    if (!complete || !MoveFileExW(temporary_path, file_path, MOVEFILE_REPLACE_EXISTING)) {
        DeleteFileW(temporary_path);
    }
}

// Reads snapshots from the port until the reads end, or the service stops
static void read_snapshots(HANDLE port) {
    static char snapshot[SENSORS_MAX_SNAPSHOT];
    size_t snapshot_length = 0;
    char line[MAX_LINE];
    size_t line_length = 0;
    int skipping = 0;
    char buffer[1024];
    OVERLAPPED overlapped = {0};
    overlapped.hEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
    if (!overlapped.hEvent) {
        return;
    }

    for (;;) {
        DWORD count = 0;
        ResetEvent(overlapped.hEvent);
        if (!ReadFile(port, buffer, sizeof(buffer), NULL, &overlapped) && GetLastError() != ERROR_IO_PENDING) {
            break;
        }
        HANDLE events[] = {overlapped.hEvent, stop_event};
        if (WaitForMultipleObjects(2, events, FALSE, INFINITE) != WAIT_OBJECT_0) {
            CancelIoEx(port, &overlapped);
            GetOverlappedResult(port, &overlapped, &count, TRUE);
            break;
        }
        if (!GetOverlappedResult(port, &overlapped, &count, FALSE) || count == 0) {
            break;
        }
        for (DWORD i = 0; i < count; i++) {
            char c = buffer[i];
            if (c == '\r') {
                continue;
            }
            if (c != '\n') {
                if (line_length < MAX_LINE - 1) {
                    line[line_length++] = c;
                } else {
                    skipping = 1;
                }
                continue;
            }
            line[line_length] = '\0';
            if (!skipping) {
                if (strcmp(line, "macmulator-sensors 1") == 0) {
                    snapshot_length = 0;
                } else if (line_length == 0) {
                    if (snapshot_length > 0) {
                        publish(snapshot, snapshot_length);
                        snapshot_length = 0;
                    }
                } else if (is_valid_line(line) && snapshot_length + line_length + 1 <= SENSORS_MAX_SNAPSHOT) {
                    memcpy(snapshot + snapshot_length, line, line_length);
                    snapshot_length += line_length;
                    snapshot[snapshot_length++] = '\n';
                }
            }
            line_length = 0;
            skipping = 0;
        }
    }
    CloseHandle(overlapped.hEvent);
}

static void run(void) {
    if (!prepare_directory()) {
        WaitForSingleObject(stop_event, INFINITE);
        return;
    }
    do {
        HANDLE port = CreateFileW(port_path, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, NULL);
        if (port != INVALID_HANDLE_VALUE) {
            read_snapshots(port);
            CloseHandle(port);
        }
    } while (WaitForSingleObject(stop_event, RETRY_MILLISECONDS) == WAIT_TIMEOUT);
    // Nothing comes any more: old values would be misleading
    DeleteFileW(file_path);
}

static void report(DWORD state) {
    status.dwCurrentState = state;
    status.dwControlsAccepted = state == SERVICE_RUNNING ? SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN : 0;
    status.dwWaitHint = state == SERVICE_RUNNING || state == SERVICE_STOPPED ? 0 : 5000;
    SetServiceStatus(status_handle, &status);
}

static DWORD WINAPI control(DWORD code, DWORD type, LPVOID data, LPVOID context) {
    (void)type;
    (void)data;
    (void)context;
    switch (code) {
    case SERVICE_CONTROL_STOP:
    case SERVICE_CONTROL_SHUTDOWN:
        report(SERVICE_STOP_PENDING);
        SetEvent(stop_event);
        return NO_ERROR;
    case SERVICE_CONTROL_INTERROGATE:
        return NO_ERROR;
    default:
        return ERROR_CALL_NOT_IMPLEMENTED;
    }
}

static void WINAPI service_main(DWORD argc, LPWSTR *argv) {
    (void)argc;
    (void)argv;
    status_handle = RegisterServiceCtrlHandlerExW(SERVICE_NAME, control, NULL);
    if (!status_handle) {
        return;
    }
    status.dwServiceType = SERVICE_WIN32_OWN_PROCESS;
    report(SERVICE_START_PENDING);
    report(SERVICE_RUNNING);
    run();
    report(SERVICE_STOPPED);
}

static BOOL WINAPI console_control(DWORD type) {
    (void)type;
    SetEvent(stop_event);
    return TRUE;
}

int main(void) {
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    stop_event = CreateEventW(NULL, TRUE, FALSE, NULL);
    DWORD length = GetEnvironmentVariableW(L"MACMULATOR_SENSORS_PORT", port_path, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
        wcscpy(port_path, DEFAULT_PORT);
    }
    if (!stop_event || !sensors_file_path(file_path, MAX_PATH) ||
        _snwprintf(temporary_path, MAX_PATH, L"%ls.tmp", file_path) < 0) {
        return 1;
    }
    if (argv && argc > 1 && wcscmp(argv[1], L"--console") == 0) {
        SetConsoleCtrlHandler(console_control, TRUE);
        run();
        return 0;
    }
    SERVICE_TABLE_ENTRYW services[] = {{SERVICE_NAME, service_main}, {NULL, NULL}};
    return StartServiceCtrlDispatcherW(services) ? 0 : (int)GetLastError();
}
