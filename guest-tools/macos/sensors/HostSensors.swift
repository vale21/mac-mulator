// The temperatures and the fans of the Mac that runs the VM, from the snapshots of its sensors (SensorsFile), which
// MacMulator sends in the Enthusiast flavor: "temp.<SMC key>=<°C>", "fan.<n>.rpm", and on Apple silicon Macs
// "sensor.<n>.name" and "sensor.<n>.celsius", the HID sensors of the chip, with "_" for the spaces of their names.
// There the keys of the SMC mostly have no known meaning, so only the known ones are shown, as other apps do.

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
        var named: [String: Double] = [:]
        var fans: [Fan] = []
        for (key, value) in values {
            if key.hasPrefix("sensor."), key.hasSuffix(".celsius"), let degrees = Double(value),
               let name = values[String(key.dropLast(8)) + ".name"]
            {
                named[name.replacingOccurrences(of: "_", with: " ")] = degrees
            } else if key.hasPrefix("temp."), let degrees = Double(value) {
                celsius[String(key.dropFirst(5))] = degrees
            } else if key.hasPrefix("fan."), key.hasSuffix(".rpm"), let rpm = Double(value),
                      let index = Int(key.dropFirst(4).dropLast(4))
            {
                fans.append(Fan(index: index, rpm: rpm))
            }
        }
        let hidNames = SensorNames.names(forHID: Array(named.keys))
        let hidHasCores = hidNames.values.contains { $0.hasPrefix("CPU") }
        let smcNames = SensorNames.names(for: Array(celsius.keys), onlyKnown: !named.isEmpty, chipFamilies: !hidHasCores)
        temperatures = (celsius.compactMap { key, value in smcNames[key].map { Temperature(key: key, name: $0, celsius: value) } }
            + named.compactMap { name, value in hidNames[name].map { Temperature(key: name, name: $0, celsius: value) } })
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !temperatures.isEmpty || !fans.isEmpty else { return nil }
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
