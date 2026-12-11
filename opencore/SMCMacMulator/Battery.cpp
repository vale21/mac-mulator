#include "Battery.hpp"

#include <Headers/kern_time.hpp>
#include <IOKit/battery/AppleSmartBatteryCommands.h>
#include <IOKit/pwr_mgt/IOPMpowerState.h>

// MARK: The last values of the agent

// The agent sends every 5 seconds. This time does not advance while the VM sleeps
static constexpr uint64_t BatteryStaleNs = 60ULL * 1000 * 1000 * 1000;
static constexpr uint16_t UnknownMinutes = 0xFFFF;

static IOSimpleLock *batteryLock;
static BatteryRecord lastBattery;
static uint64_t lastBatteryNs;

bool Battery::init() {
	if (!batteryLock)
		batteryLock = IOSimpleLockAlloc();
	return batteryLock != nullptr;
}

bool Battery::set(const BatteryRecord &record) {
	if (record.version != BatteryRecord::Version)
		return false;
	if ((record.flags & BatteryRecord::Present) &&
		(record.fullCapacity == 0 || record.designCapacity == 0 || record.remainingCapacity > record.fullCapacity))
		return false;
	auto now = getCurrentTimeNs();
	IOSimpleLockLock(batteryLock);
	// A Mac does not lose its battery: without one these are the values of before, until they are too old
	if (record.flags & BatteryRecord::Present) {
		lastBattery = record;
		lastBatteryNs = now;
	}
	IOSimpleLockUnlock(batteryLock);
	return true;
}

BatteryRecord Battery::get() {
	auto now = getCurrentTimeNs();
	IOSimpleLockLock(batteryLock);
	auto battery = lastBattery;
	auto age = now > lastBatteryNs ? now - lastBatteryNs : 0;
	IOSimpleLockUnlock(batteryLock);
	if (age > BatteryStaleNs) {
		// powerd never forgets a battery that was there: it keeps its last charge, but an old "discharging" must not make
		// the VM sleep or shut down
		battery.flags = BatteryRecord::Present | BatteryRecord::OnAC;
		battery.current = 0;
	}
	return battery;
}

uint16_t Battery::status(const BatteryRecord &battery) {
	if (!(battery.flags & BatteryRecord::Present))
		return 0;
	uint16_t value = kBInitializedStatusBit;
	if (!(battery.flags & BatteryRecord::OnAC))
		value |= kBDischargingStatusBit;
	if (battery.flags & BatteryRecord::Full)
		value |= kBFullyChargedStatusBit | kBTerminateChargeAlarmBit;
	return value;
}

// MARK: The SMC keys

class EXPORT BatteryKeyValue : public VirtualSMCValue {
	SMC_KEY key;

