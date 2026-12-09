//
//  QemuGuestAgent.swift
//  MacMulator
//
//  Created by Vale on 02/12/2026.
//

import Foundation

final class QemuGuestAgent: QemuJSONConnection {
    init(socketPath: String) throws {
        // Without a guest agent running in the VM, nothing ever answers: give up quickly
        try super.init(socketPath: socketPath, timeoutSeconds: 3)
        // An earlier client that timed out can leave half a command in the agent and half a reply in the socket. 0xFF
        // makes the agent drop its partial input, and it sends 0xFF before the reply to guest-sync-delimited: what
        // comes before it is stale, and so is every reply that doesn't carry the new id
        let id = Int.random(in: 1 ... Int(Int32.max))
        try sendBytes([0xFF])
        try send("guest-sync-delimited", arguments: ["id": id])
        try discardInput(through: 0xFF)
        while try (readMessage(skippingInvalidLines: true)["return"] as? Int) != id {}
    }

    func ipv4Addresses(forMACAddress macAddress: String) throws -> [String] {
        guard let mac = QemuGuestAgent.macBytes(macAddress) else { return [] }
        try send("guest-network-get-interfaces")
        let message = try readMessage()
        if let error = message["error"] as? [String: Any] {
            throw QemuMonitorError(message: error["desc"] as? String ?? "guest-network-get-interfaces")
        }

        var addresses: [String] = []
        for interface in message["return"] as? [[String: Any]] ?? [] {
            guard let hardwareAddress = interface["hardware-address"] as? String, QemuGuestAgent.macBytes(hardwareAddress) == mac else { continue }
            for address in interface["ip-addresses"] as? [[String: Any]] ?? [] where address["ip-address-type"] as? String == "ipv4" {
                if let ipAddress = address["ip-address"] as? String, !ipAddress.hasPrefix("127."), !ipAddress.hasPrefix("169.254.") {
                    addresses.append(ipAddress)
                }
            }
        }
        return addresses
    }

    func installedMacMulatorToolsVersion(os: String) throws -> String? {
        let paths = switch os {
        case QemuConstants.OS_WIN:
            MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_WINDOWS
        case QemuConstants.OS_MAC:
            MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_MACOS
        default:
            MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_LINUX
        }
        for path in paths {
            if let contents = try readFile(path) {
                let version = String(decoding: contents, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                return version.isEmpty ? nil : version
            }
        }
        return nil
    }

    private func readFile(_ path: String) throws -> Data? {
        try send("guest-file-open", arguments: ["path": path, "mode": "r"])
        let opened = try readMessage()
        // A missing file is an error reply, not a failure of the agent
        guard let handle = opened["return"] as? Int else { return nil }
        defer {
            try? send("guest-file-close", arguments: ["handle": handle])
            _ = try? readMessage()
        }
        try send("guest-file-read", arguments: ["handle": handle, "count": 4096])
        let read = try readMessage()
        guard let result = read["return"] as? [String: Any], let encoded = result["buf-b64"] as? String else {
            throw QemuMonitorError(message: (read["error"] as? [String: Any])?["desc"] as? String ?? "guest-file-read")
        }
        return Data(base64Encoded: encoded)
    }

    private static func macBytes(_ macAddress: String) -> [UInt8]? {
        let bytes = macAddress.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        return bytes.count == 6 ? bytes : nil
    }
}
