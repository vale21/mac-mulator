// The temperatures and the fans of the Mac that runs the VM, from the snapshots of its sensors (SensorsFile), which
// MacMulator sends in the Enthusiast flavor: "temp.<SMC key>=<°C>", "fan.<n>.rpm", and on Apple silicon Macs
// "sensor.<n>.name" and "sensor.<n>.celsius", the HID sensors of the chip, with "_" for the spaces of their names.
// There the keys of the SMC mostly have no known meaning: only the parts of the chip and the known keys are shown.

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
        if named.isEmpty {
            let names = SensorNames.names(for: Array(celsius.keys))
            temperatures = celsius.compactMap { key, value in names[key].map { Temperature(key: key, name: $0, celsius: value) } }
        } else {
            // Apple silicon: one sensor for each part, the hottest of the keys and HID sensors that measure it
            var hottest: [String: Double] = [:]
            let parts = celsius.compactMap { key, value in SensorNames.appleSiliconName(for: key).map { ($0, value) } }
                + named.compactMap { name, value in SensorNames.appleSiliconName(forHID: name).map { ($0, value) } }
            for (name, value) in parts {
                hottest[name] = max(hottest[name] ?? value, value)
            }
            temperatures = hottest.map { name, value in Temperature(key: name, name: name, celsius: value) }
        }
        temperatures.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
