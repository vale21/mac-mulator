//
//  AppleSMCReader.swift
//  MacMulator
//
//  Reads temperatures and fan speeds from the SMC of the Mac. The SMC has no public API: its keys are an undocumented
//  interface of the AppleSMC kernel extension that changes with the Mac model, and a sandboxed app is not allowed to
//  open it. For these reasons it is only part of the Enthusiast flavor.
//

#if ENTHUSIAST

    import Foundation
    import IOKit

    final class AppleSMCReader {
        private struct Key {
            let name: String
            let code: UInt32
            let size: UInt32
            let type: UInt32
        }

        private struct FanKeys {
            let index: Int
            let actual: Key
            let minimum: Key?
            let maximum: Key?
        }

        // Layout of the SMCKeyData_t structure that the AppleSMC user client takes and returns, in bytes
        private enum Layout {
            static let size = 80
            static let key = 0
            static let keyInfoSize = 28
            static let keyInfoType = 32
            static let result = 40
            static let command = 42
            static let index = 44
            static let bytes = 48
        }

        private enum Command: UInt8 {
            case readBytes = 5
            case readIndex = 8
            case readKeyInfo = 9
        }

        private static let handleEventSelector: UInt32 = 2
        /// An M1 Pro has more than 64, and the keys of its cores (Tp...) come after the others in the order of the SMC
        private static let maximumTemperatures = 160
        /// Cores, GPU and memory of Apple silicon Macs, first, for the guests that take fewer temperatures (Linux: 64)
        private static let firstFamilies = ["Tp", "Te", "Tf", "Tg", "Tm"]
        /// Celsius values outside of this range are sensors that are off or not connected
        private static let plausibleTemperatures = 0.0 ... 150.0

        private var connection: io_connect_t = IO_OBJECT_NULL
        private var temperatureKeys: [Key] = []
        private var fanKeys: [FanKeys] = []

        init?() {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
            guard service != IO_OBJECT_NULL else { return nil }
            defer { IOObjectRelease(service) }
            guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
            discoverKeys()
        }

        deinit {
            if connection != IO_OBJECT_NULL {
                IOServiceClose(connection)
            }
        }

        func readTemperatures() -> [HostSensorsSnapshot.Temperature] {
            temperatureKeys.compactMap { key in
                guard let value = readNumber(key), Self.plausibleTemperatures.contains(value) else { return nil }
                return HostSensorsSnapshot.Temperature(key: key.name, celsius: value)
            }
        }

        func readFans() -> [HostSensorsSnapshot.Fan] {
            fanKeys.compactMap { fan in
                guard let rpm = readNumber(fan.actual) else { return nil }
                return HostSensorsSnapshot.Fan(index: fan.index, rpm: rpm, minimumRpm: fan.minimum.flatMap { readNumber($0) }, maximumRpm: fan.maximum.flatMap { readNumber($0) })
            }
        }

        // MARK: - Keys

        /// The keys that exist depend on the model: they are listed once, and only the temperature and fan ones are read after
        private func discoverKeys() {
            if let countKey = keyInfo(named: "#KEY"), let count = readNumber(countKey) {
                for index in 0 ..< UInt32(count) where temperatureKeys.count < Self.maximumTemperatures {
                    guard let name = keyName(at: index), name.hasPrefix("T"),
                          let key = keyInfo(named: name), Self.isTemperatureType(key.type),
                          let value = readNumber(key), Self.plausibleTemperatures.contains(value), value > 0
                    else { continue }
                    temperatureKeys.append(key)
                }
            }
            let first = temperatureKeys.filter { key in Self.firstFamilies.contains { key.name.hasPrefix($0) } }
            temperatureKeys = first + temperatureKeys.filter { key in !Self.firstFamilies.contains { key.name.hasPrefix($0) } }
            if let fanKey = keyInfo(named: "FNum"), let count = readNumber(fanKey) {
                fanKeys = (0 ..< Int(count)).compactMap { index in
                    keyInfo(named: "F\(index)Ac").map { FanKeys(index: index, actual: $0, minimum: keyInfo(named: "F\(index)Mn"), maximum: keyInfo(named: "F\(index)Mx")) }
                }
            }
        }

        private static func isTemperatureType(_ type: UInt32) -> Bool {
            type == fourCharCode("flt ") || type == fourCharCode("sp78")
        }

        private func keyName(at index: UInt32) -> String? {
            var input = [UInt8](repeating: 0, count: Layout.size)
            input[Layout.command] = Command.readIndex.rawValue
            Self.store(index, in: &input, at: Layout.index)
            guard let output = call(input) else { return nil }
            return Self.name(of: Self.load(output, at: Layout.key))
        }

        private func keyInfo(named name: String) -> Key? {
            guard name.utf8.count == 4 else { return nil }
            let code = Self.fourCharCode(name)
            var input = [UInt8](repeating: 0, count: Layout.size)
            input[Layout.command] = Command.readKeyInfo.rawValue
            Self.store(code, in: &input, at: Layout.key)
            guard let output = call(input) else { return nil }
            return Key(name: name, code: code, size: Self.load(output, at: Layout.keyInfoSize), type: Self.load(output, at: Layout.keyInfoType))
        }

        // MARK: - Values

        private func readNumber(_ key: Key) -> Double? {
            var input = [UInt8](repeating: 0, count: Layout.size)
            input[Layout.command] = Command.readBytes.rawValue
            Self.store(key.code, in: &input, at: Layout.key)
            Self.store(key.size, in: &input, at: Layout.keyInfoSize)
            Self.store(key.type, in: &input, at: Layout.keyInfoType)
            guard key.size > 0, key.size <= 32, let output = call(input) else { return nil }
            let bytes = Array(output[Layout.bytes ..< Layout.bytes + Int(key.size)])
            switch (Self.name(of: key.type), bytes.count) {
            case ("flt ", 4):
                return Double(Float(bitPattern: UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24))
            case ("sp78", 2):
                return Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
            case ("fpe2", 2):
                return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1])) / 4
            case ("ui8 ", 1):
                return Double(bytes[0])
            case ("ui16", 2):
                return Double(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            case ("ui32", 4):
                return Double(UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
            default:
                return nil
            }
        }

        // MARK: - Calls

        private func call(_ input: [UInt8]) -> [UInt8]? {
            var output = [UInt8](repeating: 0, count: Layout.size)
            var outputSize = Layout.size
            let status = input.withUnsafeBytes { inputBuffer in
                output.withUnsafeMutableBytes { outputBuffer in
                    IOConnectCallStructMethod(connection, Self.handleEventSelector, inputBuffer.baseAddress, Layout.size, outputBuffer.baseAddress, &outputSize)
                }
            }
            // The result byte is 0 when the SMC found the key
            guard status == KERN_SUCCESS, output[Layout.result] == 0 else { return nil }
            return output
        }

        private static func fourCharCode(_ string: String) -> UInt32 {
            string.utf8.reduce(0) { $0 << 8 | UInt32($1) }
        }

        private static func name(of code: UInt32) -> String {
            String(bytes: (0 ..< 4).map { UInt8((code >> UInt32(24 - 8 * $0)) & 0xFF) }, encoding: .ascii) ?? ""
        }

        /// The structure is in the byte order of the host, unlike the data of the keys
        private static func store(_ value: UInt32, in buffer: inout [UInt8], at offset: Int) {
            for byte in 0 ..< 4 {
                buffer[offset + byte] = UInt8((value >> UInt32(8 * byte)) & 0xFF)
            }
        }

        private static func load(_ buffer: [UInt8], at offset: Int) -> UInt32 {
            (0 ..< 4).reduce(0) { $0 | UInt32(buffer[offset + $1]) << UInt32(8 * $1) }
        }
    }

#endif
