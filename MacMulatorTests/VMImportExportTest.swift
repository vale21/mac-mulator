//
//  VMImportExportTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class VMImportExportTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!
    private var globalQemuPath: String!
    private var globalUseBundledQemu = true

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VMImportExportTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
        try qemu.setInfo("image: disk-0.qvd\nfile format: raw\nvirtual size: 80 GiB (85899345920 bytes)\n")
        globalQemuPath = WorkspaceState.shared.qemuPath
        globalUseBundledQemu = WorkspaceState.shared.useBundledQemu
        WorkspaceState.shared.useBundledQemu = false
        WorkspaceState.shared.qemuPath = qemu.path
    }

    override func tearDownWithError() throws {
        WorkspaceState.shared.qemuPath = globalQemuPath
        WorkspaceState.shared.useBundledQemu = globalUseBundledQemu
        try? FileManager.default.removeItem(at: root)
    }

    func testVMBundleNeedsExtensionAndInfoPlist() throws {
        let bundle = root.appendingPathComponent("Debian." + MacMulatorConstants.VM_EXTENSION)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        XCTAssertFalse(Utils.isVMBundle(bundle.path))

        try Data().write(to: bundle.appendingPathComponent(MacMulatorConstants.INFO_PLIST))
        XCTAssertTrue(Utils.isVMBundle(bundle.path))

        let renamed = root.appendingPathComponent("Debian.folder")
        try FileManager.default.copyItem(at: bundle, to: renamed)
        XCTAssertFalse(Utils.isVMBundle(renamed.path))
        XCTAssertFalse(Utils.isVMBundle(root.appendingPathComponent("Missing." + MacMulatorConstants.VM_EXTENSION).path))
    }

    func testParallelsImportCopiesTheVMFiles() throws {
        let source = try makeParallelsVM("Work Mac")

        let vm = try importVM(source)

        XCTAssertEqual(root.appendingPathComponent("Imported/Work Mac." + MacMulatorConstants.VM_EXTENSION).path, vm.path)
        for (parallelsName, macMulatorName) in fileNames {
            XCTAssertEqual(Data(parallelsName.utf8), FileManager.default.contents(atPath: vm.path + "/" + macMulatorName), macMulatorName)
        }
    }

    func testParallelsImportMakesAMacOSVM() throws {
        let vm = try importVM(makeParallelsVM("Work Mac"))

        XCTAssertEqual("Work Mac", vm.displayName)
        XCTAssertEqual(QemuConstants.OS_MAC, vm.os)
        XCTAssertEqual(QemuConstants.SUB_MAC_VENTURA, vm.subtype)
        XCTAssertEqual(QemuConstants.ARCH_ARM64, vm.architecture)
        XCTAssertEqual(VMCreatorFactory().getVMType(os: vm.os, subtype: vm.subtype, architecture: vm.architecture), vm.type)
        XCTAssertNotNil(vm.macAddress)
        XCTAssertEqual(Int32(Utils.getDefaultMemoryForSubType(vm.os, vm.subtype)), vm.memory)
    }

    func testParallelsImportAddsTheDiskWithItsSize() throws {
        let vm = try importVM(makeParallelsVM("Work Mac"))

        let added = expectation(for: NSPredicate { _, _ in !vm.drives.isEmpty }, evaluatedWith: nil)
        wait(for: [added], timeout: 10)

        let disk = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(vm.path + "/disk-0.qvd", disk.path)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, disk.format)
        XCTAssertEqual(80, disk.size)
        XCTAssertFalse(disk.isBlank())
        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(["disk-0"], saved.drives.map(\.name))
        XCTAssertEqual("Work Mac", saved.displayName)
    }

    func testIncompleteParallelsVMIsNotImported() throws {
        let source = try makeParallelsVM("Broken")
        try FileManager.default.removeItem(atPath: source + "/" + VMImportExportHelper.PARALLELS_HARDWARE_MODEL_NAME)

        XCTAssertThrowsError(try importVM(source))

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Imported/Broken." + MacMulatorConstants.VM_EXTENSION).path))
    }

    func testDuplicateParallelsImportKeepsTheExistingVM() throws {
        let source = try makeParallelsVM("Work Mac")
        let existing = try importVM(source)
        let disk = existing.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION
        try Data("guest data".utf8).write(to: URL(fileURLWithPath: disk))

        XCTAssertThrowsError(try importVM(source))

        XCTAssertEqual(Data("guest data".utf8), FileManager.default.contents(atPath: disk))
        for (_, macMulatorName) in fileNames {
            XCTAssertTrue(FileManager.default.fileExists(atPath: existing.path + "/" + macMulatorName), macMulatorName)
        }
        XCTAssertTrue(Utils.isVMBundle(existing.path))
    }

    func testExportThenImportKeepsTheVM() throws {
        let imported = try importVM(makeParallelsVM("Round Trip"))
        let exportFolder = root.appendingPathComponent("Exported")
        try FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
        imported.displayName = "Round Trip 2"

        try VMImportExportHelper.exportVmToParallels(vm: imported, destinationPath: exportFolder.path)
        let reimported = try VMImportExportHelper.importVmFromParallels(sourcePath: exportFolder.path + "/Round Trip 2.macvm", into: root.appendingPathComponent("Again").path)

        XCTAssertEqual("Round Trip 2", reimported.displayName)
        for (parallelsName, macMulatorName) in fileNames {
            XCTAssertEqual(Data(parallelsName.utf8), FileManager.default.contents(atPath: reimported.path + "/" + macMulatorName), macMulatorName)
        }
    }

    private var fileNames: [(String, String)] {
        [
            (VMImportExportHelper.PARALLELS_AUXILIARY_STORAGE_NAME, VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0"),
            (VMImportExportHelper.PARALLELS_DISK_NAME, QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION),
            (VMImportExportHelper.PARALLELS_HARDWARE_MODEL_NAME, VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0"),
            (VMImportExportHelper.PARALLELS_MACHINE_IDENTIFIER_NAME, VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"),
        ]
    }

    private func importVM(_ source: String) throws -> VirtualMachine {
        try VMImportExportHelper.importVmFromParallels(sourcePath: source, into: root.appendingPathComponent("Imported").path)
    }

    /// The files of a Parallels VM, each with its own name as content
    private func makeParallelsVM(_ name: String) throws -> String {
        let path = root.appendingPathComponent("Parallels/" + name + "." + VMImportExportHelper.PARALLELS_EXTENSION).path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        for (parallelsName, _) in fileNames {
            try Data(parallelsName.utf8).write(to: URL(fileURLWithPath: path + "/" + parallelsName))
        }
        return path
    }
}
