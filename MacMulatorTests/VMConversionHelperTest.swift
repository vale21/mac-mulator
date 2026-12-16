//
//  VMConversionHelperTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class VMConversionHelperTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!
    private var manager: StubDiskImageManager!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VMConversionHelperTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
        manager = StubDiskImageManager()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testQemuTemplateHasQcow2DisksAndNoRemovableDrivesFirmwareOrSnapshots() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [
            ("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW),
            ("nvme-0", QemuConstants.MEDIATYPE_NVME, QemuConstants.FORMAT_QCOW2),
            ("cdrom-0", QemuConstants.MEDIATYPE_CDROM, QemuConstants.FORMAT_RAW),
            ("efi-0", QemuConstants.MEDIATYPE_EFI, QemuConstants.FORMAT_RAW),
            ("efi-vars-0", QemuConstants.MEDIATYPE_EFI_VARS, QemuConstants.FORMAT_RAW),
            ("opencore-0", QemuConstants.MEDIATYPE_OPENCORE, QemuConstants.FORMAT_RAW),
        ])
        let efiPath = vm.drives[3].path
        try FileManager.default.createDirectory(atPath: vm.path + "/Snapshots/42", withIntermediateDirectories: true)
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 42, name: "s", description: "", driveSnapshotPaths: [], memorySnapshotPath: nil, screenshotPath: nil, running: false)]

        XCTAssertNil(convert(vm, .convertToTemplate))

        XCTAssertEqual(MacMulatorConstants.QEMU_TEMPLATE_VM, vm.type)
        XCTAssertEqual(["disk-0", "nvme-0", "efi-vars-0"], vm.drives.map(\.name))
        XCTAssertEqual([QemuConstants.FORMAT_QCOW2, QemuConstants.FORMAT_QCOW2], vm.drives.prefix(2).map(\.format))
        XCTAssertEqual(1, qemu.invocations.count)
        XCTAssertEqual(["convert", "-p", "-f", "raw", "-O", "qcow2"], qemu.invocations.first.map { Array($0.prefix(6)) })
        XCTAssertFalse(FileManager.default.fileExists(atPath: efiPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/Snapshots"))
        XCTAssertTrue(vm.snapshots?.isEmpty ?? true)
        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(MacMulatorConstants.QEMU_TEMPLATE_VM, saved.type)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, saved.drives.first?.format)
    }

    func testAppleTemplate() throws {
        let vm = try makeVM(type: MacMulatorConstants.APPLE_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_ASIF)])

        XCTAssertNil(convert(vm, .convertToTemplate))

        if #available(macOS 27.0, *) {
            XCTAssertEqual(MacMulatorConstants.APPLE_TEMPLATE_VM, vm.type)
        } else {
            XCTAssertEqual(MacMulatorConstants.APPLE_VM, vm.type)
        }
        XCTAssertTrue(qemu.invocations.isEmpty)
    }

    func testFailedTemplateConversionKeepsTheVM() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW)])
        try qemu.fail(exitCode: 1, message: "No space left on device")

        let error = convert(vm, .convertToTemplate)

        XCTAssertEqual("No space left on device", error?.trimmingCharacters(in: .whitespacesAndNewlines))
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, vm.type)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, vm.drives.first?.format)
        XCTAssertEqual("disk-0", try String(contentsOfFile: vm.drives[0].path, encoding: .utf8))
    }

    func testProgressCoversAllDrives() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [
            ("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW),
            ("disk-1", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW),
        ])
        var progress: [Double] = []
        let lock = NSLock()

        XCTAssertNil(convert(vm, .convertToTemplate, progress: { value in lock.withLock { progress.append(value) } }))

        let values = lock.withLock { progress }
        XCTAssertTrue(values.allSatisfy { (0 ... 100).contains($0) }, "\(values)")
        XCTAssertTrue(values.contains(25), "\(values)")
        XCTAssertTrue(values.contains(75), "\(values)")
        XCTAssertEqual(100, values.last)
    }

    func testAppleVMBecomesAQemuVM() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeVM(type: MacMulatorConstants.APPLE_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW)])
        vm.networkDevice = QemuConstants.ATTACHMENT_BRIDGED
        vm.physicalBridgeNetworkDevice = "en0"
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)

        XCTAssertNil(convert(vm, .convertToQemu))

        XCTAssertEqual(MacMulatorConstants.QEMU_VM, vm.type)
        XCTAssertEqual(Utils.getNetworkForSubType(vm.os, vm.subtype, MacMulatorConstants.QEMU_VM), vm.networkDevice)
        XCTAssertNil(vm.physicalBridgeNetworkDevice)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0"))
        // RAW drives are used by Qemu as they are
        XCTAssertTrue(qemu.invocations.isEmpty)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.type)
    }

    func testQemuVMBecomesAnAppleVM() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW)])

        XCTAssertNil(convert(vm, .convertToApple))

        XCTAssertEqual(MacMulatorConstants.APPLE_VM, vm.type)
        let identifier = try Data(contentsOf: URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"))
        XCTAssertFalse(identifier.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0"))
        XCTAssertEqual(MacMulatorConstants.APPLE_VM, VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.type)
    }

    func testFailedConversionToAppleKeepsTheQemuVM() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)])
        try qemu.fail(exitCode: 1, message: "Could not open")

        XCTAssertNotNil(convert(vm, .convertToApple))

        XCTAssertEqual(MacMulatorConstants.QEMU_VM, vm.type)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, vm.drives.first?.format)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"))
    }

    func testLinkedCloneBecomesAFullClone() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [
            ("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2),
            ("disk-1", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2),
        ])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        var progress: [Double] = []

        XCTAssertNil(convert(vm, .convertToFullClone, progress: { progress.append($0) }))

        XCTAssertEqual(["disk-0"], manager.flattened)
        XCTAssertFalse(vm.hasLinkedDrives)
        XCTAssertEqual([100], progress)
        XCTAssertNil(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.first?.backingPath)
    }

    func testFailedFlattenKeepsTheLink() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        manager.flattenResult = (1, "Template missing")

        XCTAssertEqual("Template missing", convert(vm, .convertToFullClone))

        XCTAssertTrue(vm.hasLinkedDrives)
    }

    func testLinkedSnapshotsPreventAFullClone() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 1, name: "", description: "", driveSnapshotPaths: [vm.path + "/Snapshots/1/disk-0.qvd"], memorySnapshotPath: nil, screenshotPath: nil, running: false)]
        manager.info = "image: disk-0.qvd\nfile format: qcow2\nbacking file: /Templates/Base.qvm/disk-0.qvd\n"

        XCTAssertEqual(NSLocalizedString("ConvertVMViewController.linkedSnapshotsPreventFullClone", comment: ""), convert(vm, .convertToFullClone))

        XCTAssertEqual([vm.path + "/Snapshots/1/disk-0.qvd"], manager.inspected)
        XCTAssertTrue(manager.flattened.isEmpty)
        XCTAssertTrue(vm.hasLinkedDrives)
    }

    func testStandaloneSnapshotsAllowAFullClone() throws {
        let vm = try makeVM(type: MacMulatorConstants.APPLE_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_ASIF)])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 1, name: "", description: "", driveSnapshotPaths: [vm.path + "/Snapshots/1/disk-0.qvd"], memorySnapshotPath: nil, screenshotPath: nil, running: false)]
        manager.info = "Image Format: ASIF\n\tSize Info:\n"

        XCTAssertNil(convert(vm, .convertToFullClone))

        XCTAssertEqual(["disk-0"], manager.flattened)
    }

    func testSnapshotOfAnUnknownDrivePreventsAFullClone() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 1, name: "", description: "", driveSnapshotPaths: [vm.path + "/Snapshots/1/removed.qvd"], memorySnapshotPath: nil, screenshotPath: nil, running: false)]

        XCTAssertEqual(NSLocalizedString("ConvertVMViewController.linkedSnapshotsPreventFullClone", comment: ""), convert(vm, .convertToFullClone))
        XCTAssertTrue(manager.inspected.isEmpty)
    }

    func testUnreadableSnapshotPreventsAFullClone() throws {
        let vm = try makeVM(type: MacMulatorConstants.QEMU_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)])
        vm.drives[0].backingPath = "/Templates/Base.qvm/disk-0.qvd"
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 1, name: "", description: "", driveSnapshotPaths: [vm.path + "/Snapshots/1/disk-0.qvd"], memorySnapshotPath: nil, screenshotPath: nil, running: false)]
        manager.infoCode = 1
        manager.info = "qemu-img: Could not open"

        XCTAssertEqual("qemu-img: Could not open", convert(vm, .convertToFullClone))
        XCTAssertTrue(manager.flattened.isEmpty)
    }

    private func convert(_ vm: VirtualMachine, _ operation: VMConversionOperation, progress: ((Double) -> Void)? = nil) -> String? {
        guard #available(macOS 13.0, *) else { return "unsupported" }
        let converter = VMConversionHelper(diskImageConverter: DiskImageConversionHelper(qemuPath: qemu.path), diskImageManager: { _ in self.manager })
        converter.progress = progress
        let done = expectation(description: "conversion")
        var result: String?
        converter.convert(vm, operation: operation) { error in
            XCTAssertTrue(Thread.isMainThread)
            result = error
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    private func makeVM(type: String, drives: [(name: String, mediaType: String, format: String)]) throws -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64, type: type)
        vm.path = root.appendingPathComponent("Debian." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        for (name, mediaType, format) in drives {
            let drive = VirtualDrive(path: "", name: name, format: format, mediaType: mediaType, size: 1)
            if mediaType == QemuConstants.MEDIATYPE_CDROM {
                drive.path = root.appendingPathComponent("install.iso").path
            }
            vm.addVirtualDrive(drive)
        }
        VirtualMachine.setupPaths(vm, vm.path)
        for drive in vm.drives {
            try Data(drive.name.utf8).write(to: URL(fileURLWithPath: drive.path))
        }
        vm.writeToPlist()
        return vm
    }
}

private final class StubDiskImageManager: DiskImageManager {
    var info = ""
    var infoCode: Int32 = 0
    var flattenResult: (Int32, String?) = (0, nil)
    private(set) var inspected: [String] = []
    private(set) var flattened: [String] = []

    func createDiskImage(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func createLinkedDiskImage(_: VirtualDrive, backingDrive _: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func flattenLinkedDiskImage(_ virtualDrive: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        if flattenResult.0 == 0 {
            flattened.append(virtualDrive.name)
        }
        DispatchQueue.global().async { callback(self.flattenResult.0, self.flattenResult.1) }
    }

    func resizeDiskImage(_: VirtualDrive, _: String, shrink _: Bool, progress _: ((Double) -> Void)?, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func getDiskImageInfo(_ virtualDrive: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String) -> Void) {
        inspected.append(virtualDrive.path)
        DispatchQueue.global().async { callback(self.infoCode, self.info) }
    }
}
