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
        // Replies to an earlier client, whose commands timed out, can still be queued: skip them up to the answer to
        // a sync with a new id
        let id = Int.random(in: 1 ... Int(Int32.max))
        try send("guest-sync", arguments: ["id": id])
        while try (readMessage()["return"] as? Int) != id {}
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

    private static func macBytes(_ macAddress: String) -> [UInt8]? {
        let bytes = macAddress.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        return bytes.count == 6 ? bytes : nil
    }
}
