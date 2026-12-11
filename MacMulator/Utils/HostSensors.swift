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
            case charged
        }

        var percent: Int
        var state: State
        var minutesToEmpty: Int?
        var minutesToFull: Int?
        var cycleCount: Int?
        var temperature: Double?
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

    var acOnline: Bool?
    var battery: Battery?
    var temperatures: [Temperature] = []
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
        } else {
            lines.append("battery.present=0")
        }
        for temperature in temperatures {
            lines.append("temp.\(Self.sanitized(temperature.key))=\(Self.format(temperature.celsius))")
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

    private static func sanitized(_ key: String) -> String {
        String(key.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
    }
}

class HostSensorsReader {
    #if ENTHUSIAST
        private let smc = AppleSMCReader()
    #endif

    func read() -> HostSensorsSnapshot {
        var snapshot = HostSensorsSnapshot()
        readPowerSources(into: &snapshot)
        #if ENTHUSIAST
            if let smc {
                snapshot.temperatures = smc.readTemperatures()
                snapshot.fans = smc.readFans()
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
            let onAC = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let isCharged = description[kIOPSIsChargedKey] as? Bool ?? false

            let state: HostSensorsSnapshot.Battery.State = isCharged ? .charged : (isCharging ? .charging : .discharging)
            var battery = HostSensorsSnapshot.Battery(percent: percent, state: state)
            // IOPowerSources reports -1 while it is still estimating
            if state == .discharging, let minutes = description[kIOPSTimeToEmptyKey] as? Int, minutes >= 0 { battery.minutesToEmpty = minutes }
            if state == .charging, let minutes = description[kIOPSTimeToFullChargeKey] as? Int, minutes >= 0 { battery.minutesToFull = minutes }
            readSmartBattery(into: &battery)
            snapshot.battery = battery
            snapshot.acOnline = onAC
            return
        }
        // No internal battery: a desktop Mac, always on AC
        snapshot.acOnline = true
    }

    /// Cycle count and temperature are only in the registry entry of the battery
    private func readSmartBattery(into battery: inout HostSensorsSnapshot.Battery) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        if let cycles = property("CycleCount") as? Int {
            battery.cycleCount = cycles
        }
        // In hundredths of a degree Celsius
        if let temperature = property("Temperature") as? Int, temperature > 0, temperature < 15000 {
            battery.temperature = Double(temperature) / 100
        }
    }
}
