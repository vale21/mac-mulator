//
//  HostSensors.swift
//  MacMulator
//
//  Reads the sensors of the Mac that runs MacMulator (battery, and in the Enthusiast flavor temperatures and fans) and
//  serializes them in the line protocol that the MacMulator Tools of the guests read on vsock.
//

import Foundation
import IOKit
import IOKit.ps

/// What the host reports about itself. Every value is optional: a desktop Mac has no battery, and the SMC is only read
/// by the Enthusiast flavor.
struct HostSensorsSnapshot: Equatable {
    struct Battery: Equatable {
        enum State: String {
            case charging
            case discharging
            case notCharging = "not_charging"
            case charged
        }

        enum Health: String {
            case good
            case fair
            case poor
        }

        var percent: Int
        var state: State
        var minutesToEmpty: Int?
        var minutesToFull: Int?
        var cycleCount: Int?
        var temperature: Double?
        var health: Health?
        /// Millivolts
        var voltage: Int?
        /// Milliamperes, negative when the battery discharges
        var current: Int?
        /// Milliampere-hours
        var fullCapacity: Int?
        /// Milliampere-hours, when the battery was new
        var designCapacity: Int?
    }

    struct Fan: Equatable {
        var index: Int
        var rpm: Double
        var minimumRpm: Double?
        var maximumRpm: Double?
    }

    /// Temperatures in Celsius, by SMC key
    struct Temperature: Equatable {
        var key: String
        var celsius: Double
    }

    /// Temperatures in Celsius, by the name of the sensor: the HID sensors of Apple silicon Macs
    struct NamedTemperature: Equatable {
        var name: String
        var celsius: Double
    }

    var acOnline: Bool?
    var battery: Battery?
    var temperatures: [Temperature] = []
    var namedTemperatures: [NamedTemperature] = []
    var fans: [Fan] = []

    static let protocolHeader = "macmulator-sensors 1"

