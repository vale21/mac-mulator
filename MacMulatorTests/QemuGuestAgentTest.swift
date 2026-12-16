//
//  QemuGuestAgentTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class QemuGuestAgentTest: XCTestCase {
    func testSyncSkipsStaleOutputAndReplies() throws {
        let server = try FakeSocketServer { client in
            let id = try client.agentSync(staleOutput: #"{"return": {"half": "#)
            XCTAssertGreaterThan(id, 0)
        }

        XCTAssertNoThrow(try QemuGuestAgent(socketPath: server.path))
        server.finish()
    }

    func testIPv4AddressesOfTheInterfaceWithTheMACAddress() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            XCTAssertEqual("guest-network-get-interfaces", try client.readRequest()["execute"] as? String)
            try client.reply(["return": [
                Self.interface("lo", mac: "00:00:00:00:00:00", ["127.0.0.1"]),
                Self.interface("enp0s1", mac: "52:54:00:0A:0B:0C", ["192.168.64.5", "169.254.10.1", "127.0.1.1", "10.0.0.7"], ipv6: ["fe80::1"]),
                Self.interface("enp0s2", mac: "52:54:00:aa:bb:cc", ["192.168.65.9"]),
                ["name": "dummy0"],
            ]])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertEqual(["192.168.64.5", "10.0.0.7"], try agent.ipv4Addresses(forMACAddress: "52:54:0:a:b:c"))
        server.finish()
    }

    func testIPv4AddressesOfAnInvalidMACAddressDoNotQueryTheAgent() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            // The first request after the sync is the one of the valid MAC address
            XCTAssertEqual("guest-network-get-interfaces", try client.readRequest()["execute"] as? String)
            try client.reply(["return": []])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertEqual([], try agent.ipv4Addresses(forMACAddress: "not a MAC"))
        XCTAssertEqual([], try agent.ipv4Addresses(forMACAddress: "52:54:00:0a:0b:0c"))
        server.finish()
    }

    func testIPv4AddressesReportAgentErrors() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            _ = try client.readRequest()
            try client.reply(["error": ["class": "GenericError", "desc": "Command guest-network-get-interfaces has been disabled"]])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertThrowsError(try agent.ipv4Addresses(forMACAddress: "52:54:00:0a:0b:0c")) { error in
            XCTAssertEqual("Command guest-network-get-interfaces has been disabled", error.localizedDescription)
        }
        server.finish()
    }

    func testToolsVersionOfWindowsIsReadFromTheFirstExistingFile() throws {
        let paths = MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_WINDOWS
        let server = try FakeSocketServer { client in
            try client.agentSync()
            for path in paths.dropLast() {
                XCTAssertEqual(["path": path, "mode": "r"], try client.readRequest()["arguments"] as? [String: String])
                try client.reply(["error": ["class": "GenericError", "desc": "No such file"]])
            }
            XCTAssertEqual(["path": paths.last ?? "", "mode": "r"], try client.readRequest()["arguments"] as? [String: String])
            try client.reply(["return": 7])
            let read = try client.readRequest()
            XCTAssertEqual("guest-file-read", read["execute"] as? String)
            XCTAssertEqual(7, (read["arguments"] as? [String: Any])?["handle"] as? Int)
            try client.reply(["return": ["count": 13, "buf-b64": Data(" 1.2.0 (345)\r\n".utf8).base64EncodedString(), "eof": true]])
            let close = try client.readRequest()
            XCTAssertEqual("guest-file-close", close["execute"] as? String)
            XCTAssertEqual(7, (close["arguments"] as? [String: Any])?["handle"] as? Int)
            try client.reply(["return": [:]])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertEqual("1.2.0 (345)", try agent.installedMacMulatorToolsVersion(os: QemuConstants.OS_WIN))
        server.finish()
    }

    func testToolsVersionPathsDependOnTheGuestOS() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            for path in MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_MACOS + MacMulatorConstants.MACMULATOR_TOOLS_VERSION_FILES_LINUX {
                XCTAssertEqual(path, try (client.readRequest()["arguments"] as? [String: Any])?["path"] as? String)
                try client.reply(["error": ["class": "GenericError", "desc": "No such file"]])
            }
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertNil(try agent.installedMacMulatorToolsVersion(os: QemuConstants.OS_MAC))
        XCTAssertNil(try agent.installedMacMulatorToolsVersion(os: QemuConstants.OS_LINUX))
        server.finish()
    }

    func testEmptyToolsVersionFileMeansNoVersion() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            _ = try client.readRequest()
            try client.reply(["return": 3])
            _ = try client.readRequest()
            try client.reply(["return": ["count": 1, "buf-b64": Data("\n".utf8).base64EncodedString(), "eof": true]])
            _ = try client.readRequest()
            try client.reply(["return": [:]])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertNil(try agent.installedMacMulatorToolsVersion(os: QemuConstants.OS_LINUX))
        server.finish()
    }

    func testFailedReadThrowsAndStillClosesTheFile() throws {
        let server = try FakeSocketServer { client in
            try client.agentSync()
            _ = try client.readRequest()
            try client.reply(["return": 4])
            _ = try client.readRequest()
            try client.reply(["error": ["class": "GenericError", "desc": "read failed"]])
            XCTAssertEqual("guest-file-close", try client.readRequest()["execute"] as? String)
            try client.reply(["return": [:]])
        }

        let agent = try QemuGuestAgent(socketPath: server.path)

        XCTAssertThrowsError(try agent.installedMacMulatorToolsVersion(os: QemuConstants.OS_LINUX)) { error in
            XCTAssertEqual("read failed", error.localizedDescription)
        }
        server.finish()
    }

    private static func interface(_ name: String, mac: String, _ ipv4: [String], ipv6: [String] = []) -> [String: Any] {
        let addresses = ipv4.map { ["ip-address-type": "ipv4", "ip-address": $0, "prefix": 24] } + ipv6.map { ["ip-address-type": "ipv6", "ip-address": $0, "prefix": 64] }
        return ["name": name, "hardware-address": mac, "ip-addresses": addresses]
    }
}

extension FakeSocketServer.Client {
    /// Answers the guest-sync-delimited handshake of QemuGuestAgent, after some stale output and a stale reply
    @discardableResult
    func agentSync(staleOutput: String = "") throws -> Int {
        let line = try readLine()
        // The agent is first told to drop its partial input with a 0xFF byte
        guard line.hasPrefix("\u{FFFD}"), let start = line.firstIndex(of: "{"),
              let request = try JSONSerialization.jsonObject(with: Data(line[start...].utf8)) as? [String: Any],
              request["execute"] as? String == "guest-sync-delimited",
              let id = (request["arguments"] as? [String: Any])?["id"] as? Int
        else {
            throw QemuMonitorError(message: "Unexpected sync request: " + line)
        }
        try send(Data(staleOutput.utf8) + Data([0xFF]) + Data(#"{"return": \#(id &+ 1)}"#.utf8) + Data("\n".utf8))
        try reply(["return": id])
        return id
    }

    func reply(_ message: [String: Any]) throws {
        try send(Data(JSONSerialization.data(withJSONObject: message)) + Data("\n".utf8))
    }
}
