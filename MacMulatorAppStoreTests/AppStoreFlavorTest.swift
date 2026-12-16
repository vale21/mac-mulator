//
//  AppStoreFlavorTest.swift
//  MacMulatorAppStoreTests
//
//  Only the behavior compiled with APPSTORE: the rest is tested once, in MacMulatorTests.
//

@testable import MacMulator
import XCTest

final class AppStoreFlavorTest: XCTestCase {
    private var root: URL!
    private var savedUseBundledQemu = true
    private var savedQemuPath = ""

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("AppStoreFlavorTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        savedUseBundledQemu = WorkspaceState.shared.useBundledQemu
        savedQemuPath = WorkspaceState.shared.qemuPath
    }

    override func tearDownWithError() throws {
        WorkspaceState.shared.useBundledQemu = savedUseBundledQemu
        WorkspaceState.shared.qemuPath = savedQemuPath
        try? FileManager.default.removeItem(at: root)
    }

    func testHostIsTheSandboxedAppStoreApp() {
        XCTAssertEqual("it.valedev.MacMulator.appstore", Bundle.main.bundleIdentifier)
        XCTAssertNotNil(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"])
    }

    func testBundledQemuIsAlwaysUsed() {
        WorkspaceState.shared.useBundledQemu = false
        WorkspaceState.shared.qemuPath = "/opt/homebrew/bin"
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.qemuPath = "/usr/local/bin"
        vm.useBundledQemu = false

        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath())
        XCTAssertEqual(QemuUtils.bundledQemuPath, QemuUtils.getQemuPath(for: vm))
        XCTAssertTrue(QemuUtils.usesBundledQemu(vm))
        XCTAssertTrue(QemuUtils.isBundledQemu("/usr/local/bin"))
    }

    func testBundledQemuExecutablesAreInTheApp() {
        for executable in [QemuConstants.QEMU_IMG, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC, "swtpm"] {
            XCTAssertTrue(FileManager.default.isExecutableFile(atPath: QemuUtils.bundledQemuPath + "/" + executable), executable)
        }
    }

    func testAppleSMCKeyAndOpenCoreAreNotShipped() throws {
        XCTAssertNil(Bundle.main.url(forResource: "OPENCORE", withExtension: "zip"))

        let executable = try XCTUnwrap(Bundle.main.executableURL)
        // Debug builds keep the code in a separate dylib next to the executable
        let debugDylib = executable.deletingLastPathComponent().appendingPathComponent(executable.lastPathComponent + ".debug.dylib")
        let key = Data("ourhardworkbythesewordsguardedpleasedontsteal".utf8)
        for binary in [executable, debugDylib] where FileManager.default.fileExists(atPath: binary.path) {
            XCTAssertNil(try Data(contentsOf: binary).range(of: key), binary.lastPathComponent)
        }
    }

    func testIntelMacGuestGetsNoAppleSMC() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)
        vm.path = root.path
        vm.memory = 4096
        vm.cpus = 4
        vm.displayResolution = "1280x800x32"

        let command = QemuRunner(virtualMachine: vm).getQemuCommand()

        XCTAssertFalse(command.contains("applesmc"), command)
    }

    func testOnlyAppleVMsAreOfferedForMacOS() {
        XCTAssertFalse(Utils.QEMU_MAC_GUESTS_SUPPORTED)

        let macSubtypes = Utils.getOfferedProfiles(hostArchitecture: QemuConstants.HOST_ARM64).filter { $0.os == QemuConstants.OS_MAC }.map(\.subtype)
        XCTAssertTrue(macSubtypes.contains(QemuConstants.SUB_MAC_SONOMA))
        for qemuOnly in [QemuConstants.SUB_MAC_CATALINA, QemuConstants.SUB_MAC_TIGER, QemuConstants.SUB_MAC_OS_9] {
            XCTAssertFalse(macSubtypes.contains(qemuOnly), qemuOnly)
        }
        XCTAssertTrue(Utils.getOfferedProfiles(hostArchitecture: QemuConstants.HOST_X86_64).allSatisfy { $0.os != QemuConstants.OS_MAC })
    }

    func testClassicMacGuestsLinkToApple() {
        for subtype in [QemuConstants.SUB_MAC_TIGER, QemuConstants.SUB_MAC_OS_9] {
            XCTAssertEqual(QemuConstants.URL_APPLE_COM, Utils.getIUrlForSubType(QemuConstants.OS_MAC, subtype), subtype)
        }
    }

    func testSSHUsesPasswordsOnly() {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        let arguments = Utils.sshArguments(for: vm, destination: "user@localhost", port: 2222)

        XCTAssertTrue(arguments.joined(separator: " ").contains("-o PubkeyAuthentication=no"), arguments.joined(separator: " "))
        XCTAssertEqual("user@localhost", arguments.last)
    }

    func testAppleVMsCannotBecomeFullClones() {
        let apple = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        let qemu = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        XCTAssertFalse(Utils.isFullCloneConversionSupported(apple))
        XCTAssertTrue(Utils.isFullCloneConversionSupported(qemu))
    }

    func testLinkedAppleDrivesCannotBeFlattened() {
        let drive = VirtualDrive(path: root.appendingPathComponent("disk-0.qvd").path, name: "disk-0", format: QemuConstants.FORMAT_ASIF, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
        drive.backingPath = root.appendingPathComponent("template.qvd").path
        let done = expectation(description: "flatten")

        VirtualizationFrameworkDiskImageManager().flattenLinkedDiskImage(drive, root.path) { code, message in
            XCTAssertNotEqual(0, code)
            XCTAssertEqual(NSLocalizedString("DiskImageManager.flattenNotSupported", comment: ""), message)
            done.fulfill()
        }

        wait(for: [done], timeout: 5)
    }

    func testHostSensorsHaveNoTemperaturesNorFans() {
        let snapshot = HostSensorsReader().read(reusingWithin: 0)

        XCTAssertEqual([], snapshot.temperatures)
        XCTAssertEqual([], snapshot.namedTemperatures)
        XCTAssertEqual([], snapshot.fans)
    }

    func testContainerPathsNeedNoBookmark() {
        let defaults = UserDefaults.standard.dictionary(forKey: "securityScopedBookmarks")

        SandboxBookmarks.remember(root)

        XCTAssertTrue(SandboxBookmarks.hasAccess(to: root.appendingPathComponent("disk-0.qvd").path))
        XCTAssertEqual(defaults?.keys.sorted(), UserDefaults.standard.dictionary(forKey: "securityScopedBookmarks")?.keys.sorted())
    }

    func testPathsOutsideTheContainerNeedAGrant() {
        XCTAssertFalse(SandboxBookmarks.hasAccess(to: "/Users/Shared/MacMulator-" + UUID().uuidString + "/disk-0.qvd"))
    }
}
