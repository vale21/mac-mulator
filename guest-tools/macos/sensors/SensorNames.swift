// Readable names for the temperature sensors of the Mac. Apple documents none of them.
// - The keys of the SMC: each Mac model has its own. The ones of Intel Macs are known by name, others only by family
//   (TC: CPU, TH: disk...), and the sensors of a family are numbered in the order of their keys. Any other key keeps its
//   own name. On Apple silicon Macs, which also have HID sensors, only the keys known by name are shown: the others are
//   dozens, with no known meaning.
// - The HID sensors of Apple silicon Macs, which have a name of their own, the same from M1 on: "pACC MTR Temp Sensor2"
//   is a performance core, "GPU MTR Temp Sensor1" a cluster of the GPU... Numbered by family, in the order of the names.
//   Only the parts of the chip, the SSD and the battery are shown, as other apps do.

import Foundation

enum SensorNames {
    private static let known: [String: String] = [
        "TA0P": "Ambient", "TA0V": "Ambient", "TA1P": "Ambient 2",
        "TB0T": "Battery TS_MAX", "TB1T": "Battery 1", "TB2T": "Battery 2", "TB3T": "Battery 3",
        "TC0C": "CPU Core 0", "TC0D": "CPU 1 Die", "TC0E": "CPU 1 Sensor 1", "TC0F": "CPU 1 Sensor 2",
        "TC0H": "CPU 1 Heatsink", "TC0P": "CPU 1 Proximity", "TC1P": "CPU 2 Proximity",
        "TCGC": "PECI GPU", "TCSA": "PECI SA", "TCXC": "PECI CPU", "TCMX": "CPU Maximum", "TCHP": "Charger Proximity",
        "TG0D": "GPU Die", "TG0H": "GPU Heatsink", "TG0P": "GPU Proximity", "TG1D": "GPU 2 Die", "TG1P": "GPU 2 Proximity",
        "TGDD": "GPU Die",
        "TH0P": "Disk Drive", "TH0A": "Disk Drive A", "TH0B": "Disk Drive B", "TH0C": "Disk Drive C",
        "TH0a": "Disk Drive", "TH0b": "Disk Drive 2", "TH0x": "Disk Drive",
        "TI0P": "Thunderbolt 1", "TI1P": "Thunderbolt 2",
        "TL0P": "LCD Proximity", "TLAV": "LCD", "TLBV": "LCD 2",
        "TM0P": "Memory Proximity", "TM0S": "Mem Bank A1", "TM1S": "Mem Bank A2", "TM8S": "Mem Bank B1", "TM9S": "Mem Bank B2",
        "TN0D": "Northbridge Die", "TN0P": "Northbridge Proximity",
        "TPCD": "PCH Die", "TP0P": "PCH Proximity",
        "TW0P": "Airport Proximity",
        "Ts0P": "Palm Rest", "Ts1P": "Palm Rest 2", "Ts0S": "Memory Proximity",
        "TaTP": "Airflow Top", "TaLC": "Airflow Left", "TaRC": "Airflow Right", "TaLP": "Airflow Left", "TaRF": "Airflow Right",
    ]

    /// Families of keys, by prefix: the longest that matches wins
    private static let families: [(prefix: String, name: String)] = [
        ("Tp", "CPU Performance Core"), ("Te", "CPU Efficiency Core"), ("Tg", "GPU"), ("TC", "CPU"), ("TG", "GPU"),
        ("TB", "Battery"), ("TM", "Memory"), ("Tm", "Memory"), ("TH", "Disk Drive"), ("Th", "Heatpipe"),
        ("TW", "Airport"), ("Ts", "Palm Rest"), ("TA", "Ambient"), ("Ta", "Airflow"), ("TI", "Thunderbolt"),
        ("TP", "PCH"), ("TN", "Northbridge"), ("TL", "LCD"), ("TV", "Voltage Regulator"), ("TS", "System"),
    ]

