//
//  VirtualMachineModelTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class VirtualMachineModelTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VirtualMachineModelTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testSharedFolderReadOnlyFlags() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        let first = SharedFolder(path: "/Users/vale/Documents", readOnly: false)
        let second = SharedFolder(path: "/Users/vale/Music", readOnly: false)
        vm.addSharedFolder(first)
        vm.addSharedFolder(second)

        XCTAssertFalse(vm.isSharedFoldersShareReadOnly)
        XCTAssertFalse(vm.isSharedFolderReadOnly(first))

        second.readOnly = true
        XCTAssertTrue(vm.isSharedFoldersShareReadOnly)
        XCTAssertFalse(vm.isSharedFolderReadOnly(first))
        XCTAssertTrue(vm.isSharedFolderReadOnly(second))

        vm.setSharedFoldersReadOnly(true)
        XCTAssertTrue(vm.isSharedFolderReadOnly(first))
        XCTAssertTrue(first.readOnly)
        XCTAssertTrue(vm.isSharedFoldersShareReadOnly)

        vm.setSharedFoldersReadOnly(false)
        XCTAssertFalse(vm.isSharedFoldersShareReadOnly)
        XCTAssertFalse(second.readOnly)
    }

    func testMakingOneFolderWritableKeepsTheOthersReadOnly() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        let first = SharedFolder(path: "/a", readOnly: false)
        let second = SharedFolder(path: "/b", readOnly: false)
        vm.sharedFolders = [first, second]
        vm.sharedFoldersReadOnly = true

        vm.setSharedFolder(first, readOnly: false)

        XCTAssertEqual(false, vm.sharedFoldersReadOnly)
        XCTAssertFalse(vm.isSharedFolderReadOnly(first))
        XCTAssertTrue(vm.isSharedFolderReadOnly(second))
    }

    func testSharedFoldersAreAddedAndRemovedWithNotifications() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        XCTAssertFalse(vm.containsSharedFolder("/a"))

        expectation(forNotification: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: vm)
        vm.addSharedFolder(SharedFolder(path: "/a", readOnly: false))
        waitForExpectations(timeout: 1)
        XCTAssertTrue(vm.containsSharedFolder("/a"))
        XCTAssertEqual("a", vm.sharedFolders?.first?.name)

        vm.removeSharedFolder("/missing")
        XCTAssertEqual(1, vm.sharedFolders?.count)

        expectation(forNotification: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: vm)
        vm.removeSharedFolder("/a")
        waitForExpectations(timeout: 1)
        XCTAssertFalse(vm.containsSharedFolder("/a"))
    }

    func testSnapshotsAreAddedAndRemovedWithNotifications() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        vm.snapshots = nil

        expectation(forNotification: MacMulatorConstants.SNAPSHOTS_CHANGED_NOTIFICATION, object: vm)
        vm.addSnapshot(snapshot(1))
        waitForExpectations(timeout: 1)
        vm.addSnapshot(snapshot(2))
        XCTAssertEqual([1, 2], vm.snapshots?.map(\.timestamp))

        let notified = expectation(forNotification: MacMulatorConstants.SNAPSHOTS_CHANGED_NOTIFICATION, object: vm)
        notified.isInverted = true
        vm.removeSnapshot(3)
        wait(for: [notified], timeout: 0.1)

        vm.removeSnapshot(1)
        XCTAssertEqual([2], vm.snapshots?.map(\.timestamp))
    }

    func testDrivesAreAddedAndRemovedByPath() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        let usb1 = VirtualDrive(path: "/images/a.img", name: "usb-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_USB, size: 0)
        let usb2 = VirtualDrive(path: "/images/b.img", name: "usb-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_USB, size: 0)
        vm.addVirtualDrive(usb1)
        vm.addVirtualDrive(usb2)

        XCTAssertTrue(vm.containsVirtualDrive("/images/b.img"))
        vm.removeVirtualDrive("/images/a.img")
        XCTAssertFalse(vm.containsVirtualDrive("/images/a.img"))
        XCTAssertTrue(vm.drives.first === usb2)
        vm.removeVirtualDrive("/images/missing.img")
        XCTAssertEqual(1, vm.drives.count)
    }

    func testIdentityAndClones() {
        let vm = VirtualMachineFactory.makeVirtualMachine()
        let id = vm.id

        XCTAssertEqual(id, vm.id)
        let copy = VirtualMachineFactory.makeVirtualMachine()
        XCTAssertNotEqual(vm, copy)

        vm.assignNewIdForClone()
        XCTAssertNotEqual(id, vm.id)
        XCTAssertEqual(vm, vm)
        XCTAssertEqual(1, Set([vm, vm]).count)
    }

    func testSetupPathsRebasesDrivesAndSnapshots() {
        let vm = VirtualMachineFactory.makeVirtualMachine(drives: [
            drive("disk-0", QemuConstants.MEDIATYPE_DISK),
            drive("nvme-0", QemuConstants.MEDIATYPE_NVME),
            drive("efi-0", QemuConstants.MEDIATYPE_EFI),
            drive("efi-vars-0", QemuConstants.MEDIATYPE_EFI_VARS),
            drive("opencore-0", QemuConstants.MEDIATYPE_OPENCORE),
            drive("cdrom-0", QemuConstants.MEDIATYPE_CDROM, path: "/ISOs/linux.iso"),
        ])
        vm.snapshots = [VirtualMachineSnapshot(timestamp: 42, name: "s", description: "", driveSnapshotPaths: ["/old/place/Snapshots/42/disk-0.qvd"],
                                               memorySnapshotPath: "/old/place/x", screenshotPath: nil, running: true)]

        VirtualMachine.setupPaths(vm, "/VMs/New.maclatorvm")

        XCTAssertEqual("/VMs/New.maclatorvm", vm.path)
        XCTAssertEqual([
            "/VMs/New.maclatorvm/disk-0.qvd",
            "/VMs/New.maclatorvm/nvme-0.qvd",
            "/VMs/New.maclatorvm/efi-0.fd",
            "/VMs/New.maclatorvm/efi-vars-0.fd",
            "/VMs/New.maclatorvm/opencore-0.img",
            "/ISOs/linux.iso",
        ], vm.drives.map(\.path))
        let snapshot = vm.snapshots?.first
        XCTAssertEqual(["/VMs/New.maclatorvm/Snapshots/42/disk-0.qvd"], snapshot?.driveSnapshotPaths)
        XCTAssertEqual("/VMs/New.maclatorvm/Snapshots/42/" + MacMulatorConstants.SAVE_FILE_NAME, snapshot?.memorySnapshotPath)
        XCTAssertEqual("/VMs/New.maclatorvm/Snapshots/42/" + MacMulatorConstants.SCREENSHOT_FILE_NAME, snapshot?.screenshotPath)
    }

    func testPlistRoundTrip() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, drives: [drive("disk-0", QemuConstants.MEDIATYPE_DISK)])
        vm.path = root.path
        vm.displayName = "Debian"
        vm.portMappings = [PortMapping(name: "SSH", vmPort: 22, hostPort: 2222)]
        vm.sharedFolders = [SharedFolder(path: "/Users/vale/Shared", readOnly: true)]
        vm.networkMode = QemuConstants.NETWORK_MODE_BRIDGED
        vm.writeToPlist()

        let read = try XCTUnwrap(VirtualMachine.readFromPlist(root.path, MacMulatorConstants.INFO_PLIST))

        XCTAssertEqual(vm.id, read.id)
        XCTAssertEqual(root.path, read.path)
        XCTAssertEqual("Debian", read.displayName)
        XCTAssertEqual(QemuConstants.SUB_DEBIAN, read.subtype)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, read.type)
        XCTAssertEqual([root.path + "/disk-0.qvd"], read.drives.map(\.path))
        XCTAssertEqual([2222], read.portMappings?.map(\.hostPort))
        XCTAssertEqual(true, read.sharedFolders?.first?.readOnly)
        XCTAssertEqual(QemuConstants.NETWORK_MODE_BRIDGED, read.networkMode)
    }

    func testLegacyPlistsGetAnIdAndAType() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.portMappings = []
        var fields = try XCTUnwrap(PropertyListSerialization.propertyList(from: PropertyListEncoder().encode(vm), format: nil) as? [String: Any])
        fields.removeValue(forKey: "id")
        fields.removeValue(forKey: "type")
        fields.removeValue(forKey: "portMappings")
        let plistPath = root.path + "/" + MacMulatorConstants.INFO_PLIST
        try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0).write(to: URL(fileURLWithPath: plistPath))

        let read = try XCTUnwrap(VirtualMachine.readFromPlist(root.path, MacMulatorConstants.INFO_PLIST))

        XCTAssertEqual(MacMulatorConstants.QEMU_VM, read.type)
        XCTAssertTrue((read.portMappings ?? []).allSatisfy { $0.vmPort == 22 })
        let saved = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: plistPath)), format: nil) as? [String: Any])
        XCTAssertEqual(read.id, saved["id"] as? String)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, saved["type"] as? String)
        XCTAssertEqual(read.id, VirtualMachine.readFromPlist(root.path, MacMulatorConstants.INFO_PLIST)?.id)
    }

    func testUnreadablePlists() throws {
        XCTAssertNil(VirtualMachine.readFromPlist(root.path, MacMulatorConstants.INFO_PLIST))
        try Data("not a plist".utf8).write(to: root.appendingPathComponent(MacMulatorConstants.INFO_PLIST))
        XCTAssertNil(VirtualMachine.readFromPlist(root.path, MacMulatorConstants.INFO_PLIST))
    }

    func testDriveMetadataIsWrittenToImagesInsideTheVM() throws {
        let outside = root.appendingPathComponent("outside.qvd")
        try Data().write(to: outside)
        let vmFolder = root.appendingPathComponent("VM.maclatorvm")
        try FileManager.default.createDirectory(at: vmFolder, withIntermediateDirectories: true)
        let inside = vmFolder.appendingPathComponent("disk-0.qvd")
        try Data().write(to: inside)

        let disk = drive("disk-0", QemuConstants.MEDIATYPE_DISK, path: inside.path)
        disk.size = 64
        disk.isBootDrive = true
        disk.backingPath = "/Templates/T.maclatorvm/disk-0.qvd"
        let vm = VirtualMachineFactory.makeVirtualMachine(drives: [disk, drive("disk-1", QemuConstants.MEDIATYPE_DISK, path: outside.path)])
        vm.path = vmFolder.path
        vm.writeToPlist()

        XCTAssertEqual(disk, VirtualDrive.readMetadata(fromImageAt: inside.path))
        XCTAssertNil(VirtualDrive.readMetadata(fromImageAt: outside.path))
        XCTAssertNil(VirtualDrive.readMetadata(fromImageAt: root.appendingPathComponent("missing.qvd").path))
    }

    func testDriveCloneAndBlankFlag() {
        let original = drive("disk-0", QemuConstants.MEDIATYPE_DISK, path: "/VMs/a/disk-0.qvd")
        original.isBootDrive = true
        original.backingPath = "/VMs/t/disk-0.qvd"
        original.setBlank(blank: false)

        let clone = original.clone()

        XCTAssertFalse(clone === original)
        XCTAssertEqual(original, clone)
        XCTAssertTrue(clone.isLinked)
        XCTAssertFalse(clone.isBlank())
        clone.setBlank(blank: true)
        XCTAssertTrue(clone.isBlank())
        XCTAssertNotEqual(original, clone)
        clone.blank = nil
        XCTAssertFalse(clone.isBlank())
    }

    func testBackingChainFollowsLinkedClones() throws {
        let template = root.appendingPathComponent("Template.maclatorvm")
        let clone = root.appendingPathComponent("Clone.maclatorvm")
        let cloneOfClone = root.appendingPathComponent("CloneOfClone.maclatorvm")
        try writeVM(at: template, backingPath: nil)
        try writeVM(at: clone, backingPath: template.path + "/disk-0.qvd")
        try writeVM(at: cloneOfClone, backingPath: clone.path + "/disk-0.qvd")

        XCTAssertEqual([template.path + "/disk-0.qvd", clone.path + "/disk-0.qvd", cloneOfClone.path + "/disk-0.qvd"],
                       Utils.backingChain(endingAt: cloneOfClone.path + "/disk-0.qvd"))
        XCTAssertEqual([template.path + "/disk-0.qvd"], Utils.backingChain(endingAt: template.path + "/disk-0.qvd"))
        XCTAssertEqual(["/nowhere/disk-0.qvd"], Utils.backingChain(endingAt: "/nowhere/disk-0.qvd"))
    }

    func testBackingChainStopsAtSelfReferences() throws {
        let vm = root.appendingPathComponent("Loop.maclatorvm")
        try writeVM(at: vm, backingPath: vm.path + "/disk-0.qvd")

        XCTAssertEqual([vm.path + "/disk-0.qvd"], Utils.backingChain(endingAt: vm.path + "/disk-0.qvd"))
    }

    func testWorkspaceStateFileLock() throws {
        let path = root.path + "/nested/workspace.plist"

        guard case let .locked(handle) = WorkspaceState.lockStateFile(atPath: path) else {
            return XCTFail("The state file was not locked")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: path + ".lock"))
        guard case .inUse = WorkspaceState.lockStateFile(atPath: path) else {
            return XCTFail("A locked state file was locked twice")
        }

        try handle.close()
        guard case let .locked(again) = WorkspaceState.lockStateFile(atPath: path) else {
            return XCTFail("The released state file was not locked")
        }
        try again.close()

        let blocker = root.appendingPathComponent("file")
        try Data().write(to: blocker)
        guard case .failed = WorkspaceState.lockStateFile(atPath: blocker.path + "/workspace.plist") else {
            return XCTFail("A state file under a regular file was locked")
        }
    }

    func testTestHostDoesNotUseTheWorkspaceOfTheUser() {
        let userStateFile = Utils.getDefaultVmFolderPath() + "/" + MacMulatorConstants.APP_STATE_FILE

        XCTAssertNotEqual(userStateFile, Utils.getAppStateFilePath())
        XCTAssertTrue(Utils.getAppStateFilePath().hasPrefix(NSTemporaryDirectory()))
        XCTAssertEqual(Utils.getAppStateFilePath(), WorkspaceState.shared.filePath)
    }

    private func writeVM(at folder: URL, backingPath: String?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let disk = drive("disk-0", QemuConstants.MEDIATYPE_DISK)
        disk.backingPath = backingPath
        let vm = VirtualMachineFactory.makeVirtualMachine(drives: [disk])
        try PropertyListEncoder().encode(vm).write(to: folder.appendingPathComponent(MacMulatorConstants.INFO_PLIST))
    }

    private func drive(_ name: String, _ mediaType: String, path: String = "") -> VirtualDrive {
        VirtualDrive(path: path, name: name, format: QemuConstants.FORMAT_QCOW2, mediaType: mediaType, size: 0)
    }

    private func snapshot(_ timestamp: Int64) -> VirtualMachineSnapshot {
        VirtualMachineSnapshot(timestamp: timestamp, name: "", description: "", driveSnapshotPaths: [], memorySnapshotPath: nil, screenshotPath: nil, running: false)
    }
}
