// The battery of the Mac, as a battery of the guest.
//
// macOS only believes in a battery of the kernel: powerd takes "on battery" or "on AC" from it, and System Information
// and System Settings read it from the AppleSmartBattery service. So this emulates what Intel Macs had, a battery on an
// SMBus controller: AppleSmartBatteryManager, the driver of Apple, finds BatteryBus and makes the AppleSmartBattery.
// The method, the answers to its commands and the SMC keys follow SMCBatteryManager of VirtualSMC (Copyright (c) 2018
// usrsse2, BSD-3-Clause), which does it for ACPI batteries.

#ifndef BATTERY_HPP
#define BATTERY_HPP

#include <Headers/kern_util.hpp>
#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/IOTimerEventSource.h>
#include <IOKit/IOWorkLoop.h>
#include <IOKit/IOSMBusController.h>
#include <VirtualSMCSDK/kern_vsmcapi.hpp>

// The "Battery" property that the agent sets, in guest-tools/macos/agent/smc-sensors.c too
struct BatteryRecord {
	static constexpr uint16_t Version = 1;
	static constexpr uint16_t Present = 1;
	static constexpr uint16_t OnAC = 2;
	static constexpr uint16_t Charging = 4;
	static constexpr uint16_t Full = 8;

	uint16_t version;
	uint16_t flags;
	uint16_t voltage;           // mV
	int16_t current;            // mA, negative when it discharges
	uint16_t remainingCapacity; // mAh
	uint16_t fullCapacity;      // mAh
	uint16_t designCapacity;    // mAh
	uint16_t cycles;
	uint16_t temperature;       // Tenths of kelvin
	uint16_t minutesToEmpty;    // 0xFFFF: unknown
	uint16_t minutesToFull;     // 0xFFFF: unknown
};
static_assert(sizeof(BatteryRecord) == 22, "Must be the one of the agent");

namespace Battery {
	bool init();
	// Returns false if the values make no sense
	bool set(const BatteryRecord &record);
	// What to show now: on AC with the last charge, if the Mac stopped sending it
	BatteryRecord get();
	// The word that the battery gives as its status
	uint16_t status(const BatteryRecord &record);
	bool addKeys(VirtualSMCAPI::Plugin &plugin);
}

class EXPORT SMCMacMulatorBatteryBus : public IOSMBusController {
	OSDeclareDefaultStructors(SMCMacMulatorBatteryBus)

	IOWorkLoop *workLoop {nullptr};
	IOTimerEventSource *timer {nullptr};
	OSArray *requests {nullptr};
	BatteryRecord notified {};

	void handleTimer();
	void answerWord(IOSMBusTransaction *transaction, const BatteryRecord &battery);
	void answerBlock(IOSMBusTransaction *transaction);

public:
	bool start(IOService *provider) override;
	IOReturn setPowerState(unsigned long state, IOService *device) override;
	// Makes the timer tell AppleSmartBatteryManager if something changed
	void batteryChanged();

protected:
	IOWorkLoop *getWorkLoop() const override { return workLoop; }
	IOSMBusStatus startRequest(IOSMBusRequest *request) override;
};

#endif
