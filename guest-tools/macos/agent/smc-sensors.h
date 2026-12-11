// Gives the temperatures and the fans of the Mac to the SMC of the VM, where the apps that show them look, and the
// battery to its kernel, where macOS looks.
//
// Only with SMC_SENSORS, which build.sh sets for the Enthusiast flavor of MacMulator, and only of use in Intel Qemu VMs:
// the values go to SMCMacMulator (opencore/SMCMacMulator), a plugin of VirtualSMC that OpenCore loads there.

#ifndef SMC_SENSORS_H
#define SMC_SENSORS_H

#ifdef SMC_SENSORS

#include <stddef.h>

// The key=value lines of a snapshot
void smc_sensors_update(const char *snapshot, size_t length);
void smc_battery_update(const char *snapshot, size_t length);

#else

#define smc_sensors_update(snapshot, length) ((void)0)
#define smc_battery_update(snapshot, length) ((void)0)

#endif

#endif
