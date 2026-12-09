// MacMulator Tools agent: answers every connection on vsock port 19789 (MACMULATOR_TOOLS_VSOCK_PORT, "MM") with the
// version of the installed tools, which MacMulator reads to tell whether they are missing or outdated. Apple VMs have
// no guest agent, and launchd can't listen on vsock sockets itself.

#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/vsock.h>
#include <unistd.h>

#define PORT 19789
#define VERSION_FILE "/Library/Application Support/MacMulator Tools/VERSION"

int main(void) {
    signal(SIGPIPE, SIG_IGN);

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
        // Read at every connection: an update of the tools changes the file
        char version[256];
        size_t length = 0;
        FILE *file = fopen(VERSION_FILE, "r");
        if (file) {
            length = fread(version, 1, sizeof(version), file);
            fclose(file);
        }
        if (length > 0) {
            write(connection, version, length);
        }
        close(connection);
    }
}
