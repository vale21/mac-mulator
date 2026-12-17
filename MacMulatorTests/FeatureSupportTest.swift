//
//  FeatureSupportTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class FeatureSupportTest: XCTestCase {
    func testGuestAgentNeedsAPCIBus() {
        for architecture in [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64] {
            XCTAssertTrue(Utils.isGuestAgentSupported(qemuVM(architecture: architecture)), architecture)
        }
        XCTAssertFalse(Utils.isGuestAgentSupported(qemuVM(architecture: QemuConstants.ARCH_ARM)))
        XCTAssertFalse(Utils.isGuestAgentSupported(qemuVM(architecture: QemuConstants.ARCH_68K)))
        XCTAssertFalse(Utils.isGuestAgentSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
    }

    func testVirtFSNeedsA9pDriverAndNoCustomCommand() {
        XCTAssertTrue(Utils.isVirtFSSupported(qemuVM(architecture: QemuConstants.ARCH_X64)))
        XCTAssertFalse(Utils.isVirtFSSupported(qemuVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)))
        XCTAssertFalse(Utils.isVirtFSSupported(qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)))
        XCTAssertFalse(Utils.isVirtFSSupported(qemuVM(architecture: QemuConstants.ARCH_ARM)))

        let custom = qemuVM(architecture: QemuConstants.ARCH_X64)
        custom.qemuCommand = "qemu-system-x86_64 -M q35"
        XCTAssertFalse(Utils.isVirtFSSupported(custom))
    }

    func testUsbPassthroughNeedsAPCIBusAndNoCustomCommand() {
        XCTAssertFalse(Utils.isUsbPassthroughSupported(qemuVM(architecture: QemuConstants.ARCH_ARM)))
        XCTAssertFalse(Utils.isUsbPassthroughSupported(qemuVM(architecture: QemuConstants.ARCH_68K)))
        XCTAssertFalse(Utils.isUsbPassthroughSupported(qemuVM(architecture: QemuConstants.ARCH_PPC)))

        let custom = qemuVM(architecture: QemuConstants.ARCH_ARM64)
        custom.qemuCommand = "qemu-system-aarch64 -M virt"
        XCTAssertFalse(Utils.isUsbPassthroughSupported(custom))
    }

    func testUsbPassthroughOfAppleVMsNeedsMacOS27() {
        var expected = false
        #if arch(arm64)
            if #available(macOS 27.0, *) {
                expected = true
            }
        #endif
        XCTAssertEqual(expected, Utils.isUsbPassthroughSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
    }

    func testVirtioFSOfAppleVMs() {
        XCTAssertTrue(Utils.isVirtioFSSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
        XCTAssertTrue(Utils.isVirtioFSSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA)))
        XCTAssertTrue(Utils.isVirtioFSSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GOLDEN_GATE)))
        XCTAssertFalse(Utils.isVirtioFSSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY)))
        XCTAssertFalse(Utils.isVirtioFSSupported(qemuVM(architecture: QemuConstants.ARCH_ARM64)))
    }

    func testSharedFoldersSupport() {
        XCTAssertTrue(Utils.isSharedFoldersSupported(qemuVM(architecture: QemuConstants.ARCH_X64)))
        XCTAssertTrue(Utils.isSharedFoldersSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))

        let template = qemuVM(architecture: QemuConstants.ARCH_X64)
        template.type = MacMulatorConstants.QEMU_TEMPLATE_VM
        XCTAssertFalse(Utils.isSharedFoldersSupported(template))
    }

    func testSharedFoldersBackends() {
        XCTAssertEqual(.virtioFS, Utils.sharedFoldersBackend(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA)))
        XCTAssertEqual(.none, Utils.sharedFoldersBackend(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY)))

        let linux = qemuVM(architecture: QemuConstants.ARCH_X64)
        linux.useBundledQemu = true
        XCTAssertEqual(.spice, Utils.sharedFoldersBackend(linux))
        linux.headless = true
        XCTAssertEqual(.virtFS, Utils.sharedFoldersBackend(linux))

        // macOS guests have no SPICE WebDAV daemon and no 9p driver
        let intelMac = qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)
        intelMac.useBundledQemu = true
        XCTAssertEqual(.none, Utils.sharedFoldersBackend(intelMac))

        // Headless Windows has neither SPICE nor 9p
        let windows = qemuVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        windows.useBundledQemu = true
        XCTAssertEqual(.spice, Utils.sharedFoldersBackend(windows))
        windows.headless = true
        XCTAssertEqual(.none, Utils.sharedFoldersBackend(windows))
    }

    func testSharedFoldersLimitOnlyAppliesToVirtFS() {
        let linux = qemuVM(architecture: QemuConstants.ARCH_X64)
        linux.useBundledQemu = true
        XCTAssertNil(Utils.sharedFoldersLimit(linux))

        linux.headless = true
        XCTAssertEqual(QemuUtils.virtFSPinnedSlots.count, Utils.sharedFoldersLimit(linux))
        XCTAssertNil(Utils.sharedFoldersLimit(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
    }

    func testHardwareClockInLocalTime() {
        XCTAssertTrue(Utils.isRtcInLocalTime(qemuVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)))
        XCTAssertTrue(Utils.isRtcInLocalTime(qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_TIGER, architecture: QemuConstants.ARCH_PPC)))
        XCTAssertTrue(Utils.isRtcInLocalTime(qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_OS_8, architecture: QemuConstants.ARCH_68K)))
        XCTAssertFalse(Utils.isRtcInLocalTime(qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)))
        XCTAssertFalse(Utils.isRtcInLocalTime(qemuVM(architecture: QemuConstants.ARCH_PPC)))
    }

    func testForwardedNetworksNeedADatagramCard() {
        XCTAssertTrue(Utils.isQemuForwardedNetworkSupported(qemuVM(architecture: QemuConstants.ARCH_X64)))
        XCTAssertTrue(Utils.isQemuForwardedNetworkSupported(qemuVM(architecture: QemuConstants.ARCH_PPC)))
        XCTAssertFalse(Utils.isQemuForwardedNetworkSupported(qemuVM(architecture: QemuConstants.ARCH_ARM)))
        XCTAssertFalse(Utils.isQemuForwardedNetworkSupported(qemuVM(architecture: QemuConstants.ARCH_68K)))
    }

    func testInputDevicesOfMacGuests() {
        XCTAssertFalse(Utils.isTrackpadSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY)))
        XCTAssertTrue(Utils.isTrackpadSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA)))
        XCTAssertFalse(Utils.isMacKeyboardSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA)))
        XCTAssertTrue(Utils.isMacKeyboardSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA)))
        XCTAssertTrue(Utils.isMacKeyboardSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GOLDEN_GATE)))
        XCTAssertFalse(Utils.isTrackpadSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
        XCTAssertFalse(Utils.isMacKeyboardSupported(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
    }

    func testVirtualSMCFromBigSur() {
        XCTAssertFalse(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA))
        XCTAssertTrue(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_BIG_SUR))
        XCTAssertTrue(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_TAHOE))
        XCTAssertFalse(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: "Unknown macOS"))
        XCTAssertFalse(Utils.isVirtualSMCUsed(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_MAC_BIG_SUR))
    }

    func testAppleVMFeaturesOnThisHost() {
        let apple = appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA)
        let qemu = qemuVM(architecture: QemuConstants.ARCH_ARM64)

        XCTAssertFalse(Utils.isPauseSupported(qemu))
        XCTAssertFalse(Utils.isPauseSupported(apple))
        apple.pauseSupported = true
        XCTAssertEqual(hostSupportsPause, Utils.isPauseSupported(apple))
        XCTAssertEqual(Utils.isPauseSupported(apple), Utils.areLiveSnapshotsSupported(apple))

        XCTAssertEqual(hostSupportsAsif, Utils.isAsifSupported(apple))
        XCTAssertFalse(Utils.isAsifSupported(qemu))
        XCTAssertTrue(Utils.isTemplateConversionSupported(qemu))
        XCTAssertEqual(hostSupportsAppleVMTemplates, Utils.isTemplateConversionSupported(apple))
        XCTAssertTrue(Utils.isFullCloneConversionSupported(qemu))
        XCTAssertFalse(Utils.isRosettaSupported(qemu))
        XCTAssertFalse(Utils.isRosettaSupported(apple))
    }

    func testProvisioningNeedsAGoldenGateAppleVM() {
        XCTAssertEqual(hostSupportsProvisioning, Utils.isVMProvisioningSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GOLDEN_GATE)))
        XCTAssertFalse(Utils.isVMProvisioningSupported(appleVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_TAHOE)))
        XCTAssertFalse(Utils.isVMProvisioningSupported(qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GOLDEN_GATE, architecture: QemuConstants.ARCH_ARM64)))
    }

    func testDirectlyImportableDiskFormats() {
        XCTAssertEqual([QemuConstants.FORMAT_RAW, QemuConstants.FORMAT_QCOW2], Utils.getDirectlyImportableDiskFormats(qemuVM(architecture: QemuConstants.ARCH_X64)))
        let appleFormats = hostSupportsAsif ? [QemuConstants.FORMAT_RAW, QemuConstants.FORMAT_ASIF] : [QemuConstants.FORMAT_RAW]
        XCTAssertEqual(appleFormats, Utils.getDirectlyImportableDiskFormats(appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)))
    }

    func testDiskImageImport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FeatureSupportTest-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let vm = appleVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.useBundledQemu = false
        vm.qemuPath = root.path

        XCTAssertTrue(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_RAW), vm))
        XCTAssertEqual(hostSupportsAsif, Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_ASIF), vm))
        // Without qemu-img, nothing else can be converted
        XCTAssertFalse(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_VHDX), vm))
        XCTAssertFalse(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_RAW, backingFile: true), vm))

        let qemuImg = root.appendingPathComponent(QemuConstants.QEMU_IMG)
        try Data("#!/bin/sh\n".utf8).write(to: qemuImg)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: qemuImg.path)
        XCTAssertTrue(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_VHDX), vm))
        XCTAssertTrue(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_QCOW2), vm))
        XCTAssertTrue(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_RAW, backingFile: true), vm))
        // qemu-img cannot read ASIF images: a layered one cannot be imported at all
        XCTAssertFalse(Utils.isDiskImageImportSupported(details(QemuConstants.FORMAT_ASIF, backingFile: true), vm))
    }

    func testQemuImgMustBeExecutable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FeatureSupportTest-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let qemuImg = root.appendingPathComponent(QemuConstants.QEMU_IMG)
        try Data().write(to: qemuImg)

        XCTAssertFalse(Utils.isQemuImgSupported(atPath: root.path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: qemuImg.path)
        XCTAssertTrue(Utils.isQemuImgSupported(atPath: root.path))
    }

    func testQemuPathOfAVM() {
        let vm = qemuVM(architecture: QemuConstants.ARCH_X64)

        vm.useBundledQemu = true
        vm.qemuPath = "/opt/homebrew/bin"
        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(for: vm))
        XCTAssertTrue(QemuUtils.usesBundledQemu(vm))

        vm.useBundledQemu = false
        XCTAssertEqual("/opt/homebrew/bin", QemuUtils.getQemuPath(for: vm))
        XCTAssertFalse(QemuUtils.usesBundledQemu(vm))

        // VMs from before the bundled Qemu keep the folder they had
        vm.useBundledQemu = nil
        XCTAssertFalse(QemuUtils.usesBundledQemu(vm))
        XCTAssertEqual("/opt/homebrew/bin", QemuUtils.getQemuPath(for: vm))
    }

    func testOpenGLVariantsOfVideoDevices() {
        XCTAssertEqual(QemuConstants.VGA_VIRTIO_GPU_GL, Utils.convertDeviceToGLVariant(QemuConstants.VGA_VIRTIO_GPU))
        XCTAssertEqual(QemuConstants.VGA_VIRTIO_GPU_GL_DEVICE, Utils.convertDeviceToGLVariant(QemuConstants.VGA_VIRTIO_GPU_DEVICE))
        XCTAssertEqual(QemuConstants.VGA_VIRTIO_GL, Utils.convertDeviceToGLVariant(QemuConstants.VGA_VIRTIO))
        XCTAssertEqual(QemuConstants.VGA_QXL_VGA, Utils.convertDeviceToGLVariant(QemuConstants.VGA_QXL_VGA))
    }

    func testParavirtualizedGraphicsDisplayModes() throws {
        let option = Utils.buildParavirtualizedVgaString(displayResolution: "1440x900x32")

        XCTAssertTrue(option.hasPrefix("'"))
        XCTAssertTrue(option.hasSuffix("' -vga none"))
        let json = String(option.dropFirst().dropLast("' -vga none".count))
        let device = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(QemuConstants.VGA_APPLE_GFX_PCI, device["driver"] as? String)
        let modes = try XCTUnwrap(device["display-modes"] as? [String])
        XCTAssertEqual("1440x900@60", modes.first)
        XCTAssertEqual(modes.count, Set(modes).count)
        XCTAssertTrue(modes.allSatisfy { $0.range(of: #"^\d+x\d+@60$"#, options: .regularExpression) != nil })
    }

    func testInstallMediaAndArchitectureNames() {
        XCTAssertTrue(Utils.isIpswInstallMediaProvided("/Downloads/UniversalMac_26.0_Restore.ipsw"))
        XCTAssertFalse(Utils.isIpswInstallMediaProvided("/Downloads/ubuntu.iso"))
        XCTAssertFalse(Utils.isIpswInstallMediaProvided(""))

        XCTAssertEqual(QemuConstants.HOST_ARM64, Utils.getMachineArchitecture(QemuConstants.ARCH_ARM64))
        XCTAssertEqual(QemuConstants.HOST_X86_64, Utils.getMachineArchitecture(QemuConstants.ARCH_X64))
        XCTAssertEqual(QemuConstants.HOST_PPC, Utils.getMachineArchitecture(QemuConstants.ARCH_PPC))
        XCTAssertEqual("qemu-system-sparc", Utils.getMachineArchitecture("qemu-system-sparc"))
    }

    func testGuestProfileDefaultsForUnknownGuests() {
        XCTAssertEqual(QemuConstants.ARCH_X64, Utils.getArchitectureForSubType("BeOS", "R5"))
        XCTAssertEqual(QemuConstants.MACHINE_TYPE_Q35, Utils.getMachineTypeForSubType("BeOS", "R5"))
        XCTAssertEqual(QemuConstants.BOOT_BIOS, Utils.getBootModeForSubType("BeOS", nil))
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, Utils.getMediaTypeForSubType("BeOS", nil))
        XCTAssertEqual(QemuConstants.SOUND_HDA, Utils.getSoundForSubType("BeOS", nil))
        XCTAssertFalse(Utils.getTPMForSubType("BeOS", nil))
        XCTAssertEqual(QemuConstants.CPU_QEMU64, Utils.getCpuTypeForSubType("BeOS", nil, false))
        XCTAssertEqual(Utils.getHostCPU(), Utils.getCpuTypeForSubType("BeOS", nil, true))
    }

    func testGuestProfilesOfKnownGuests() {
        XCTAssertTrue(Utils.getTPMForSubType(QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11))
        XCTAssertEqual(QemuConstants.BOOT_UEFI_SECURE, Utils.getBootModeForSubType(QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11))
        XCTAssertFalse(Utils.getTPMForSubType(QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN))
        XCTAssertEqual(QemuConstants.ARCH_PPC, Utils.getArchitectureForSubType(QemuConstants.OS_MAC, QemuConstants.SUB_MAC_TIGER))
        XCTAssertTrue(Utils.getCaptureMouseForSubType(QemuConstants.OS_MAC, QemuConstants.SUB_MAC_TIGER))
        XCTAssertTrue(Utils.getCaptureMouseForSubType(QemuConstants.OS_MAC, QemuConstants.SUB_MAC_OS_9))
        XCTAssertFalse(Utils.getCaptureMouseForSubType(QemuConstants.OS_MAC, QemuConstants.SUB_MAC_SNOW_LEOPARD))
        XCTAssertFalse(Utils.getCaptureMouseForSubType(QemuConstants.OS_LINUX, nil))
    }

    func testHostPreferences() {
        #if arch(arm64)
            XCTAssertEqual(QemuConstants.ARCH_ARM64, Utils.getPreferredArchitecture())
            XCTAssertEqual(QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM, Utils.getPreferredMachineType())
            XCTAssertEqual(QemuConstants.NETWORK_VIRTIO_NET_PCI, Utils.getPreferredNetworkCard())
        #else
            XCTAssertEqual(QemuConstants.ARCH_X64, Utils.getPreferredArchitecture())
            XCTAssertEqual(QemuConstants.MACHINE_TYPE_Q35, Utils.getPreferredMachineType())
            XCTAssertEqual(QemuConstants.NETWORK_E1000, Utils.getPreferredNetworkCard())
        #endif
    }

    private var hostSupportsPause: Bool {
        guard #available(macOS 14.0, *) else { return false }
        return true
    }

    private var hostSupportsAsif: Bool {
        guard #available(macOS 26.0, *) else { return false }
        return true
    }

    private var hostSupportsAppleVMTemplates: Bool {
        guard #available(macOS 27.0, *) else { return false }
        return true
    }

    private var hostSupportsProvisioning: Bool {
        guard #available(macOS 27.0, *) else { return false }
        return true
    }

    private func details(_ format: String, backingFile: Bool = false) -> DiskImageDetails {
        DiskImageDetails(format: format, virtualSize: 1 << 30, hasBackingFile: backingFile, metadata: nil)
    }

    private func qemuVM(os: String = QemuConstants.OS_LINUX, subtype: String = QemuConstants.SUB_DEBIAN, architecture: String) -> VirtualMachine {
        VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
    }

    private func appleVM(os: String, subtype: String) -> VirtualMachine {
        VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: QemuConstants.ARCH_ARM64, type: MacMulatorConstants.APPLE_VM)
    }
}
