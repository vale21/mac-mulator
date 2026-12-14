//
//  HIDTemperatureReader.swift
//  MacMulator
//
//  Reads the temperature sensors that Apple silicon Macs publish as HID services (vendor page 0xff00, usage 5), with
//  their own names: "pACC MTR Temp Sensor0", "GPU MTR Temp Sensor1", "NAND CH0 temp", "gas gauge battery"... The
//  cores and the GPU of these Macs are only there: their SMC keys have no known meaning. IOHIDEventSystemClient is a
//  private API of IOKit, looked up at run time, so this is only part of the Enthusiast flavor. Intel Macs have none of
//  these services.
//

#if ENTHUSIAST

    import Foundation

    final class HIDTemperatureReader {
        private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
        private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Void
        private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
        private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
        private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
        private typealias GetFloatValue = @convention(c) (CFTypeRef, UInt32) -> Double

        private static let temperatureEvent: Int64 = 15
        private static let temperatureField = UInt32(temperatureEvent) << 16
        private static let maximumSensors = 64
        /// Celsius values outside of this range are sensors that are off or not connected
        private static let plausibleTemperatures = 0.0 ... 150.0

        private let client: CFTypeRef
        private let copyEvent: CopyEvent
        private let getFloatValue: GetFloatValue
        private let sensors: [(name: String, service: CFTypeRef)]

        init?() {
            guard let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
                  let createClient = Self.function("IOHIDEventSystemClientCreate", CreateClient.self, in: iokit),
                  let setMatching = Self.function("IOHIDEventSystemClientSetMatching", SetMatching.self, in: iokit),
                  let copyServices = Self.function("IOHIDEventSystemClientCopyServices", CopyServices.self, in: iokit),
                  let copyProperty = Self.function("IOHIDServiceClientCopyProperty", CopyProperty.self, in: iokit),
                  let copyEvent = Self.function("IOHIDServiceClientCopyEvent", CopyEvent.self, in: iokit),
                  let getFloatValue = Self.function("IOHIDEventGetFloatValue", GetFloatValue.self, in: iokit),
                  let client = createClient(kCFAllocatorDefault)?.takeRetainedValue()
            else { return nil }
            self.client = client
            self.copyEvent = copyEvent
            self.getFloatValue = getFloatValue
            setMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
            let services = copyServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? []
            // The services stay: they are listed once, by name, and only the ones that read a temperature are kept. An
            // M1 Pro has more than the snapshot takes, most of them of its power managers (PMU): the parts of the chip
            // come first
            var found: [(name: String, service: CFTypeRef)] = []
            for service in services {
                guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                      let value = Self.temperature(of: service, copyEvent: copyEvent, getFloatValue: getFloatValue), value > 0
                else { continue }
                found.append((name.trimmingCharacters(in: .whitespacesAndNewlines), service))
            }
            sensors = Array(found.sorted { first, second in
                let firstRank = Self.rank(first.name), secondRank = Self.rank(second.name)
                return firstRank != secondRank ? firstRank < secondRank
                    : first.name.localizedStandardCompare(second.name) == .orderedAscending
            }.prefix(Self.maximumSensors))
            guard !sensors.isEmpty else { return nil }
        }

        func readTemperatures() -> [HostSensorsSnapshot.NamedTemperature] {
            sensors.compactMap { sensor in
                read(sensor.service).map { HostSensorsSnapshot.NamedTemperature(name: sensor.name, celsius: $0) }
            }
        }

        private func read(_ service: CFTypeRef) -> Double? {
            Self.temperature(of: service, copyEvent: copyEvent, getFloatValue: getFloatValue)
        }

        private static func temperature(of service: CFTypeRef, copyEvent: CopyEvent, getFloatValue: GetFloatValue) -> Double? {
            guard let event = copyEvent(service, temperatureEvent, 0, 0)?.takeRetainedValue() else { return nil }
            let value = getFloatValue(event, temperatureField)
            return plausibleTemperatures.contains(value) ? value : nil
        }

        /// The cores, the GPU and the other parts of the chip, the SSD and the battery, before the rest
        private static let parts = ["pACC", "eACC", "GPU", "ANE", "ISP", "SOC", "PMGR", "NAND", "gas gauge"]

        private static func rank(_ name: String) -> Int {
            parts.contains { name.lowercased().hasPrefix($0.lowercased()) } ? 0 : 1
        }

        private static func function<T>(_ name: String, _: T.Type, in library: UnsafeMutableRawPointer) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: T.self) }
        }
    }

#endif
