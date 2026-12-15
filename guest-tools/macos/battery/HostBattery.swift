// The battery of the Mac that runs the VM, from the snapshots of its sensors (SensorsFile).

import Foundation
import IOKit.ps

struct HostBattery: Equatable {
    enum State: String {
        case charging
        case discharging
        case notCharging = "not_charging"
        case charged
    }

    var percent: Int
    var state: State
    var isOnAC: Bool
    var minutesToEmpty: Int?
    var minutesToFull: Int?

    init?(values: [String: String]) {
        guard values["battery.present"] == "1", let percent = values["battery.percent"].flatMap({ Int($0) }),
              let state = values["battery.state"].flatMap({ State(rawValue: String($0)) })
        else { return nil }
        self.percent = min(max(percent, 0), 100)
        self.state = state
        isOnAC = values["ac.online"].map { $0 == "1" } ?? (state != .discharging)
        minutesToEmpty = values["battery.minutes_to_empty"].flatMap { Int($0) }
        minutesToFull = values["battery.minutes_to_full"].flatMap { Int($0) }
    }

    static func read() -> HostBattery? {
        SensorsFile.read().flatMap { HostBattery(values: $0) }
    }

    /// macOS shows its own icon for a battery that it knows about
    static var systemHasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return sources.contains { source in
            let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            return description?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }
}