	void setWord(uint16_t value) {
		data[0] = value >> 8;
		data[1] = value & 0xFF;
	}

protected:
	// With a spin lock held
	SMC_RESULT readAccess() override {
		auto battery = Battery::get();
		bool present = battery.flags & BatteryRecord::Present;
		bool onAC = battery.flags & BatteryRecord::OnAC;
		bool charging = battery.flags & BatteryRecord::Charging;
		switch (key) {
			case SMC_MAKE_IDENTIFIER('A','C','E','N'):
			case SMC_MAKE_IDENTIFIER('A','C','F','P'):
			case SMC_MAKE_IDENTIFIER('A','C','I','N'):
				data[0] = onAC;
				break;
			case SMC_MAKE_IDENTIFIER('A','C','I','D'): {
				// An adapter without details, as in SMCBatteryManager
				static constexpr uint8_t adapter[] {0xba, 0xbe, 0x3c, 0x45, 0xc0, 0x03, 0x10, 0x43};
				for (size_t i = 0; i < sizeof(adapter); i++)
					data[i] = onAC ? adapter[i] : 0;
				break;
			}
			case SMC_MAKE_IDENTIFIER('B','0','A','C'): setWord(battery.current); break;
			case SMC_MAKE_IDENTIFIER('B','0','A','V'): setWord(battery.voltage); break;
			case SMC_MAKE_IDENTIFIER('B','C','1','V'): setWord(battery.voltage / 3); break;
			case SMC_MAKE_IDENTIFIER('B','0','C','T'): setWord(battery.cycles); break;
			case SMC_MAKE_IDENTIFIER('B','0','F','C'): setWord(battery.fullCapacity); break;
			case SMC_MAKE_IDENTIFIER('B','0','R','M'): setWord(battery.remainingCapacity); break;
			case SMC_MAKE_IDENTIFIER('B','0','S','t'): setWord(Battery::status(battery)); break;
			case SMC_MAKE_IDENTIFIER('B','0','T','F'): setWord(charging ? battery.minutesToFull : UnknownMinutes); break;
			case SMC_MAKE_IDENTIFIER('B','0','P','S'): setWord(0); break;
			case SMC_MAKE_IDENTIFIER('B','A','T','P'): data[0] = !onAC; break;
			case SMC_MAKE_IDENTIFIER('B','B','A','D'): data[0] = 0; break;
			case SMC_MAKE_IDENTIFIER('B','0','B','I'):
			case SMC_MAKE_IDENTIFIER('B','B','I','N'):
				data[0] = present;
				break;
			case SMC_MAKE_IDENTIFIER('B','F','C','L'): data[0] = 100; break;
			case SMC_MAKE_IDENTIFIER('B','N','u','m'): data[0] = 1; break;
			case SMC_MAKE_IDENTIFIER('B','R','S','C'):
				setWord(battery.fullCapacity ? battery.remainingCapacity * 100U / battery.fullCapacity : 0);
				break;
			case SMC_MAKE_IDENTIFIER('B','S','I','n'):
				// Battery OK, AC present, charging
				data[0] = 64 | (onAC ? 2 : 0) | (charging ? 1 : 0);
				break;
			case SMC_MAKE_IDENTIFIER('C','H','B','I'): setWord(charging && battery.current > 0 ? battery.current : 0); break;
			case SMC_MAKE_IDENTIFIER('C','H','B','V'): setWord(charging ? battery.voltage : 0); break;
			case SMC_MAKE_IDENTIFIER('C','H','L','C'): data[0] = battery.flags & BatteryRecord::Full ? 2 : 1; break;
			default: return SmcNotFound;
		}
		return SmcSuccess;
	}

public:
	explicit BatteryKeyValue(SMC_KEY key) : key(key) {}
};

bool Battery::addKeys(VirtualSMCAPI::Plugin &plugin) {
	static constexpr SMC_KEY_ATTRIBUTES Read = SMC_KEY_ATTRIBUTE_READ;
	// macOS may write these: the value that it reads stays the one of the battery
	static constexpr SMC_KEY_ATTRIBUTES Write = SMC_KEY_ATTRIBUTE_READ | SMC_KEY_ATTRIBUTE_WRITE;
	static constexpr SMC_KEY_ATTRIBUTES PrivateWrite = Write | SMC_KEY_ATTRIBUTE_PRIVATE_WRITE;
	static constexpr struct {
		SMC_KEY key;
		SMC_KEY_TYPE type;
		SMC_DATA_SIZE size;
		SMC_KEY_ATTRIBUTES attributes;
	} keys[] {
		{SMC_MAKE_IDENTIFIER('A','C','E','N'), SmcKeyTypeUint8, 1, Read},
		{SMC_MAKE_IDENTIFIER('A','C','F','P'), SmcKeyTypeFlag, 1, Read},
		{SMC_MAKE_IDENTIFIER('A','C','I','D'), SmcKeyTypeCh8s, 8, Read},
		{SMC_MAKE_IDENTIFIER('A','C','I','N'), SmcKeyTypeFlag, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','0','A','C'), SmcKeyTypeSint16, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','A','V'), SmcKeyTypeUint16, 2, Read},
		{SMC_MAKE_IDENTIFIER('B','0','B','I'), SmcKeyTypeUint8, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','0','C','T'), SmcKeyTypeUint16, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','F','C'), SmcKeyTypeUint16, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','P','S'), SmcKeyTypeHex, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','R','M'), SmcKeyTypeUint16, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','S','t'), SmcKeyTypeHex, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','0','T','F'), SmcKeyTypeUint16, 2, Read},
		{SMC_MAKE_IDENTIFIER('B','A','T','P'), SmcKeyTypeFlag, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','B','A','D'), SmcKeyTypeFlag, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','B','I','N'), SmcKeyTypeFlag, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','C','1','V'), SmcKeyTypeUint16, 2, Read},
		{SMC_MAKE_IDENTIFIER('B','F','C','L'), SmcKeyTypeUint8, 1, Write},
		{SMC_MAKE_IDENTIFIER('B','N','u','m'), SmcKeyTypeUint8, 1, Read},
		{SMC_MAKE_IDENTIFIER('B','R','S','C'), SmcKeyTypeUint16, 2, PrivateWrite},
		{SMC_MAKE_IDENTIFIER('B','S','I','n'), SmcKeyTypeUint8, 1, Read},
		{SMC_MAKE_IDENTIFIER('C','H','B','I'), SmcKeyTypeUint16, 2, Read},
		{SMC_MAKE_IDENTIFIER('C','H','B','V'), SmcKeyTypeUint16, 2, Read},
		{SMC_MAKE_IDENTIFIER('C','H','L','C'), SmcKeyTypeUint8, 1, Read},
	};
	for (auto &entry : keys) {
		auto value = new BatteryKeyValue(entry.key);
		// Both free the value if they fail
		if (!value || !VirtualSMCAPI::valueWithData(nullptr, entry.size, entry.type, value, entry.attributes) ||
			!VirtualSMCAPI::addKey(entry.key, plugin.data, value))
			return false;
	}
	return true;
}

