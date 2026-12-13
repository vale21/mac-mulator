// The temperatures and the fans of the Mac that runs the VM, from the snapshots of its sensors (SensorsFile): the
// "temp.<SMC key>=<°C>" and "fan.<n>.rpm" lines, which MacMulator sends in the Enthusiast flavor.

import Foundation

struct HostSensors: Equatable {
    struct Temperature: Equatable {
        var key: String
        var name: String
        var celsius: Double
    }

    struct Fan: Equatable {
        var index: Int
        var rpm: Double
        var name: String { "Fan \(index + 1)" }
    }

    var temperatures: [Temperature]
    var fans: [Fan]

    init?(values: [String: String]) {
        var celsius: [String: Double] = [:]
        var fans: [Fan] = []
        for (key, value) in values {
            if key.hasPrefix("temp."), let degrees = Double(value) {
                celsius[String(key.dropFirst(5))] = degrees
            } else if key.hasPrefix("fan."), key.hasSuffix(".rpm"), let rpm = Double(value),
                      let index = Int(key.dropFirst(4).dropLast(4))
            {
                fans.append(Fan(index: index, rpm: rpm))
            }
        }
        guard !celsius.isEmpty || !fans.isEmpty else { return nil }
        let names = SensorNames.names(for: Array(celsius.keys))
        temperatures = celsius.map { Temperature(key: $0.key, name: names[$0.key] ?? $0.key, celsius: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        self.fans = fans.sorted { $0.index < $1.index }
    }

    static func read() -> HostSensors? {
        SensorsFile.read().flatMap { HostSensors(values: $0) }
    }

    /// The keys, to tell whether the menu has to be laid out again
    var layout: [String] {
        temperatures.map(\.key) + fans.map(\.name)
    }
}