    /// By HID name: only these are shown
    private static let hidFamilies: [(prefix: String, name: String)] = [
        ("pACC MTR Temp Sensor", "CPU Performance Core"), ("eACC MTR Temp Sensor", "CPU Efficiency Core"),
        ("GPU MTR Temp Sensor", "GPU Cluster"), ("ANE MTR Temp Sensor", "Neural Engine"),
        ("ISP MTR Temp Sensor", "Image Processor"), ("SOC MTR Temp Sensor", "SoC"), ("PMGR SOC Die Temp Sensor", "SoC Die"),
        ("NAND", "SSD NAND I/O"), ("gas gauge battery", "Gas Gauge Battery"),
    ]

    static func names(forHID sensors: [String]) -> [String: String] {
        var names: [String: String] = [:]
        var family: [String: [String]] = [:]
        for sensor in sensors.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            // The others are the power managers of the chip (PMU tdie, tdev, TP...), a dozen or more, which say little
            if let match = hidFamilies.first(where: { sensor.lowercased().hasPrefix($0.prefix.lowercased()) }) {
                family[match.name, default: []].append(sensor)
            }
        }
        for (name, members) in family {
            for (number, sensor) in members.enumerated() {
                names[sensor] = members.count == 1 ? name : "\(name) \(number + 1)"
            }
        }
        return names
    }

    /// The families of the cores, the GPU and the memory of Apple silicon Macs, by prefix
    private static let appleSiliconFamilies: [(prefix: String, name: String)] = [
        ("Tp", "CPU Core"), ("Te", "CPU Efficiency Core"), ("Tg", "GPU Cluster"), ("Tm", "Memory Bank"),
    ]

    /// With onlyKnown (Apple silicon Macs), the keys known by name, once per name, and with chipFamilies the families of
    /// the cores, the GPU and the memory, numbered: not when the HID sensors already have them
    static func names(for keys: [String], onlyKnown: Bool = false, chipFamilies: Bool = true) -> [String: String] {
        if onlyKnown {
            var names: [String: String] = [:]
            var family: [String: [String]] = [:]
            for key in keys.sorted() {
                if let match = appleSiliconFamilies.first(where: { key.hasPrefix($0.prefix) }) {
                    if chipFamilies {
                        family[match.name, default: []].append(key)
                    }
                } else if let name = known[key], !names.values.contains(name) {
                    names[key] = name
                }
            }
            for (name, members) in family {
                for (number, key) in members.enumerated() {
                    names[key] = members.count == 1 ? name : "\(name) \(number + 1)"
                }
            }
            return names
        }
        var names: [String: String] = [:]
        var family: [String: [String]] = [:]
        for key in keys.sorted() {
            if let name = known[key] {
                names[key] = name
            } else if let core = coreNumber(key) {
                names[key] = "CPU Core \(core)"
            } else if let heatpipe = heatpipeNumber(key) {
                names[key] = "Heatpipe \(heatpipe)"
            } else if let match = families.filter({ key.hasPrefix($0.prefix) }).max(by: { $0.prefix.count < $1.prefix.count }) {
                family[match.name, default: []].append(key)
            } else {
                names[key] = key
            }
        }
        for (name, members) in family {
            for (number, key) in members.enumerated() {
                names[key] = members.count == 1 ? name : "\(name) \(number + 1)"
            }
        }
        // Two keys with the same name, e.g. TA0P and TA0V, or a family member and a known name: the key tells them apart
        let counts = Dictionary(grouping: names.values, by: { $0 }).mapValues(\.count)
        for (key, name) in names where counts[name, default: 0] > 1 {
            names[key] = "\(name) (\(key))"
        }
        return names
    }

    /// TC1C...TC9C: the cores of an Intel CPU
    private static func coreNumber(_ key: String) -> Int? {
        let characters = Array(key)
        guard characters.count == 4, key.hasPrefix("TC"), characters[3] == "C", let number = characters[2].wholeNumberValue,
              number > 0
        else { return nil }
        return number
    }

    /// Th1H, Th2H...
    private static func heatpipeNumber(_ key: String) -> Int? {
        let characters = Array(key)
        guard characters.count == 4, key.hasPrefix("Th"), characters[3] == "H" else { return nil }
        return characters[2].wholeNumberValue
    }
}
