// MacMulator Tools sensors agent: keeps the last snapshot of the sensors of the Mac that runs the VM in
// /var/run/macmulator-host-sensors, where "macmulator-sensors" shows it
// and MacMulator Battery reads the battery for the menu bar. In the tools of the Enthusiast flavor, in
// Intel Qemu VMs, it also gives the temperatures and the fans to the SMC and the battery to the kernel (smc-sensors.h).
//
// A snapshot is a "macmulator-sensors 1" line, key=value lines, and an empty line. How it arrives depends on the VM:
//  - Apple VMs (hw.model VirtualMac*): MacMulator connects to vsock port 19795 ("MS"), which this listens on.
//  - Qemu VMs: MacMulator writes on a virtio serial port, which macOS (AppleVirtIOConsole) shows as a serial device,
//    /dev/cu.macmulator.sensors. It does not depend on the network of the VM.
// MACMULATOR_SENSORS_PORT makes it read that device in any VM, and MACMULATOR_SENSORS_FILE changes the file: both are
// for testing.

#include "smc-sensors.h"

#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/vsock.h>
#include <termios.h>
#include <unistd.h>

#define PORT 19795
#define DEFAULT_PORT_DEVICE "/dev/cu.macmulator.sensors"
#define DEFAULT_FILE "/var/run/macmulator-host-sensors"
#define MAX_LINE 256
#define MAX_SNAPSHOT 16384
#define RETRY_SECONDS 5

static const char *snapshot_file = DEFAULT_FILE;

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

// Written whole and moved in place, so that a reader never sees half of it
static void publish(const char *snapshot, size_t length) {
    char temporary[1024];
    if (snprintf(temporary, sizeof(temporary), "%s.tmp", snapshot_file) >= (int)sizeof(temporary)) {
        return;
    }
    FILE *file = fopen(temporary, "w");
    if (!file) {
        return;
    }
    fwrite(snapshot, 1, length, file);
    fchmod(fileno(file), 0644);
    if (fclose(file) == 0) {
        rename(temporary, snapshot_file);
    } else {
        unlink(temporary);
    }
}

// Reads snapshots from the connection until it ends
static void read_snapshots(int connection) {
    char snapshot[MAX_SNAPSHOT];
    size_t snapshot_length = 0;
    char line[MAX_LINE];
    size_t line_length = 0;
    int skipping = 0;
    char buffer[1024];

    for (;;) {
        ssize_t count = read(connection, buffer, sizeof(buffer));
        if (count <= 0) {
            return;
        }
        for (ssize_t i = 0; i < count; i++) {
            char c = buffer[i];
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
                        smc_sensors_update(snapshot, snapshot_length);
                        smc_battery_update(snapshot, snapshot_length);
                        snapshot_length = 0;
                    }
                } else if (is_valid_line(line) && snapshot_length + line_length + 1 <= MAX_SNAPSHOT) {
                    memcpy(snapshot + snapshot_length, line, line_length);
                    snapshot_length += line_length;
                    snapshot[snapshot_length++] = '\n';
                }
            }
            line_length = 0;
            skipping = 0;
        }
    }
}

static void *serve(void *argument) {
    int connection = (int)(intptr_t)argument;
    read_snapshots(connection);
    close(connection);
    return NULL;
}

static int is_apple_vm(void) {
    char model[64] = {0};
    size_t size = sizeof(model) - 1;
    return sysctlbyname("hw.model", model, &size, NULL, 0) == 0 && strncmp(model, "VirtualMac", 10) == 0;
}

static int listen_on_vsock(void) {
    int listener = socket(AF_VSOCK, SOCK_STREAM, 0);
    if (listener < 0) {
        perror("socket");
        return 1;
    }
    struct sockaddr_vm address;
    memset(&address, 0, sizeof(address));
    address.svm_len = sizeof(address);
    address.svm_family = AF_VSOCK;
    address.svm_cid = VMADDR_CID_ANY;
    address.svm_port = PORT;
    if (bind(listener, (struct sockaddr *)&address, sizeof(address)) < 0 || listen(listener, 4) < 0) {
        perror("bind");
        return 1;
    }
    for (;;) {
        int connection = accept(listener, NULL, NULL);
        if (connection < 0) {
            continue;
        }
        pthread_t thread;
        if (pthread_create(&thread, NULL, serve, (void *)(intptr_t)connection) == 0) {
            pthread_detach(thread);
        } else {
            close(connection);
        }
    }
}

// The device is there only if MacMulator gave the VM the port, when it started it
static int read_serial_port(const char *path) {
    int reported = 0;
    for (;;) {
        int port = open(path, O_RDWR | O_NOCTTY);
        if (port >= 0) {
            // Raw, or the terminal would send back to the Mac all that it gets, and change the line ends
            struct termios options;
            if (tcgetattr(port, &options) == 0) {
                cfmakeraw(&options);
                options.c_cflag |= CLOCAL | CREAD;
                options.c_cc[VMIN] = 1;
                options.c_cc[VTIME] = 0;
                tcsetattr(port, TCSANOW, &options);
            }
            reported = 0;
            read_snapshots(port);
            close(port);
        } else if (!reported) {
            perror(path);
            reported = 1;
        }
        sleep(RETRY_SECONDS);
    }
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    const char *file = getenv("MACMULATOR_SENSORS_FILE");
    if (file && *file) {
        snapshot_file = file;
    }
    const char *port = getenv("MACMULATOR_SENSORS_PORT");
    if (port && *port) {
        return read_serial_port(port);
    }
    return is_apple_vm() ? listen_on_vsock() : read_serial_port(DEFAULT_PORT_DEVICE);
}
