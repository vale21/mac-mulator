//
//  UtilsHelpersTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class UtilsHelpersTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("UtilsHelpersTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testVirtFSSharesGetValidUniqueTagsAndPinnedSlots() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        let longName = String(repeating: "x", count: 40)
        vm.sharedFolders = try [
            folder("a/My Docs (2026)"),
            folder("a/data"),
            folder("b/data", readOnly: true),
            folder("c/data"),
            // Decomposed, as file system paths are: the accent becomes "_" and its letter stays
            folder("Cafe\u{301}"),
            folder("a/" + longName),
            folder("b/" + longName),
        ]

        let shares = QemuUtils.virtFSShares(for: vm)

        XCTAssertEqual(["mm.My_Docs__2026_", "mm.data", "mm.data_2", "mm.data_3", "mm.Cafe_",
                        "mm." + String(repeating: "x", count: 28), "mm." + String(repeating: "x", count: 26) + "_2"], shares.map(\.tag))
        XCTAssertTrue(shares.allSatisfy { $0.tag.utf8.count <= 31 })
        XCTAssertEqual([false, false, true, false, false, false, false], shares.map(\.readOnly))
        XCTAssertEqual(Array(0x10 ... 0x16), shares.compactMap(\.pciSlot))
        XCTAssertEqual(vm.sharedFolders?.map(\.path), shares.map(\.path))
    }

    func testVirtFSSharesFollowTheShareWideReadOnlyFlag() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.sharedFolders = try [folder("one"), folder("two")]
        vm.sharedFoldersReadOnly = true

        XCTAssertEqual([true, true], QemuUtils.virtFSShares(for: vm).map(\.readOnly))
    }

    func testVirtFSSharesAreLimitedToThePinnedSlots() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        // A missing folder still takes its place among the first ones, as the Shared Folders pane shows
        vm.sharedFolders = try [SharedFolder(path: root.path + "/missing", readOnly: false)] + (0 ..< 9).map { try folder("f\($0)") }

        let shares = QemuUtils.virtFSShares(for: vm)

        XCTAssertEqual(QemuUtils.virtFSPinnedSlots.count, Utils.virtFSSharesLimit(vm))
        XCTAssertEqual((0 ..< 7).map { "mm.f\($0)" }, shares.map(\.tag))
        XCTAssertEqual(Array(0x10 ... 0x16), shares.compactMap(\.pciSlot))
    }

    func testVirtFSSharesOfPowerPCGuestsAreNotLimited() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_PPC64)
        vm.sharedFolders = try (0 ..< 10).map { try folder("f\($0)") }

        let shares = QemuUtils.virtFSShares(for: vm)

        XCTAssertNil(Utils.virtFSSharesLimit(vm))
        XCTAssertEqual(10, shares.count)
        XCTAssertTrue(shares.allSatisfy { $0.pciSlot == nil })
    }

    func testRemoveDuplicateVideoAdapters() {
        XCTAssertEqual([QemuConstants.VGA_VIRTIO_GPU, QemuConstants.VGA_QXL_VGA, "VGA", "virtio-vga"],
                       QemuUtils.removeDuplicateVideoAdapters([QemuConstants.VGA_VIRTIO_GPU_PCI, QemuConstants.VGA_VIRTIO_GPU, QemuConstants.VGA_VIRTIO_GPU_GL_PCI,
                                                               QemuConstants.VGA_VIRTIO_GPU_GL, QemuConstants.VGA_QXL, QemuConstants.VGA_QXL_VGA,
                                                               QemuConstants.VGA_APPLE_GFX_PCI, "VGA", "virtio-vga-gl", "virtio-vga", QemuConstants.VGA_APPLE_GFX_MMIO]))
        XCTAssertEqual([QemuConstants.VGA_VIRTIO_GPU_GL, QemuConstants.VGA_VIRTIO_GPU_GL_DEVICE],
                       QemuUtils.removeDuplicateVideoAdapters([QemuConstants.VGA_VIRTIO_GPU_GL_PCI, QemuConstants.VGA_VIRTIO_GPU_GL_DEVICE]))
        XCTAssertEqual(["virtio-gpu-device"], QemuUtils.removeDuplicateVideoAdapters([QemuConstants.VGA_VIRTIO_GPU_GL_DEVICE, "virtio-gpu-device"]))
        XCTAssertEqual([], QemuUtils.removeDuplicateVideoAdapters([]))
    }

    func testQemuCommandTrust() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        vm.path = root.path
        defer { forgetTrust(of: vm) }

        vm.qemuCommand = nil
        XCTAssertTrue(QemuUtils.isQemuCommandTrusted(vm))

        vm.qemuCommand = "qemu-system-aarch64 -M virt"
        XCTAssertFalse(QemuUtils.isQemuCommandTrusted(vm))
        QemuUtils.trustQemuCommand(of: vm)
        XCTAssertTrue(QemuUtils.isQemuCommandTrusted(vm))

        vm.qemuCommand = "qemu-system-aarch64 -M virt -device evil"
        XCTAssertFalse(QemuUtils.isQemuCommandTrusted(vm))

        let moved = VirtualMachineFactory.makeVirtualMachine()
        moved.path = root.path + "/elsewhere"
        moved.qemuCommand = "qemu-system-aarch64 -M virt"
        XCTAssertFalse(QemuUtils.isQemuCommandTrusted(moved))
    }

    func testSSHArgumentsThroughThePortMapping() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.path = root.path
        vm.portMappings = [PortMapping(name: "HTTP", vmPort: 80, hostPort: 8080), PortMapping(name: "SSH", vmPort: 22, hostPort: 2222)]
        vm.guestUserName = "vale"

        XCTAssertTrue(QemuUtils.usesSSHPortMapping(vm))
        XCTAssertEqual(2222, QemuUtils.sshPortMapping(for: vm)?.hostPort)
        let arguments = try XCTUnwrap(QemuUtils.sshArguments(for: vm))
        XCTAssertEqual("vale@localhost", arguments.last)
        XCTAssertEqual(["-p", "2222"], Array(arguments.dropLast().suffix(2)))
        XCTAssertTrue(arguments.contains("ConnectTimeout=10"))
        XCTAssertTrue(arguments.contains("StrictHostKeyChecking=accept-new"))
        let knownHosts = try XCTUnwrap(arguments.first { $0.hasPrefix("UserKnownHostsFile=") })
        XCTAssertTrue(knownHosts.hasSuffix("/MacMulator/known_hosts/" + String(Utils.stableHash(root.path), radix: 16) + "\""))

        vm.guestUserName = nil
        XCTAssertEqual("localhost", QemuUtils.sshArguments(for: vm)?.last)

        vm.portMappings = [PortMapping(name: "HTTP", vmPort: 80, hostPort: 8080)]
        XCTAssertNil(QemuUtils.sshArguments(for: vm))
    }

    func testOnlyUserModeNetworksUseTheSSHPortMapping() {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        vm.networkMode = nil
        XCTAssertTrue(QemuUtils.usesSSHPortMapping(vm))
        vm.networkMode = QemuConstants.NETWORK_MODE_BRIDGED
        XCTAssertFalse(QemuUtils.usesSSHPortMapping(vm))
        vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
        XCTAssertFalse(QemuUtils.usesSSHPortMapping(vm))
        vm.networkMode = QemuConstants.NETWORK_MODE_USER
        vm.type = MacMulatorConstants.APPLE_VM
        XCTAssertFalse(QemuUtils.usesSSHPortMapping(vm))
    }

    func testGuestUserName() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        XCTAssertNil(Utils.guestUserName(vm))

        let fields: [String: Any] = ["userFullName": "Vale", "userName": "provisioned", "automaticLogin": false, "enableSSh": true, "passwordKeychainId": "id"]
        vm.provisioningInformation = try PropertyListDecoder().decode(ProvisioningInformation.self, from: PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0))
        XCTAssertEqual("provisioned", Utils.guestUserName(vm))

        vm.guestUserName = "chosen"
        XCTAssertEqual("chosen", Utils.guestUserName(vm))
        vm.guestUserName = ""
        XCTAssertNil(Utils.guestUserName(vm))
    }

    func testFreeHostPorts() throws {
        let (busy, busyListener) = try listeningPort()
        defer { close(busyListener) }
        let free = try unusedPort()
        let other = try unusedPort()

        XCTAssertTrue(Utils.isHostPortInUse(busy))
        XCTAssertFalse(Utils.isHostPortInUse(free))

        XCTAssertEqual(free, Utils.freeHostPort(preferred: [80, busy, free], fallbackStart: 60000))
        // A port handed out once is not handed out again
        XCTAssertNotEqual(free, Utils.freeHostPort(preferred: [free], fallbackStart: 60000))
        XCTAssertEqual(other, Utils.freeHostPort(preferred: [busy, other], fallbackStart: 60000, excluding: [other - 1]))

        let fallback = try XCTUnwrap(Utils.freeHostPort(preferred: [], fallbackStart: 0))
        XCTAssertTrue(MacMulatorConstants.ASSIGNABLE_HOST_PORTS.contains(fallback))
    }

    func testFormatMemory() {
        let separator = Locale.current.decimalSeparator ?? "."
        XCTAssertEqual("512 MB", Utils.formatMemory(512))
        XCTAssertEqual("1023 MB", Utils.formatMemory(1023))
        XCTAssertEqual("1 GB", Utils.formatMemory(1024))
        XCTAssertEqual("1" + separator + "5 GB", Utils.formatMemory(1536))
        XCTAssertEqual("1" + separator + "25 GB", Utils.formatMemory(1280))
        XCTAssertEqual("16 GB", Utils.formatMemory(16384))
    }

    func testFormatTime() {
        let second = NSLocalizedString("Utils.second", comment: "")
        let seconds = NSLocalizedString("Utils.seconds", comment: "")
        let minute = NSLocalizedString("Utils.minute", comment: "")
        let minutes = NSLocalizedString("Utils.minutes", comment: "")
        let hour = NSLocalizedString("Utils.hour", comment: "")
        let hours = NSLocalizedString("Utils.hours", comment: "")

        XCTAssertEqual("0 " + seconds, Utils.formatTime(0))
        XCTAssertEqual("1 " + second, Utils.formatTime(1.4))
        XCTAssertEqual("30 " + seconds, Utils.formatTime(30))
        XCTAssertEqual("39 " + seconds, Utils.formatTime(39))
        XCTAssertEqual(NSLocalizedString("Utils.lessThanAMinute", comment: ""), Utils.formatTime(40))
        XCTAssertEqual(NSLocalizedString("Utils.lessThanAMinute", comment: ""), Utils.formatTime(50))
        XCTAssertEqual("1 " + minute, Utils.formatTime(60))
        XCTAssertEqual("1 " + minute, Utils.formatTime(65))
        XCTAssertEqual("1 " + minute + ", 10 " + seconds, Utils.formatTime(75))
        XCTAssertEqual("2 " + minutes, Utils.formatTime(125))
        XCTAssertEqual("2 " + minutes + ", 30 " + seconds, Utils.formatTime(150))
        XCTAssertEqual("10 " + minutes, Utils.formatTime(600))
        XCTAssertEqual("1 " + hour, Utils.formatTime(3600))
        XCTAssertEqual("1 " + hour + ", 1 " + minute, Utils.formatTime(3660))
        XCTAssertEqual("1 " + hour + ", 1 " + minute, Utils.formatTime(3700))
        XCTAssertEqual("1 " + hour + ", 30 " + minutes, Utils.formatTime(5400))
        XCTAssertEqual("2 " + hours, Utils.formatTime(7200))
        XCTAssertEqual("2 " + hours + ", 1 " + minute, Utils.formatTime(7260))
        XCTAssertEqual("2 " + hours + ", 59 " + minutes, Utils.formatTime(10799))
    }

    func testComputeTimeRemaining() {
        let now = Int64(Date().timeIntervalSince1970)

        XCTAssertEqual(Utils.formatTime(0), Utils.computeTimeRemaining(startTime: now, progress: 0))
        // A quarter done in 100 seconds: 300 seconds to go
        XCTAssertEqual(Utils.formatTime(300), Utils.computeTimeRemaining(startTime: now - 100, progress: 25))
    }

    func testDriveSizeFromQemuImgInfo() {
        let info = """
        image: disk-0.qvd
        file format: qcow2
        virtual size: 64 GiB (68719476736 bytes)
        disk size: 1.2 GiB
        """
        XCTAssertEqual(64, Utils.extractDriveSize(info))
        XCTAssertNil(Utils.extractDriveSize("virtual size: 512 MiB (536870912 bytes)"))
        XCTAssertNil(Utils.extractDriveSize("file format: raw"))
    }

    func testResolutionHelpers() {
        XCTAssertEqual([1920, 1080], Utils.getResolutionElements("1920x1080x32"))
        XCTAssertEqual([1280, 800], Utils.getResolutionElements("1280x800"))
        XCTAssertEqual("1920x1080", Utils.getResolutionOnly("1920x1080x32"))
        XCTAssertEqual(["0", "25"], Utils.getOriginElements("0;25"))
    }

    func testStringAndPathHelpers() {
        XCTAssertEqual("abc", Utils.truncateString("abc", 3))
        XCTAssertEqual("ab...", Utils.truncateString("abcd", 2))
        XCTAssertEqual("/VMs", Utils.cleanFolderPath("/VMs/"))
        XCTAssertEqual("/VMs", Utils.cleanFolderPath("/VMs"))
        XCTAssertEqual("/VMs/Linux", Utils.getParentDir("/VMs/Linux/disk.qvd"))
        XCTAssertEqual("", Utils.getParentDir("/VMs"))
        XCTAssertEqual("disk.qvd", Utils.getParentDir("disk.qvd"))
        XCTAssertTrue(Utils.isVHDXImage("/images/Windows.VHDX"))
        XCTAssertTrue(Utils.isVHDXImage("/images/windows.vhdx"))
        XCTAssertFalse(Utils.isVHDXImage("/images/windows.vhd"))
        XCTAssertEqual("/opt/my qemu (1)", Utils.unescape("/opt/my\\ qemu\\ \\(1\\)"))
        XCTAssertEqual("'Bob'\\''s VM'", Utils.shellQuote("Bob's VM"))
    }

    func testStableHashIsFNV1a() {
        XCTAssertEqual(0xCBF2_9CE4_8422_2325, Utils.stableHash(""))
        XCTAssertEqual(0xAF63_DC4C_8601_EC8C, Utils.stableHash("a"))
        XCTAssertEqual(0x8594_4171_F739_67E8, Utils.stableHash("foobar"))
    }

    func testDriveLookups() {
        let efi = makeDrive("efi-0", QemuConstants.MEDIATYPE_EFI)
        let secureEfi = makeDrive("efi-secure-0", QemuConstants.MEDIATYPE_EFI_SECURE)
        let opencore = makeDrive("opencore-0", QemuConstants.MEDIATYPE_OPENCORE)
        let nvram = makeDrive("nvram-0", QemuConstants.MEDIATYPE_NVRAM)
        let rawDisk = makeDrive("disk-0", QemuConstants.MEDIATYPE_DISK, format: QemuConstants.FORMAT_RAW)
        let qcowDisk = makeDrive("disk-1", QemuConstants.MEDIATYPE_DISK)
        let rawNvme = makeDrive("nvme-0", QemuConstants.MEDIATYPE_NVME, format: QemuConstants.FORMAT_RAW)
        let usb = makeDrive("usb-0", QemuConstants.MEDIATYPE_USB)
        let cdrom = makeDrive("cdrom-0", QemuConstants.MEDIATYPE_CDROM)
        let usbCdrom = makeDrive("usb-cdrom-0", QemuConstants.MEDIATYPE_USB_CDROM)
        let ipsw = makeDrive("ipsw-0", QemuConstants.MEDIATYPE_IPSW)
        let drives = [cdrom, qcowDisk, usb, efi, rawDisk, secureEfi, nvram, opencore, rawNvme, usbCdrom, ipsw]

        XCTAssertTrue(Utils.findEfiDrive(drives) === efi)
        XCTAssertTrue(Utils.findNvramDrive(drives) === nvram)
        XCTAssertTrue(Utils.findUSBInstallDrive(drives) === usb)
        XCTAssertEqual(["efi-0", "efi-secure-0", "opencore-0"], Utils.findFirmwareDrives(drives).map(\.name))
        XCTAssertEqual(["disk-0", "nvme-0"], Utils.findRawDrives(drives).map(\.name))
        XCTAssertEqual(["cdrom-0", "usb-0", "usb-cdrom-0", "ipsw-0"], Utils.findExternalDrives(drives).map(\.name))
        XCTAssertNil(Utils.findEfiDrive([cdrom]))
        XCTAssertNil(Utils.findNvramDrive([]))
        XCTAssertNil(Utils.findUSBInstallDrive([cdrom]))
    }

    func testSortDrivesPutsFirmwareFirstAndKeepsTheRest() {
        let vm = VirtualMachineFactory.makeVirtualMachine(drives: [
            makeDrive("cdrom-0", QemuConstants.MEDIATYPE_CDROM),
            makeDrive("usb-0", QemuConstants.MEDIATYPE_USB),
            makeDrive("disk-0", QemuConstants.MEDIATYPE_DISK),
            makeDrive("nvme-0", QemuConstants.MEDIATYPE_NVME),
            makeDrive("opencore-0", QemuConstants.MEDIATYPE_OPENCORE),
            makeDrive("efi-vars-0", QemuConstants.MEDIATYPE_EFI_VARS),
            makeDrive("efi-0", QemuConstants.MEDIATYPE_EFI),
        ])

        Utils.sortDrives(vm)

        XCTAssertEqual(["efi-0", "efi-vars-0", "opencore-0", "disk-0", "nvme-0", "cdrom-0", "usb-0"], vm.drives.map(\.name))
    }

    func testDescriptions() {
        XCTAssertEqual(QemuConstants.HOST_DESC_X86_64, Utils.describeArchitecture(QemuConstants.HOST_X86_64))
        XCTAssertEqual(QemuConstants.HOST_DESC_ARM64, Utils.describeArchitecture(QemuConstants.HOST_ARM64))
        XCTAssertEqual("", Utils.describeArchitecture(nil))
        XCTAssertEqual("", Utils.describeArchitecture("sparc"))
        XCTAssertEqual(QemuConstants.SUB_MAC_SONOMA, Utils.getMacOSSubType(QemuConstants.DESC_MAC_SONOMA))
        XCTAssertEqual(QemuConstants.SUB_MAC_GENERIC, Utils.getMacOSSubType("macOS 99"))
        XCTAssertEqual(QemuConstants.SUB_MAC_GENERIC, Utils.getMacOSSubType(nil))
        XCTAssertEqual(QemuConstants.HD, QemuUtils.getDriveTypeDescription(QemuConstants.MEDIATYPE_DISK))
        XCTAssertEqual(QemuConstants.CD, QemuUtils.getDriveTypeDescription(QemuConstants.MEDIATYPE_CDROM))
        XCTAssertEqual(QemuConstants.NVME, QemuUtils.getDriveTypeDescription(QemuConstants.MEDIATYPE_NVME))
        XCTAssertEqual("(Plain data)", QemuUtils.getDriveFormatDescription(QemuConstants.FORMAT_RAW))
        XCTAssertEqual("", QemuUtils.getDriveFormatDescription(QemuConstants.FORMAT_VHDX))
    }

    func testVMKinds() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        XCTAssertTrue(Utils.isQemuVirtualMachine(vm))
        XCTAssertFalse(Utils.isVMTemplate(vm))
        vm.type = nil
        XCTAssertTrue(Utils.isQemuVirtualMachine(vm))
        vm.type = MacMulatorConstants.QEMU_TEMPLATE_VM
        XCTAssertTrue(Utils.isVMTemplate(vm))
        XCTAssertFalse(Utils.isQemuVirtualMachine(vm))
        vm.type = MacMulatorConstants.APPLE_TEMPLATE_VM
        XCTAssertTrue(Utils.isVMTemplate(vm))
        vm.type = MacMulatorConstants.APPLE_VM
        XCTAssertFalse(Utils.isVMTemplate(vm))
        XCTAssertFalse(Utils.isQemuVirtualMachine(vm))
    }

    private func folder(_ relativePath: String, readOnly: Bool = false) throws -> SharedFolder {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return SharedFolder(path: url.path, readOnly: readOnly)
    }

    private func makeDrive(_ name: String, _ mediaType: String, format: String = QemuConstants.FORMAT_QCOW2) -> VirtualDrive {
        VirtualDrive(path: "/" + name, name: name, format: format, mediaType: mediaType, size: 0)
    }

    private func forgetTrust(of vm: VirtualMachine) {
        var trusted = UserDefaults.standard.dictionary(forKey: MacMulatorConstants.PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS) ?? [:]
        trusted.removeValue(forKey: vm.path)
        UserDefaults.standard.set(trusted, forKey: MacMulatorConstants.PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS)
    }

    /// A TCP port bound by a listening socket, which the caller closes
    private func listeningPort() throws -> (Int32, Int32) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_ANY
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(descriptor, $0, length) == 0 && Darwin.listen(descriptor, 1) == 0 && getsockname(descriptor, $0, &length) == 0 }
        }
        guard bound else {
            close(descriptor)
            throw XCTSkip("Cannot bind a TCP port: " + String(cString: strerror(errno)))
        }
        return (Int32(UInt16(bigEndian: address.sin_port)), descriptor)
    }

    private func unusedPort() throws -> Int32 {
        let (port, descriptor) = try listeningPort()
        close(descriptor)
        return port
    }
}