// MARK: The SMBus controller

OSDefineMetaClassAndStructors(SMCMacMulatorBatteryBus, IOSMBusController)

// Answers go out from the timer, as a real bus is never done when startRequest returns
static constexpr uint32_t AnswerMs = 1;
static constexpr uint32_t CheckMs = 5000;

static IOPMPowerState powerStates[] {
	{1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
	{1, kIOPMPowerOn, kIOPMPowerOn, kIOPMPowerOn, 0, 0, 0, 0, 0, 0, 0, 0}
};

bool SMCMacMulatorBatteryBus::start(IOService *provider) {
	workLoop = IOWorkLoop::workLoop();
	requests = OSArray::withCapacity(4);
	timer = IOTimerEventSource::timerEventSource(this, [](OSObject *owner, IOTimerEventSource *) {
		if (auto self = OSDynamicCast(SMCMacMulatorBatteryBus, owner))
			self->handleTimer();
	});
	// On failure these stay allocated: it happens once, and the parent may already use them
	if (!workLoop || !requests || !timer || workLoop->addEventSource(timer) != kIOReturnSuccess)
		return false;
	if (!IOSMBusController::start(provider)) {
		SYSLOG("macmulator", "the SMBus controller did not start");
		return false;
	}
	notified = Battery::get();

	PMinit();
	provider->joinPMtree(this);
	registerPowerDriver(this, powerStates, arrsize(powerStates));

	// What AppleSmartBatteryManager matches
	setProperty("IOSMBusSmartBatteryManager", kOSBooleanTrue);
	setProperty("_SBS", 1, 32);
	registerService();
	timer->setTimeoutMS(CheckMs);
	return true;
}

IOReturn SMCMacMulatorBatteryBus::setPowerState(unsigned long, IOService *) {
	return kIOPMAckImplied;
}

void SMCMacMulatorBatteryBus::batteryChanged() {
	timer->setTimeoutMS(AnswerMs);
}

static void setWord(IOSMBusTransaction *transaction, uint16_t value) {
	transaction->receiveDataCount = sizeof(value);
	lilu_os_memcpy(transaction->receiveData, &value, sizeof(value));
}

static void setText(IOSMBusTransaction *transaction, const char *text) {
	transaction->receiveDataCount = kSMBusMaximumDataSize;
	bzero(transaction->receiveData, kSMBusMaximumDataSize);
	lilu_os_memcpy(transaction->receiveData, text, min(strlen(text), kSMBusMaximumDataSize - 1));
}

void SMCMacMulatorBatteryBus::answerWord(IOSMBusTransaction *transaction, const BatteryRecord &battery) {
	bool present = battery.flags & BatteryRecord::Present;
	bool onAC = battery.flags & BatteryRecord::OnAC;
	bool charging = battery.flags & BatteryRecord::Charging;
	if (transaction->address == kSMBusManagerAddr) {
		if (transaction->command == kMStateContCmd)
			setWord(transaction, onAC ? kMACPresentBit : 0);
		else if (transaction->command == kMStateCmd)
			setWord(transaction, (present ? kMPresentBatt_A_Bit : 0) | (charging ? kMChargingBatt_A_Bit : 0));
		return;
	}
	if (transaction->address != kSMBusBatteryAddr)
		return;
	switch (transaction->command) {
		case kBBatteryStatusCmd: setWord(transaction, Battery::status(battery)); break;
		// Asked for the failure and operation status: no failure
		case kBManufacturerAccessCmd: setWord(transaction, 0); break;
		case kBMaxErrorCmd: setWord(transaction, 0); break;
		case kBPackReserveCmd: setWord(transaction, 200); break;
		case kBDesignCycleCount9CCmd: setWord(transaction, 1000); break;
		case kBReadCellVoltage1Cmd:
		case kBReadCellVoltage2Cmd:
		case kBReadCellVoltage3Cmd: setWord(transaction, battery.voltage / 3); break;
		case kBReadCellVoltage4Cmd: setWord(transaction, 0); break;
		case kBCurrentCmd:
		case kBAverageCurrentCmd: setWord(transaction, battery.current); break;
		case kBVoltageCmd: setWord(transaction, battery.voltage); break;
		case kBTemperatureCmd: setWord(transaction, battery.temperature); break;
		case kBRemainingCapacityCmd: setWord(transaction, battery.remainingCapacity); break;
		case kBFullChargeCapacityCmd: setWord(transaction, battery.fullCapacity); break;
		case kBDesignCapacityCmd: setWord(transaction, battery.designCapacity); break;
		case kBCycleCountCmd: setWord(transaction, battery.cycles); break;
		case kBRunTimeToEmptyCmd:
		case kBAverageTimeToEmptyCmd: setWord(transaction, onAC ? UnknownMinutes : battery.minutesToEmpty); break;
		case kBAverageTimeToFullCmd: setWord(transaction, charging ? battery.minutesToFull : UnknownMinutes); break;
		// Unknown: the Mac does not tell them
		case kBManufactureDateCmd:
		case kBSerialNumberCmd: setWord(transaction, 0); break;
		// An error would only make macOS ask again
		default: break;
	}
}

void SMCMacMulatorBatteryBus::answerBlock(IOSMBusTransaction *transaction) {
	if (transaction->address != kSMBusBatteryAddr)
		return;
	switch (transaction->command) {
		case kBManufacturerNameCmd: setText(transaction, "MacMulator"); break;
		case kBDeviceNameCmd: setText(transaction, "Battery of the Mac"); break;
		case kBAppleHardwareSerialCmd: setText(transaction, "MACMULATOR"); break;
		case kBManufacturerDataCmd:
			// Lot codes, firmware, hardware and cell revisions: 5 words
			transaction->receiveDataCount = 10;
			bzero(transaction->receiveData, 10);
			break;
		default: break;
	}
}

// Called in the command gate of the controller
IOSMBusStatus SMCMacMulatorBatteryBus::startRequest(IOSMBusRequest *request) {
	auto result = IOSMBusController::startRequest(request);
	if (result != kIOSMBusStatusOK)
		return result;
	if (auto transaction = request->transaction) {
		transaction->status = kIOSMBusStatusOK;
		if (transaction->protocol == kIOSMBusProtocolReadWord)
			answerWord(transaction, Battery::get());
		else if (transaction->protocol == kIOSMBusProtocolReadBlock)
			answerBlock(transaction);
	}
	if (!requests->setObject(request))
		return kIOSMBusStatusUnknownFailure;
	timer->setTimeoutMS(AnswerMs);
	return result;
}

void SMCMacMulatorBatteryBus::handleTimer() {
	// Only the ones that are there: completing a request may start the next
	for (auto count = requests->getCount(); count > 0; count--) {
		auto request = OSDynamicCast(IOSMBusRequest, requests->getObject(0));
		// The controller has its own reference, that completeRequest releases
		requests->removeObject(0);
		if (request)
			completeRequest(request);
	}
	timer->setTimeoutMS(requests->getCount() > 0 ? AnswerMs : CheckMs);

	// AppleSmartBatteryManager asks by itself only once in a while
	auto battery = Battery::get();
	if (battery.flags != notified.flags || battery.remainingCapacity != notified.remainingCapacity) {
		notified = battery;
		uint8_t message[] {kBMessageStatusCmd, static_cast<uint8_t>(battery.flags & BatteryRecord::Present ? 1 : 0)};
		messageClients(kIOMessageSMBusAlarm, message, sizeof(message));
	}
}
