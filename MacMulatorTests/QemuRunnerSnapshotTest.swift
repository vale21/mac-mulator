//
//  QemuRunnerSnapshotTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class QemuRunnerSnapshotTest: XCTestCase {
    private var root: URL!
    private var vm: VirtualMachine!
    private var runner: QemuRunner!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("QemuRunnerSnapshotTest-" + UUID().uuidString)
        let vmPath = root.appendingPathComponent("Test VM." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vmPath, withIntermediateDirectories: true)
        vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, drives: [
            VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK),
        ])
        VirtualMachine.setupPaths(vm, vmPath)
        try Data("original".utf8).write(to: URL(fileURLWithPath: vm.drives[0].path))
        runner = QemuRunner(virtualMachine: vm)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCreateSnapshotOfStoppedVM() throws {
        var created: VirtualMachineSnapshot?

        try runner.createVMSnapshot { created = $0 }

        let snapshot = try XCTUnwrap(created)
        XCTAssertEqual([snapshot], vm.snapshots)
        XCTAssertFalse(snapshot.running)
        XCTAssertEqual("original", try read(XCTUnwrap(snapshot.driveSnapshotPaths.first)))
    }

    func testFailedSnapshotIsReported() throws {
        try FileManager.default.removeItem(atPath: vm.drives[0].path)
        var called = false

        XCTAssertThrowsError(try runner.createVMSnapshot { _ in called = true })

        XCTAssertFalse(called)
        XCTAssertNil(vm.snapshots?.first)
    }

    func testRestoreSnapshotOfStoppedVM() throws {
        var created: VirtualMachineSnapshot?
        try runner.createVMSnapshot { created = $0 }
        let snapshot = try XCTUnwrap(created)
        try Data("changed".utf8).write(to: URL(fileURLWithPath: vm.drives[0].path))
        var restored: VirtualMachineSnapshot?

        try runner.restoreVMSnapshot(snapshot: snapshot) { restored = $0 }

        XCTAssertEqual(snapshot, restored)
        XCTAssertEqual("original", try read(vm.drives[0].path))
    }

    func testFailedRestoreIsReported() throws {
        var created: VirtualMachineSnapshot?
        try runner.createVMSnapshot { created = $0 }
        let snapshot = try XCTUnwrap(created)
        try Data("changed".utf8).write(to: URL(fileURLWithPath: vm.drives[0].path))
        try FileManager.default.removeItem(atPath: XCTUnwrap(snapshot.driveSnapshotPaths.first))
        var called = false

        XCTAssertThrowsError(try runner.restoreVMSnapshot(snapshot: snapshot) { _ in called = true })

        XCTAssertFalse(called)
        XCTAssertEqual("changed", try read(vm.drives[0].path))
    }

    func testDeleteSnapshotRemovesItAndItsFiles() throws {
        var created: VirtualMachineSnapshot?
        try runner.createVMSnapshot { created = $0 }
        let snapshot = try XCTUnwrap(created)

        try runner.deleteVMSnapshot(snapshot: snapshot)

        XCTAssertEqual([], vm.snapshots ?? [])
        XCTAssertFalse(try FileManager.default.fileExists(atPath: XCTUnwrap(snapshot.driveSnapshotPaths.first)))
        XCTAssertEqual("original", try read(vm.drives[0].path))
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOfFile: path, encoding: .utf8)
    }
}
