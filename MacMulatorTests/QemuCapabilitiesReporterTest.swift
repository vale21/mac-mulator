//
//  QemuCapabilitiesReporterTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class QemuCapabilitiesReporterTest: XCTestCase {
    private static let deviceHelp = """
    Controller/Bridge/Hub devices:
    name "pcie-root-port", bus PCI

    Display devices:
    name "VGA", bus PCI
    name "virtio-gpu-gl-pci", bus PCI, alias "virtio-gpu-gl"
    name "virtio-gpu-pci", bus PCI, alias "virtio-gpu"

    Network devices:
    name "e1000", bus PCI, alias "e1000-82540em", desc "Intel Gigabit Ethernet"
    name "virtio-net-pci", bus PCI, alias "virtio-net"

    Sound devices:
    name "intel-hda", bus PCI, desc "Intel HD Audio Controller (ich6)"
    """

    private static let displayHelp = """
    Available display backend types:
    none
    cocoa
    spice-app

    Some display backends support suboptions, which can be listed with -display <backend>,help
    """

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("QemuCapabilitiesReporterTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testFullFeaturedQemu() throws {
        try makeQemu(binaries: [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64, QemuConstants.SWTPM],
                     deviceHelp: Self.deviceHelp, displayHelp: Self.displayHelp,
                     help: "-spice [port=0][,addr=addr]\n-netdev vmnet-host,id=str\n-netdev vmnet-shared,id=str\n-netdev vmnet-bridged,id=str,ifname=name",
                     version: "qemu-img version 10.1.2 (v10.1.2)\nCopyright (c) 2003-2025 Fabrice Bellard")

        let capabilities = try XCTUnwrap(QemuCapabilitiesReporter.getInstance(forQemuPath: root.path))

        XCTAssertEqual("10.1.2", capabilities.qemuVersion)
        XCTAssertTrue(capabilities.hasx86_64Binary)
        XCTAssertTrue(capabilities.hasAarch64Binary)
        XCTAssertTrue(capabilities.hasQemuImgBinary)
        XCTAssertTrue(capabilities.hasSwtpmBinary)
        XCTAssertFalse(capabilities.hasPowerPCBinary)
        XCTAssertFalse(capabilities.hasM68kBinary)
        XCTAssertTrue(capabilities.virGLSupported)
        XCTAssertFalse(capabilities.appleParavirtualizedGraphicsSupported)
        XCTAssertTrue(capabilities.spiceSupported)
        XCTAssertTrue(capabilities.vmnetSupported)
        XCTAssertEqual(["none", "cocoa", "spice-app"], capabilities.availableDisplays)
        XCTAssertEqual(["VGA", "virtio-gpu-gl-pci", "virtio-gpu-pci"], capabilities.availableVideoDevices)
        XCTAssertEqual(["e1000", "virtio-net-pci"], capabilities.availableNetworkDevices)
    }

    func testMinimalQemu() throws {
        let deviceHelp = """
        Display devices:
        name "apple-gfx-pci", bus PCI
        name "virtio-gpu-pci", bus PCI
        """
        // vmnet needs all of its three backends
        try makeQemu(binaries: [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64], deviceHelp: deviceHelp, displayHelp: "", help: "-netdev vmnet-host\n-netdev vmnet-shared", version: nil)

        let capabilities = try XCTUnwrap(QemuCapabilitiesReporter.getInstance(forQemuPath: root.path))

        XCTAssertEqual("", capabilities.qemuVersion)
        XCTAssertFalse(capabilities.hasQemuImgBinary)
        XCTAssertFalse(capabilities.hasSwtpmBinary)
        XCTAssertFalse(capabilities.virGLSupported)
        XCTAssertTrue(capabilities.appleParavirtualizedGraphicsSupported)
        XCTAssertFalse(capabilities.spiceSupported)
        XCTAssertFalse(capabilities.vmnetSupported)
        XCTAssertEqual([], capabilities.availableDisplays)
        XCTAssertEqual(["apple-gfx-pci", "virtio-gpu-pci"], capabilities.availableVideoDevices)
        XCTAssertEqual([], capabilities.availableNetworkDevices)
    }

    func testAnotherArchitectureIsProbedWithoutTheHostOne() throws {
        // A Qemu with only the PowerPC emulator: its help is the only one available
        try makeQemu(binaries: [QemuConstants.ARCH_PPC], deviceHelp: Self.deviceHelp, displayHelp: Self.displayHelp, help: "-spice", version: nil)

        let capabilities = try XCTUnwrap(QemuCapabilitiesReporter.getInstance(forQemuPath: root.path))

        XCTAssertTrue(capabilities.hasPowerPCBinary)
        XCTAssertFalse(capabilities.hasx86_64Binary)
        XCTAssertFalse(capabilities.hasAarch64Binary)
        XCTAssertTrue(capabilities.spiceSupported)
        XCTAssertEqual(["none", "cocoa", "spice-app"], capabilities.availableDisplays)
    }

    func testCapabilitiesAreProbedOncePerPath() throws {
        try makeQemu(binaries: [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64], deviceHelp: Self.deviceHelp, displayHelp: Self.displayHelp, help: "", version: nil)

        let first = try XCTUnwrap(QemuCapabilitiesReporter.getInstance(forQemuPath: root.path))
        // Later changes to the folder are not probed again
        try FileManager.default.removeItem(at: root.appendingPathComponent(QemuConstants.ARCH_X64))

        XCTAssertTrue(first === QemuCapabilitiesReporter.getInstance(forQemuPath: root.path))
        XCTAssertTrue(first.hasx86_64Binary)
    }

    func testMissingQemuFolderHasNoCapabilities() {
        XCTAssertNil(QemuCapabilitiesReporter.getInstance(forQemuPath: root.path + "/missing"))
    }

    func testTheBundledQemuIsTrustedWithoutProbing() throws {
        guard FileManager.default.fileExists(atPath: QemuUtils.bundledQemuPath) else {
            throw XCTSkip("No bundled Qemu in this build")
        }

        let capabilities = try XCTUnwrap(QemuCapabilitiesReporter.getInstance(forQemuPath: QemuUtils.bundledQemuPath))

        XCTAssertTrue(QemuUtils.isBundledQemu(QemuUtils.bundledQemuPath))
        XCTAssertTrue(QemuUtils.isBundledQemu(QemuUtils.bundledQemuPath + "/"))
        XCTAssertTrue(capabilities.spiceSupported)
        XCTAssertTrue(capabilities.virGLSupported)
        XCTAssertTrue(capabilities.vmnetSupported)
        XCTAssertTrue(capabilities.hasAarch64Binary)
        XCTAssertTrue(capabilities.hasSwtpmBinary)
        XCTAssertFalse(QemuUtils.isBundledQemu(root.path))
    }

    func testQemuVersionNeedsAWorkingQemuImg() throws {
        try makeQemu(binaries: [], deviceHelp: "", displayHelp: "", help: "", version: "qemu-img version 9.2 (Debian)")
        XCTAssertEqual("9.2", qemuVersion(root.path))

        let broken = root.appendingPathComponent("broken")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try script(at: broken.appendingPathComponent(QemuConstants.QEMU_IMG), "echo 'qemu-img version 9.2'; exit 1")
        XCTAssertNil(qemuVersion(broken.path))
        XCTAssertNil(qemuVersion(root.path + "/missing"))
    }

    private func qemuVersion(_ path: String) -> String? {
        let done = expectation(description: "Version read")
        var result: String?
        QemuUtils.getQemuVersion(qemuPath: path) { version in
            result = version
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return result
    }

    /// A Qemu folder whose emulators print the given help texts, and whose qemu-img prints the given version
    private func makeQemu(binaries: [String], deviceHelp: String, displayHelp: String, help: String, version: String?) throws {
        let emulator = """
        case "$1 $2" in
          "-device help") cat <<'EOF'
        \(deviceHelp)
        EOF
          ;;
          "-display help") cat <<'EOF'
        \(displayHelp)
        EOF
          ;;
          *) cat <<'EOF'
        \(help)
        EOF
          ;;
        esac
        """
        for binary in binaries {
            try script(at: root.appendingPathComponent(binary), binary == QemuConstants.SWTPM ? "exit 0" : emulator)
        }
        if let version {
            try script(at: root.appendingPathComponent(QemuConstants.QEMU_IMG), "cat <<'EOF'\n\(version)\nEOF")
        }
    }

    private func script(at url: URL, _ body: String) throws {
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}
