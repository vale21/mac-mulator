// SMCMacMulator: gives the temperatures and the fans of the Mac that runs the VM to the SMC of an Intel macOS guest, and
// its battery (Battery.hpp).
//
// It is a plugin of VirtualSMC, which OpenCore loads with it in the Qemu VMs of the Enthusiast flavor. The sensors agent
// of MacMulator Tools (guest-tools/macos/agent/smc-sensors.c) gets the values from MacMulator and sets them here, as
// the "Sensors" property of this service: records of 6 bytes, the 4 characters of an SMC key and the 2 bytes of its
// value in the format of the SMC. The "Battery" property is a BatteryRecord.
//
// Rules of VirtualSMC that shape this code:
//  - the keys of a plugin can't change after it is submitted, so they are submitted when the agent first sends them, and
//    the few that may come later go in other plugins;
//  - replacing a key of VirtualSMC (FNum) twice is a kernel panic: a key is only ever submitted once;
//  - values are read with a spin lock held: readAccess only uses atomics.

#include "Battery.hpp"

#include <Headers/kern_time.hpp>
#include <Headers/kern_util.hpp>
#include <Headers/kern_version.hpp>
#include <IOKit/IODeviceTreeSupport.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/IOUserClient.h>
#include <VirtualSMCSDK/kern_vsmcapi.hpp>
#include <stdatomic.h>

// Of Lilu's headers
bool ADDPR(debugEnabled) = false;
uint32_t ADDPR(debugPrintDelay) = 0;

static constexpr size_t RecordSize = 6;
static constexpr size_t MaxKeys = 128;
static constexpr size_t MaxPlugins = 4;
static constexpr size_t MaxDevices = 4;
// The agent sends every 5 seconds: a value not sent for this long (the Mac stopped, or could not read it any more) would
// be misleading
static constexpr uint64_t StaleNs = 30ULL * 1000 * 1000 * 1000;

class EXPORT SensorValue : public VirtualSMCValue {
	_Atomic(uint16_t) bytes;
	_Atomic(uint64_t) updatedNs;
	bool expires;

protected:
	SMC_RESULT readAccess() override {
		uint16_t current = atomic_load_explicit(&bytes, memory_order_relaxed);
		if (expires && getCurrentTimeNs() - atomic_load_explicit(&updatedNs, memory_order_relaxed) > StaleNs)
			current = 0;
		lilu_os_memcpy(data, &current, size);
		return SmcSuccess;
	}

public:
	explicit SensorValue(bool expires) : expires(expires) {
		atomic_init(&bytes, 0);
		atomic_init(&updatedNs, 0);
	}

	void set(uint16_t value) {
		atomic_store_explicit(&bytes, value, memory_order_relaxed);
		atomic_store_explicit(&updatedNs, getCurrentTimeNs(), memory_order_relaxed);
	}
};

class EXPORT SMCMacMulator : public IOService {
	OSDeclareDefaultStructors(SMCMacMulator)

	struct Sensor {
		SMC_KEY key;
		SensorValue *value;
	};

	IOLock *lock {nullptr};
	IONotifier *notifier {nullptr};
	IOService *devices[MaxDevices] {};
	size_t deviceCount {0};
	Sensor sensors[MaxKeys] {};
	size_t sensorCount {0};
	VirtualSMCAPI::Plugin plugins[MaxPlugins] {};
	size_t pluginCount {0};
	bool failed {false};
	VirtualSMCAPI::Plugin batteryPlugin {};
	SMCMacMulatorBatteryBus *batteryBus {nullptr};
	bool batteryFailed {false};

	static bool deviceFound(void *self, void *, IOService *device, IONotifier *);
	Sensor *find(SMC_KEY key);
	IOReturn submit(VirtualSMCAPI::Plugin &plugin);
	IOReturn update(const uint8_t *records, size_t count);
	IOReturn startBattery();
	IOReturn updateBattery(const BatteryRecord &record);

public:
	bool start(IOService *provider) override;
	IOReturn setProperties(OSObject *properties) override;
};

OSDefineMetaClassAndStructors(SMCMacMulator, IOService)

struct KeyFormat {
	SMC_KEY_TYPE type;
	SMC_DATA_SIZE size;
	bool expires;
};

