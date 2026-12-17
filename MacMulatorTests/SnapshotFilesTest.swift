//
//  SnapshotFilesTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class SnapshotFilesTest: XCTestCase {
    private var root: URL!
    private var vm: VirtualMachine!
    private var runner: StubRunner!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SnapshotFilesTest-" + UUID().uuidString)
        let vmPath = root.appendingPathComponent("Test VM." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vmPath, withIntermediateDirectories: true)

        vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, drives: [
            VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK),
            VirtualMachineFactory.makeDrive(name: "nvme-0", mediaType: QemuConstants.MEDIATYPE_NVME),
            VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI),
            VirtualDrive(path: root.appendingPathComponent("install.iso").path, name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0),
        ])
        VirtualMachine.setupPaths(vm, vmPath)
        for drive in vm.drives {
            try write(drive.name, to: drive.path)
        }
        runner = StubRunner(vm: vm)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testSnapshotOfRunningVMMovesStateAndCopiesDisks() throws {
        try write("memory", to: saveFilePath)
        try write("screen", to: screenshotPath)

        let snapshot = try runner.copyVMSnapshotFiles(running: true, managedVm: vm)

        let folder = snapshotFolder(snapshot)
        XCTAssertEqual([folder + "/disk-0.qvd", folder + "/nvme-0.qvd"], snapshot.driveSnapshotPaths)
        XCTAssertEqual("disk-0", try read(folder + "/disk-0.qvd"))
        XCTAssertEqual("nvme-0", try read(folder + "/nvme-0.qvd"))
        XCTAssertEqual(folder + "/" + MacMulatorConstants.SAVE_FILE_NAME, snapshot.memorySnapshotPath)
        XCTAssertEqual(folder + "/" + MacMulatorConstants.SCREENSHOT_FILE_NAME, snapshot.screenshotPath)
        XCTAssertEqual("memory", try read(folder + "/" + MacMulatorConstants.SAVE_FILE_NAME))
        XCTAssertFalse(FileManager.default.fileExists(atPath: saveFilePath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: screenshotPath))
        XCTAssertTrue(snapshot.running)
        // EFI, CD and other drives are not part of a snapshot
        XCTAssertEqual(["Screenshot.qvs", "SaveFile.qvs", "disk-0.qvd", "nvme-0.qvd"].sorted(), try FileManager.default.contentsOfDirectory(atPath: folder).sorted())
    }

    func testSnapshotOfPausedVMKeepsItsState() throws {
        try write("memory", to: saveFilePath)
        try write("screen", to: screenshotPath)

        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)

        XCTAssertEqual("memory", try read(saveFilePath))
        XCTAssertEqual("screen", try read(screenshotPath))
        XCTAssertEqual("memory", try read(XCTUnwrap(snapshot.memorySnapshotPath)))
        XCTAssertEqual("screen", try read(XCTUnwrap(snapshot.screenshotPath)))
        XCTAssertFalse(snapshot.running)
    }

    func testSnapshotOfStoppedVMHasNoMemoryOrScreenshot() throws {
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)

        XCTAssertNil(snapshot.memorySnapshotPath)
        XCTAssertNil(snapshot.screenshotPath)
        XCTAssertEqual(2, snapshot.driveSnapshotPaths.count)
    }

    func testSnapshotIsAddedToTheVMAndSaved() throws {
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)

        XCTAssertEqual([snapshot], vm.snapshots)
        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual([snapshot.timestamp], saved.snapshots?.map(\.timestamp))
    }

    func testFailedSnapshotOfRunningVMPutsItsStateBack() throws {
        try write("memory", to: saveFilePath)
        try write("screen", to: screenshotPath)
        try FileManager.default.removeItem(atPath: vm.drives[1].path)

        XCTAssertThrowsError(try runner.copyVMSnapshotFiles(running: true, managedVm: vm))

        XCTAssertEqual("memory", try read(saveFilePath))
        XCTAssertEqual("screen", try read(screenshotPath))
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: vm.path + "/Snapshots"))
        XCTAssertNil(vm.snapshots?.first)
    }

    func testFailedSnapshotOfPausedVMLeavesNothingBehind() throws {
        try write("memory", to: saveFilePath)
        try FileManager.default.removeItem(atPath: vm.drives[0].path)

        XCTAssertThrowsError(try runner.copyVMSnapshotFiles(running: false, managedVm: vm))

        XCTAssertEqual("memory", try read(saveFilePath))
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: vm.path + "/Snapshots"))
    }

    func testDeleteRemovesFilesAndFolder() throws {
        try write("memory", to: saveFilePath)
        let snapshot = try runner.copyVMSnapshotFiles(running: true, managedVm: vm)

        try runner.deleteVMSnapshotFiles(snapshot: snapshot, managedVm: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshotFolder(snapshot)))
        // The drives of the VM are untouched
        XCTAssertEqual("disk-0", try read(vm.drives[0].path))
    }

    func testDeleteToleratesMissingFiles() {
        let snapshot = VirtualMachineSnapshot(timestamp: 7, name: "", description: "", driveSnapshotPaths: [vm.path + "/Snapshots/7/disk-0.qvd"],
                                              memorySnapshotPath: vm.path + "/Snapshots/7/" + MacMulatorConstants.SAVE_FILE_NAME, screenshotPath: nil, running: true)

        XCTAssertNoThrow(try runner.deleteVMSnapshotFiles(snapshot: snapshot, managedVm: vm))
    }

    func testRestoreBringsBackDisksAndState() throws {
        try write("memory", to: saveFilePath)
        try write("screen", to: screenshotPath)
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)
        try write("changed", to: vm.drives[0].path)
        try write("changed", to: vm.drives[1].path)
        try write("new memory", to: saveFilePath)
        try write("new screen", to: screenshotPath)
        let notified = expectation(forNotification: MacMulatorConstants.VM_PAUSE_STATE_CHANGED_NOTIFICATION, object: vm)

        try runner.restoreVMSnapshotFiles(snapshot: snapshot, managedVm: vm)

        XCTAssertEqual("disk-0", try read(vm.drives[0].path))
        XCTAssertEqual("nvme-0", try read(vm.drives[1].path))
        XCTAssertEqual("memory", try read(saveFilePath))
        XCTAssertEqual("screen", try read(screenshotPath))
        // The snapshot can be restored again
        XCTAssertEqual("disk-0", try read(snapshot.driveSnapshotPaths[0]))
        wait(for: [notified], timeout: 1)
    }

    func testRestoreOfSnapshotWithoutStateRemovesTheCurrentOne() throws {
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)
        try write("memory", to: saveFilePath)
        try write("screen", to: screenshotPath)

        try runner.restoreVMSnapshotFiles(snapshot: snapshot, managedVm: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: saveFilePath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: screenshotPath))
    }

    func testFailedRestoreLeavesTheVMUntouched() throws {
        try write("memory", to: saveFilePath)
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)
        try write("changed disk", to: vm.drives[0].path)
        try write("changed nvme", to: vm.drives[1].path)
        try write("new memory", to: saveFilePath)
        try write("new screen", to: screenshotPath)
        try FileManager.default.removeItem(atPath: snapshot.driveSnapshotPaths[1])

        XCTAssertThrowsError(try runner.restoreVMSnapshotFiles(snapshot: snapshot, managedVm: vm))

        XCTAssertEqual("changed disk", try read(vm.drives[0].path))
        XCTAssertEqual("changed nvme", try read(vm.drives[1].path))
        XCTAssertEqual("new memory", try read(saveFilePath))
        XCTAssertEqual("new screen", try read(screenshotPath))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: vm.path).filter { $0.hasSuffix(".restoring") }
        XCTAssertEqual([], leftovers)
    }

    func testRestoreRecreatesMissingDrives() throws {
        let snapshot = try runner.copyVMSnapshotFiles(running: false, managedVm: vm)
        try FileManager.default.removeItem(atPath: vm.drives[0].path)

        try runner.restoreVMSnapshotFiles(snapshot: snapshot, managedVm: vm)

        XCTAssertEqual("disk-0", try read(vm.drives[0].path))
    }

    private var saveFilePath: String {
        vm.path + "/" + MacMulatorConstants.SAVE_FILE_NAME
    }

    private var screenshotPath: String {
        vm.path + "/" + MacMulatorConstants.SCREENSHOT_FILE_NAME
    }

    private func snapshotFolder(_ snapshot: VirtualMachineSnapshot) -> String {
        vm.path + "/Snapshots/" + String(snapshot.timestamp)
    }

    private func write(_ text: String, to path: String) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOfFile: path, encoding: .utf8)
    }
}

private final class StubRunner: VirtualMachineRunner {
    private let vm: VirtualMachine

    init(vm: VirtualMachine) {
        self.vm = vm
    }

    func getManagedVM() -> VirtualMachine {
        vm
    }

    func runVM(recoveryMode _: Bool, uponCompletion _: @escaping (VMExecutionResult, VirtualMachine) -> Void) throws {}

    func isVMRunning() -> Bool {
        false
    }

    func stopVM(guestStopped _: Bool, uponCompletion _: (((any Error)?) -> Void)?) {}

    func stopVMGracefully() {}

    func pauseVM() {}

    func createVMSnapshot(_: ((VirtualMachineSnapshot?) -> Void)?) throws {}

    func deleteVMSnapshot(snapshot _: VirtualMachineSnapshot) throws {}

    func restoreVMSnapshot(snapshot _: VirtualMachineSnapshot, _: ((VirtualMachineSnapshot?) -> Void)?) throws {}

    func abort() {}

    func getConsoleOutput() -> String {
        ""
    }
}