    /// One `key=value` per line, after the protocol header and closed by an empty line, so that a guest can read the
    /// snapshots one after the other from a connection that stays open. Keys only have letters, digits and dots.
    func serialized() -> String {
        var lines = [Self.protocolHeader]
        if let acOnline {
            lines.append("ac.online=\(acOnline ? 1 : 0)")
        }
        if let battery {
            lines.append("battery.present=1")
            lines.append("battery.percent=\(battery.percent)")
            lines.append("battery.state=\(battery.state.rawValue)")
            if let minutes = battery.minutesToEmpty { lines.append("battery.minutes_to_empty=\(minutes)") }
            if let minutes = battery.minutesToFull { lines.append("battery.minutes_to_full=\(minutes)") }
            if let cycles = battery.cycleCount { lines.append("battery.cycles=\(cycles)") }
            if let temperature = battery.temperature { lines.append("battery.temperature=\(Self.format(temperature))") }
            if let health = battery.health { lines.append("battery.health=\(health.rawValue)") }
            if let voltage = battery.voltage { lines.append("battery.voltage=\(voltage)") }
            if let current = battery.current { lines.append("battery.current=\(current)") }
            if let capacity = battery.fullCapacity { lines.append("battery.full_capacity=\(capacity)") }
            if let capacity = battery.designCapacity { lines.append("battery.design_capacity=\(capacity)") }
        } else {
            lines.append("battery.present=0")
        }
        for temperature in temperatures {
            lines.append("temp.\(Self.sanitized(temperature.key))=\(Self.format(temperature.celsius))")
        }
        // Values only have letters, digits, ".", "_" and "-", which the guests check: "_" for any other character of the
        // name, e.g. pACC_MTR_Temp_Sensor0
        for (index, temperature) in namedTemperatures.enumerated() {
            lines.append("sensor.\(index).name=\(Self.value(temperature.name))")
            lines.append("sensor.\(index).celsius=\(Self.format(temperature.celsius))")
        }
        for fan in fans {
            lines.append("fan.\(fan.index).rpm=\(Self.format(fan.rpm))")
            if let minimum = fan.minimumRpm { lines.append("fan.\(fan.index).min=\(Self.format(minimum))") }
            if let maximum = fan.maximumRpm { lines.append("fan.\(fan.index).max=\(Self.format(maximum))") }
        }
        return lines.joined(separator: "\n") + "\n\n"
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func value(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        return String(String.UnicodeScalarView(text.unicodeScalars.map { allowed.contains($0) && $0.isASCII ? $0 : "_" }))
    }

    private static func sanitized(_ key: String) -> String {
        String(key.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
    }
}

/// Not thread-safe: HostSensorsPublisher only uses it on its queue
final class HostSensorsReader {
    #if ENTHUSIAST
        private let smc = AppleSMCReader()
        private let hid = HIDTemperatureReader()
    #endif
    private var cached: (snapshot: HostSensorsSnapshot, date: Date)?

    /// The VMs that run at the same time share the snapshot, which takes a while to read with many sensors
    func read(reusingWithin maximumAge: TimeInterval) -> HostSensorsSnapshot {
        if let cached, Date().timeIntervalSince(cached.date) < maximumAge {
            return cached.snapshot
        }
        let snapshot = read()
        cached = (snapshot, Date())
        return snapshot
    }

    private func read() -> HostSensorsSnapshot {
        var snapshot = HostSensorsSnapshot()
        readPowerSources(into: &snapshot)
        #if ENTHUSIAST
            if let smc {
                snapshot.temperatures = smc.readTemperatures()
                snapshot.fans = smc.readFans()
            }
            if let hid {
                snapshot.namedTemperatures = hid.readTemperatures()
            }
        #endif
        return snapshot
    }

    /// The battery comes from IOPowerSources, which the sandbox of the App Store flavor allows
    private func readPowerSources(into snapshot: inout HostSensorsSnapshot) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  description[kIOPSIsPresentKey] as? Bool != false
            else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maximum > 0 ? min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded()))) : 0
            let registry = readSmartBattery()
            // The registry has the state of the charger before IOPowerSources does: IsCharging follows by a few seconds
            let onAC = registry.externalConnected ?? (description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let isCharged = description[kIOPSIsChargedKey] as? Bool ?? false

            let state: HostSensorsSnapshot.Battery.State = if !onAC {
                .discharging
            } else if isCharged {
                .charged
            } else if isCharging || registry.notChargingReason == 0 {
                // Just plugged in: the battery only says that it charges after a few seconds, and has no reason not to
                .charging
            } else {
                // On AC and not charging, for example while it is held at the limit of the optimized charging
                .notCharging
            }
            var battery = HostSensorsSnapshot.Battery(percent: percent, state: state)
            // IOPowerSources reports -1 while it is still estimating
            if state == .discharging, let minutes = description[kIOPSTimeToEmptyKey] as? Int, minutes >= 0 { battery.minutesToEmpty = minutes }
            if state == .charging, let minutes = description[kIOPSTimeToFullChargeKey] as? Int, minutes >= 0 { battery.minutesToFull = minutes }
            battery.cycleCount = registry.cycleCount
            battery.temperature = registry.temperature
            battery.health = (description[kIOPSBatteryHealthKey] as? String).flatMap { .init(rawValue: $0.lowercased()) }
            battery.voltage = registry.voltage
            battery.current = registry.current
            battery.fullCapacity = registry.fullCapacity
            battery.designCapacity = registry.designCapacity
            snapshot.battery = battery
            snapshot.acOnline = onAC
            return
        }
        // No internal battery: a desktop Mac, always on AC
        snapshot.acOnline = true
    }

    private struct SmartBatteryDetails {
        var externalConnected: Bool?
        var notChargingReason: Int?
        var cycleCount: Int?
        var temperature: Double?
        var voltage: Int?
        var current: Int?
        var fullCapacity: Int?
        var designCapacity: Int?
    }

    /// Charger state, cycle count, temperature, voltage, current and capacity are only in the registry entry of the battery
    private func readSmartBattery() -> SmartBatteryDetails {
        var details = SmartBatteryDetails()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return details }
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        details.externalConnected = property("ExternalConnected") as? Bool
        details.notChargingReason = (property("ChargerData") as? [String: Any])?["NotChargingReason"] as? Int
        details.cycleCount = property("CycleCount") as? Int
        // In hundredths of a degree Celsius
        if let temperature = property("Temperature") as? Int, temperature > 0, temperature < 15000 {
            details.temperature = Double(temperature) / 100
        }
        func positive(_ key: String) -> Int? {
            (property(key) as? Int).flatMap { $0 > 0 ? $0 : nil }
        }
        details.voltage = positive("Voltage")
        details.current = (property("Amperage") as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) }
        // On Apple Silicon MaxCapacity is a percentage
        details.fullCapacity = positive("AppleRawMaxCapacity") ?? positive("MaxCapacity").flatMap { $0 > 100 ? $0 : nil }
        details.designCapacity = positive("DesignCapacity")
        return details
    }
}