// Only the keys of temperatures and fans: the agent must not be able to replace the others, some are for security
static bool formatOf(const uint8_t *name, KeyFormat &format) {
	for (size_t i = 0; i < 4; i++) {
		auto c = name[i];
		if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')))
			return false;
	}
	if (name[0] == 'T') {
		format = {SmcKeyTypeSp78, 2, true};
		return true;
	}
	if (name[0] != 'F')
		return false;
	if (name[1] == 'N' && name[2] == 'u' && name[3] == 'm') {
		format = {SmcKeyTypeUint8, 1, false};
		return true;
	}
	if (name[1] < '0' || name[1] > '9')
		return false;
	bool speed = name[2] == 'A' && name[3] == 'c';
	bool limit = name[2] == 'M' && (name[3] == 'n' || name[3] == 'x');
	if (!speed && !limit)
		return false;
	format = {SmcKeyTypeFpe2, 2, speed};
	return true;
}

bool SMCMacMulator::start(IOService *provider) {
	if (!IOService::start(provider))
		return false;
	setProperty("VersionInfo", kextVersion);
	lock = IOLockAlloc();
	if (!lock || !Battery::init())
		return false;
	// Finds VirtualSMC, and any other SMC: only VirtualSMC accepts plugins
	notifier = VirtualSMCAPI::registerHandler(deviceFound, this);
	if (!notifier)
		return false;
	registerService();
	return true;
}

bool SMCMacMulator::deviceFound(void *target, void *, IOService *device, IONotifier *) {
	auto self = static_cast<SMCMacMulator *>(target);
	if (!self || !device)
		return false;
	IOLockLock(self->lock);
	if (self->deviceCount < MaxDevices) {
		device->retain();
		self->devices[self->deviceCount++] = device;
	}
	IOLockUnlock(self->lock);
	return true;
}

SMCMacMulator::Sensor *SMCMacMulator::find(SMC_KEY key) {
	for (size_t i = 0; i < sensorCount; i++)
		if (sensors[i].key == key)
			return &sensors[i];
	return nullptr;
}

IOReturn SMCMacMulator::submit(VirtualSMCAPI::Plugin &plugin) {
	plugin.product = xStringify(PRODUCT_NAME);
	plugin.version = parseModuleVersion(xStringify(MODULE_VERSION));
	plugin.apiver = VirtualSMCAPI::Version;
	qsort(const_cast<VirtualSMCKeyValue *>(plugin.data.data()), plugin.data.size(), sizeof(VirtualSMCKeyValue), VirtualSMCKeyValue::compare);
	for (size_t i = 0; i < deviceCount; i++) {
		auto result = devices[i]->callPlatformFunction(VirtualSMCAPI::SubmitPlugin, true, this, &plugin, nullptr, nullptr);
		if (result != kIOReturnUnsupported)
			return result;
	}
	return kIOReturnUnsupported;
}

// Called with the lock held
IOReturn SMCMacMulator::update(const uint8_t *records, size_t count) {
	if (failed)
		return kIOReturnUnsupported;
	if (deviceCount == 0)
		return kIOReturnNotReady;

	auto firstNewSensor = sensorCount;
	auto plugin = pluginCount < MaxPlugins ? &plugins[pluginCount] : nullptr;
	for (size_t i = 0; i < count; i++) {
		auto record = records + i * RecordSize;
		SMC_KEY key;
		uint16_t value;
		lilu_os_memcpy(&key, record, sizeof(key));
		lilu_os_memcpy(&value, record + sizeof(key), sizeof(value));

		KeyFormat format {};
		if (!formatOf(record, format))
			continue;
		if (auto sensor = find(key)) {
			sensor->value->set(value);
			continue;
		}
		if (!plugin || sensorCount == MaxKeys)
			continue;
		auto sensorValue = new SensorValue(format.expires);
		if (!sensorValue)
			break;
		sensorValue->set(value);
		// Both free the value if they fail
		if (!VirtualSMCAPI::valueWithData(record + sizeof(key), format.size, format.type, sensorValue, SMC_KEY_ATTRIBUTE_READ) ||
			!VirtualSMCAPI::addKey(key, plugin->data, sensorValue))
			continue;
		sensors[sensorCount++] = {key, sensorValue};
	}
	if (sensorCount == firstNewSensor)
		return kIOReturnSuccess;

	auto result = submit(*plugin);
	if (result != kIOReturnSuccess) {
		// VirtualSMC may have freed some of the values, or kept others: none of them can be used again
		SYSLOG("macmulator", "VirtualSMC refused the sensors: %X", result);
		sensorCount = firstNewSensor;
		failed = true;
		return result;
	}
	pluginCount++;
	setProperty("SensorCount", sensorCount, 32);
	return kIOReturnSuccess;
}

