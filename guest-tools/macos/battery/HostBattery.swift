// The battery of the Mac that runs the VM, from the snapshots that macmulator-sensors-agent keeps in
// /var/run/macmulator-host-sensors (see docs/host-sensors.md).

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

    init?(snapshot: String) {
        var values: [Substring: Substring] = [:]
        for line in snapshot.split(separator: "\n") {
            guard let equals = line.firstIndex(of: "=") else { continue }
            values[line[..<equals]] = line[line.index(after: equals)...]
        }
        guard values["battery.present"] == "1", let percent = values["battery.percent"].flatMap({ Int($0) }),
              let state = values["battery.state"].flatMap({ State(rawValue: String($0)) })
        else { return nil }
        self.percent = min(max(percent, 0), 100)
        self.state = state
        isOnAC = values["ac.online"].map { $0 == "1" } ?? (state != .discharging)
        minutesToEmpty = values["battery.minutes_to_empty"].flatMap { Int($0) }
        minutesToFull = values["battery.minutes_to_full"].flatMap { Int($0) }
    }

    /// Nil when MacMulator sends nothing, or stopped: an old level would be misleading
    static func read(from path: String, now: Date = Date()) -> HostBattery? {
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
              now.timeIntervalSince(modified) < 30,
              let snapshot = try? String(contentsOfFile: path, encoding: .utf8)
        else { return nil }
        return HostBattery(snapshot: snapshot)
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
