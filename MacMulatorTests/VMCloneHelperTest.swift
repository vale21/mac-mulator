//
//  VMCloneHelperTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class VMCloneHelperTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!
    private var manager: OverlayRecorder!
    private var cloner: VMCloneHelper!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VMCloneHelperTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
        manager = OverlayRecorder()
        cloner = VMCloneHelper(parentFolder: root.path, diskImageManager: { _ in self.manager })
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCopyOfARegisteredVMGetsANewId() throws {
        let original = try makeVM("Debian")
        let copy = try XCTUnwrap(VirtualMachine.readFromPlist(original.path, MacMulatorConstants.INFO_PLIST))
        copy.path = root.appendingPathComponent("Debian copy.qvm").path
        try FileManager.default.createDirectory(atPath: copy.path, withIntermediateDirectories: true)

        VMCloneHelper.adoptIfCopy(copy, of: [original])

        XCTAssertNotEqual(original.id, copy.id)
        XCTAssertEqual(copy.id, VirtualMachine.readFromPlist(copy.path, MacMulatorConstants.INFO_PLIST)?.id)
    }

    func testSameBundleOrUnknownVMKeepsItsId() throws {
        let original = try makeVM("Debian")
        let reopened = try XCTUnwrap(VirtualMachine.readFromPlist(original.path, MacMulatorConstants.INFO_PLIST))
        let other = try makeVM("Fedora")
        let otherId = other.id

        VMCloneHelper.adoptIfCopy(reopened, of: [original])
        VMCloneHelper.adoptIfCopy(other, of: [original])

        XCTAssertEqual(original.id, reopened.id)
        XCTAssertEqual(otherId, other.id)
    }

    func testCloneNamesAreUnique() throws {
        let fullName = String(format: NSLocalizedString("RootViewController.fullCloneOf", comment: ""), "Debian")
        let linkedName = String(format: NSLocalizedString("RootViewController.linkedCloneOf", comment: ""), "Debian")
        XCTAssertEqual(fullName, cloner.cloneName(of: "Debian", linked: false, existingNames: []))
        XCTAssertEqual(linkedName, cloner.cloneName(of: "Debian", linked: true, existingNames: []))

        // Taken by a VM of the list, then also by a folder
        XCTAssertEqual(fullName + " (2)", cloner.cloneName(of: "Debian", linked: false, existingNames: [fullName]))
        try FileManager.default.createDirectory(atPath: cloner.path(forVMNamed: fullName + " (2)"), withIntermediateDirectories: true)
        XCTAssertEqual(fullName + " (3)", cloner.cloneName(of: "Debian", linked: false, existingNames: [fullName]))
        XCTAssertEqual(root.path + "/X." + MacMulatorConstants.VM_EXTENSION, cloner.path(forVMNamed: "X"))
    }

    func testFullCloneIsAnIndependentCopy() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM)
        template.macAddress = "52:54:00:00:00:01"
        template.writeToPlist()

        let result = clone(template, named: "Copy", linked: false)

        XCTAssertNil(result.error)
        let clonePath = try XCTUnwrap(result.path)
        XCTAssertEqual(cloner.path(forVMNamed: "Copy"), clonePath)
        let clone = try XCTUnwrap(VirtualMachine.readFromPlist(clonePath, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual("Copy", clone.displayName)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, clone.type)
        XCTAssertNotEqual(template.id, clone.id)
        XCTAssertNotEqual(template.macAddress, clone.macAddress)
        XCTAssertEqual("disk-0", try String(contentsOfFile: clonePath + "/disk-0.qvd", encoding: .utf8))
        XCTAssertEqual(MacMulatorConstants.QEMU_TEMPLATE_VM, VirtualMachine.readFromPlist(template.path, MacMulatorConstants.INFO_PLIST)?.type)
    }

    func testFailedFullCloneLeavesNothing() throws {
        let vm = try makeVM("Gone")
        try FileManager.default.removeItem(atPath: vm.path)

        let result = clone(vm, named: "Copy", linked: false)

        XCTAssertNil(result.path)
        XCTAssertNotNil(result.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cloner.path(forVMNamed: "Copy")))
    }

    func testLinkedCloneHasOverlaysOnTheTemplateDisks() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM, drives: [
            ("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2),
            ("nvme-0", QemuConstants.MEDIATYPE_NVME, QemuConstants.FORMAT_QCOW2),
            ("efi-vars-0", QemuConstants.MEDIATYPE_EFI_VARS, QemuConstants.FORMAT_RAW),
        ])

        let result = clone(template, named: "Linked", linked: true)

        XCTAssertNil(result.error)
        let clonePath = try XCTUnwrap(result.path)
        XCTAssertEqual(["disk-0", "nvme-0"], manager.overlays.map(\.name))
        XCTAssertEqual([template.drives[0].path, template.drives[1].path], manager.overlays.map(\.backingPath))
        // The overlays replace the disks; the other files are copied
        XCTAssertEqual("overlay", try String(contentsOfFile: clonePath + "/disk-0.qvd", encoding: .utf8))
        XCTAssertEqual("efi-vars-0", try String(contentsOfFile: clonePath + "/efi-vars-0.fd", encoding: .utf8))
        let clone = try XCTUnwrap(VirtualMachine.readFromPlist(clonePath, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, clone.type)
        XCTAssertEqual([template.drives[0].path, template.drives[1].path, nil], clone.drives.map(\.backingPath))
    }

    func testLinkedCloneNeedsSparseDisks() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM, drives: [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_RAW)])

        let result = clone(template, named: "Linked", linked: true)

        XCTAssertNil(result.path)
        XCTAssertEqual(String(format: NSLocalizedString("RootViewController.linkedCloneFailed", comment: ""), NSLocalizedString("RootViewController.linkedCloneUnsupportedDrives", comment: "")), result.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cloner.path(forVMNamed: "Linked")))
    }

    func testFailedOverlayRemovesTheClone() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM)
        manager.failure = "qemu-img: Could not create"

        let result = clone(template, named: "Linked", linked: true)

        XCTAssertNil(result.path)
        XCTAssertEqual(String(format: NSLocalizedString("RootViewController.linkedCloneFailed", comment: ""), "qemu-img: Could not create"), result.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cloner.path(forVMNamed: "Linked")))
    }

    func testRenamedPathFollowsTheName() throws {
        let vm = try makeVM("Debian")

        XCTAssertNil(cloner.renamedPath(of: vm))

        vm.displayName = "  Debian 13: test/lab "
        XCTAssertEqual(cloner.path(forVMNamed: "Debian 13- test-lab"), cloner.renamedPath(of: vm))

        try FileManager.default.createDirectory(atPath: cloner.path(forVMNamed: "Debian 13- test-lab"), withIntermediateDirectories: true)
        XCTAssertEqual(cloner.path(forVMNamed: "Debian 13- test-lab (2)"), cloner.renamedPath(of: vm))

        vm.displayName = " / "
        XCTAssertEqual(cloner.path(forVMNamed: "-"), cloner.renamedPath(of: vm))
        vm.displayName = "   "
        XCTAssertNil(cloner.renamedPath(of: vm))
    }

    func testMovedTemplateKeepsItsLinkedClones() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM)
        let clone = try makeVM("Clone")
        clone.drives[0].backingPath = template.drives[0].path
        clone.snapshots = [VirtualMachineSnapshot(timestamp: 5, name: "", description: "", driveSnapshotPaths: [clone.path + "/Snapshots/5/disk-0.qvd"], memorySnapshotPath: nil, screenshotPath: nil, running: false)]
        clone.useBundledQemu = false
        clone.qemuPath = qemu.path
        clone.writeToPlist()
        let newPath = cloner.path(forVMNamed: "Renamed")

        try cloner.moveVM(template, to: newPath, dependentClones: [clone])

        XCTAssertEqual(newPath, template.path)
        XCTAssertEqual(newPath + "/disk-0.qvd", template.drives[0].path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: newPath + "/" + MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual([
            ["rebase", "-u", "-b", newPath + "/disk-0.qvd", clone.path + "/disk-0.qvd"],
            ["rebase", "-u", "-b", newPath + "/disk-0.qvd", clone.path + "/Snapshots/5/disk-0.qvd"],
        ], qemu.invocations)
        XCTAssertEqual(newPath + "/disk-0.qvd", clone.drives[0].backingPath)
        XCTAssertEqual(newPath + "/disk-0.qvd", VirtualMachine.readFromPlist(clone.path, MacMulatorConstants.INFO_PLIST)?.drives.first?.backingPath)
    }

    func testFailedMoveRestoresTheBackingFiles() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM)
        let oldDiskPath = template.drives[0].path
        let clone = try makeVM("Clone")
        clone.drives[0].backingPath = oldDiskPath
        clone.useBundledQemu = false
        clone.qemuPath = qemu.path
        // The destination is taken: the move fails after the clone was rebased
        let newPath = cloner.path(forVMNamed: "Taken")
        try FileManager.default.createDirectory(atPath: newPath, withIntermediateDirectories: true)

        XCTAssertThrowsError(try cloner.moveVM(template, to: newPath, dependentClones: [clone]))

        XCTAssertEqual(["-b " + newPath + "/disk-0.qvd", "-b " + oldDiskPath], qemu.invocations.map { $0[2] + " " + $0[3] })
        XCTAssertEqual(oldDiskPath, template.drives[0].path)
        XCTAssertEqual(oldDiskPath, clone.drives[0].backingPath)
    }

    func testFailedRebaseLeavesTheTemplateInPlace() throws {
        let template = try makeVM("Base", type: MacMulatorConstants.QEMU_TEMPLATE_VM)
        let clone = try makeVM("Clone")
        clone.drives[0].backingPath = template.drives[0].path
        clone.useBundledQemu = false
        clone.qemuPath = qemu.path
        try qemu.fail(exitCode: 1, message: "rebase failed")
        let oldPath = template.path

        XCTAssertThrowsError(try cloner.moveVM(template, to: cloner.path(forVMNamed: "Renamed"), dependentClones: [clone]))

        XCTAssertTrue(FileManager.default.fileExists(atPath: oldPath))
        XCTAssertEqual(oldPath, template.path)
    }

    private func clone(_ vm: VirtualMachine, named name: String, linked: Bool) -> (path: String?, error: String?) {
        let done = expectation(description: "clone")
        var result: (String?, String?) = (nil, nil)
        let callback: (String?, String?) -> Void = { path, error in
            XCTAssertTrue(Thread.isMainThread)
            result = (path, error)
            done.fulfill()
        }
        if linked {
            cloner.linkedClone(vm, named: name, uponCompletion: callback)
        } else {
            cloner.fullClone(vm, named: name, uponCompletion: callback)
        }
        wait(for: [done], timeout: 30)
        return result
    }

    private func makeVM(_ name: String, type: String = MacMulatorConstants.QEMU_VM,
                        drives: [(name: String, mediaType: String, format: String)] = [("disk-0", QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_QCOW2)]) throws -> VirtualMachine
    {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: type)
        vm.displayName = name
        let path = cloner.path(forVMNamed: name)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        for (driveName, mediaType, format) in drives {
            vm.addVirtualDrive(VirtualDrive(path: "", name: driveName, format: format, mediaType: mediaType, size: 1))
        }
        VirtualMachine.setupPaths(vm, path)
        for drive in vm.drives {
            try Data(drive.name.utf8).write(to: URL(fileURLWithPath: drive.path))
        }
        vm.writeToPlist()
        return vm
    }
}

private final class OverlayRecorder: DiskImageManager {
    var failure: String?
    private(set) var overlays: [(name: String, backingPath: String?)] = []

    func createDiskImage(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func createLinkedDiskImage(_ virtualDrive: VirtualDrive, backingDrive: VirtualDrive, _ path: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        if let failure {
            DispatchQueue.global().async { callback(1, failure) }
            return
        }
        overlays.append((virtualDrive.name, backingDrive.path))
        try? Data("overlay".utf8).write(to: URL(fileURLWithPath: path + "/" + virtualDrive.name + "." + MacMulatorConstants.DISK_EXTENSION))
        DispatchQueue.global().async { callback(0, nil) }
    }

    func flattenLinkedDiskImage(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func resizeDiskImage(_: VirtualDrive, _: String, shrink _: Bool, progress _: ((Double) -> Void)?, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func getDiskImageInfo(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String) -> Void) {
        callback(0, "")
    }
}