// macOS has the settings of a battery (Battery in System Settings, the "Battery Power" profile of IOPSPowerSourceSupported)
// only on Macs whose firmware says that they are portable: system-type 2 at the root of the device tree, which boot.efi
// takes from the PM profile of the ACPI FADT. Qemu says "unspecified" there.
static void markPortable() {
	auto root = IORegistryEntry::fromPath("/", gIODTPlane);
	if (!root)
		return;
	uint8_t portable = 2;
	auto type = OSData::withBytes(&portable, sizeof(portable));
	if (type) {
		root->setProperty("system-type", type);
		type->release();
	}
	root->release();
}

// Called with the lock held, once: a VM on a Mac without battery must not get one
IOReturn SMCMacMulator::startBattery() {
	// Without VirtualSMC the battery would be half there
	auto result = Battery::addKeys(batteryPlugin) ? submit(batteryPlugin) : kIOReturnNoMemory;
	if (result != kIOReturnSuccess)
		return result;
	auto bus = OSTypeAlloc(SMCMacMulatorBatteryBus);
	if (!bus || !bus->init(nullptr) || !bus->attach(this))
		return kIOReturnNoMemory;
	if (!bus->start(this)) {
		bus->detach(this);
		return kIOReturnError;
	}
	batteryBus = bus;
	markPortable();
	return kIOReturnSuccess;
}

// Called with the lock held
IOReturn SMCMacMulator::updateBattery(const BatteryRecord &record) {
	if (batteryFailed)
		return kIOReturnUnsupported;
	if (deviceCount == 0)
		return kIOReturnNotReady;
	if (!Battery::set(record))
		return kIOReturnBadArgument;
	if (!batteryBus && (record.flags & BatteryRecord::Present)) {
		auto result = startBattery();
		if (result != kIOReturnSuccess) {
			SYSLOG("macmulator", "the battery did not start: %X", result);
			batteryFailed = true;
			return result;
		}
	}
	if (batteryBus)
		batteryBus->batteryChanged();
	return kIOReturnSuccess;
}

IOReturn SMCMacMulator::setProperties(OSObject *properties) {
	if (IOUserClient::clientHasPrivilege(current_task(), kIOClientPrivilegeAdministrator) != kIOReturnSuccess)
		return kIOReturnNotPrivileged;
	auto dictionary = OSDynamicCast(OSDictionary, properties);
	if (auto battery = dictionary ? OSDynamicCast(OSData, dictionary->getObject("Battery")) : nullptr) {
		BatteryRecord record;
		if (battery->getLength() != sizeof(record))
			return kIOReturnBadArgument;
		lilu_os_memcpy(&record, battery->getBytesNoCopy(), sizeof(record));
		IOLockLock(lock);
		auto result = updateBattery(record);
		IOLockUnlock(lock);
		return result;
	}
	auto records = dictionary ? OSDynamicCast(OSData, dictionary->getObject("Sensors")) : nullptr;
	if (!records)
		return kIOReturnBadArgument;
	auto length = records->getLength();
	if (length == 0 || length % RecordSize != 0 || length > MaxKeys * RecordSize)
		return kIOReturnBadArgument;

	IOLockLock(lock);
	auto result = update(static_cast<const uint8_t *>(records->getBytesNoCopy()), length / RecordSize);
	IOLockUnlock(lock);
	return result;
}

EXPORT extern "C" kern_return_t ADDPR(kern_start)(kmod_info_t *, void *) {
	return KERN_SUCCESS;
}

EXPORT extern "C" kern_return_t ADDPR(kern_stop)(kmod_info_t *, void *) {
	// VirtualSMC keeps using the values of its plugins: they can't be unloaded
	return KERN_FAILURE;
}
