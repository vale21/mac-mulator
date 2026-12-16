//
//  DiskImageManagerTest.swift
//  MacMulatorTests
//

#if arch(arm64)
    import DiskImageKit
#endif
@testable import MacMulator
import XCTest

final class DiskImageManagerTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!
    private var noQemuPath: String!
    private var globalQemuPath: String!
    private var globalUseBundledQemu = true

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("DiskImageManagerTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
        noQemuPath = root.appendingPathComponent("No Qemu").path
        globalQemuPath = WorkspaceState.shared.qemuPath
        globalUseBundledQemu = WorkspaceState.shared.useBundledQemu
    }

    override func tearDownWithError() throws {
        WorkspaceState.shared.qemuPath = globalQemuPath
        WorkspaceState.shared.useBundledQemu = globalUseBundledQemu
        try? FileManager.default.removeItem(at: root)
    }

    func testQcow2HeaderGivesSizeAndBackingFile() throws {
        let standalone = try makeImage("standalone.qvd", qcowHeader(version: 3, backingFileOffset: 0, size: 10 * 1024 * 1024 * 1024))
        let linked = try makeImage("linked.qvd", qcowHeader(version: 3, backingFileOffset: 0x200, size: 4096))

        let standaloneDetails = try XCTUnwrap(details(standalone).details)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, standaloneDetails.format)
        XCTAssertEqual(10 * 1024 * 1024 * 1024, standaloneDetails.virtualSize)
        XCTAssertFalse(standaloneDetails.hasBackingFile)

        let linkedDetails = try XCTUnwrap(details(linked).details)
        XCTAssertEqual(4096, linkedDetails.virtualSize)
        XCTAssertTrue(linkedDetails.hasBackingFile)
    }

    func testQcowVersion1IsNotTakenForQcow2() throws {
        let image = try makeImage("old.qcow", qcowHeader(version: 1, backingFileOffset: 0, size: 1024))

        XCTAssertEqual(QemuConstants.FORMAT_QCOW, details(image).details?.format)
    }

    func testOtherFormatsAreRecognizedByTheirMagic() throws {
        var vdi = Data(count: 128)
        vdi.replaceSubrange(64 ..< 68, with: [0x7F, 0x10, 0xDA, 0xBE])
        let images: [(String, Data, String)] = [
            ("sparse.vmdk", Data("KDMV".utf8) + Data(count: 100), "vmdk"),
            ("descriptor.vmdk", Data("# Disk DescriptorFile\nversion=1\n".utf8), "vmdk"),
            ("disk.vhdx", Data("vhdxfile".utf8) + Data(count: 100), "vhdx"),
            ("disk.vhd", Data("conectix".utf8) + Data(count: 100), "vpc"),
            ("disk.vdi", vdi, "vdi"),
            ("disk.img", Data(repeating: 0, count: 300), QemuConstants.FORMAT_RAW),
        ]

        for (name, data, format) in images {
            let imageDetails = try XCTUnwrap(details(makeImage(name, data)).details, name)
            XCTAssertEqual(format, imageDetails.format, name)
            XCTAssertEqual(Int64(data.count), imageDetails.virtualSize, name)
            XCTAssertFalse(imageDetails.hasBackingFile, name)
        }
    }

    func testUnreadableAsifImageIsLinkedUnlessItsHeaderHasNoParent() throws {
        var standalone = Data("shdw".utf8) + Data(count: 0x60 - 4)
        standalone[0x20] = 1
        var linked = standalone
        linked[0x55] = 9

        let standaloneDetails = try XCTUnwrap(details(makeImage("standalone.img", standalone)).details)
        XCTAssertEqual(QemuConstants.FORMAT_ASIF, standaloneDetails.format)
        XCTAssertEqual(0x60, standaloneDetails.virtualSize)
        XCTAssertFalse(standaloneDetails.hasBackingFile)
        XCTAssertTrue(try XCTUnwrap(details(makeImage("linked.img", linked)).details).hasBackingFile)
        // Too short to tell
        XCTAssertTrue(try XCTUnwrap(details(makeImage("short.asif", Data("shdw".utf8))).details).hasBackingFile)
    }

    func testRealAsifImage() throws {
        #if arch(arm64)
            guard #available(macOS 27.0, *) else { throw XCTSkip("DiskImageKit needs macOS 27") }
            let path = root.appendingPathComponent("disk.qvd")
            _ = try DiskImage(creating: .asif(url: path, blockCount: 2048, blockSize: .bytes512))

            let imageDetails = try XCTUnwrap(details(path.path).details)

            XCTAssertEqual(QemuConstants.FORMAT_ASIF, imageDetails.format)
            XCTAssertEqual(2048 * 512, imageDetails.virtualSize)
            XCTAssertFalse(imageDetails.hasBackingFile)
        #else
            throw XCTSkip("DiskImageKit is only on Apple silicon")
        #endif
    }

    func testDriveMetadataComesWithTheDetailsAndMarksLinkedImages() throws {
        let image = try makeImage("disk.img", Data(count: 512))
        let drive = VirtualDrive(path: image, name: "disk-3", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_NVME, size: 8)
        drive.backingPath = "/Templates/base.qvd"
        drive.writeMetadataToImage()

        let imageDetails = try XCTUnwrap(details(image).details)

        XCTAssertTrue(imageDetails.hasBackingFile)
        XCTAssertEqual("disk-3", imageDetails.metadata?.name)
        XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, imageDetails.metadata?.mediaType)
    }

    func testQemuImgInfoIsUsedWhenAvailable() throws {
        let image = try makeImage("disk.img", Data(count: 512))
        try qemu.setJSONInfo(#"{"format": "vmdk", "virtual-size": 21474836480, "backing-filename": "base.vmdk"}"#)

        let imageDetails = try XCTUnwrap(details(image, qemuPath: qemu.path).details)

        XCTAssertEqual([["info", "--output=json", image]], qemu.invocations)
        XCTAssertEqual("vmdk", imageDetails.format)
        XCTAssertEqual(21_474_836_480, imageDetails.virtualSize)
        XCTAssertTrue(imageDetails.hasBackingFile)
    }

    func testQemuImgFailureGivesItsError() throws {
        let image = try makeImage("disk.img", Data(count: 512))
        try qemu.fail(exitCode: 1, message: "qemu-img: Could not open 'disk.img'")

        let result = details(image, qemuPath: qemu.path)

        XCTAssertNil(result.details)
        XCTAssertEqual("qemu-img: Could not open 'disk.img'", result.error?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func testIncompleteQemuImgInfoGivesNoDetails() throws {
        let image = try makeImage("disk.img", Data(count: 512))
        try qemu.setJSONInfo(#"{"format": "raw"}"#)

        XCTAssertNil(details(image, qemuPath: qemu.path).details)
    }

    func testFormatOfLinkedDriveCannotChange() {
        let manager = RecordingDiskImageManager()
        let old = drive(format: QemuConstants.FORMAT_QCOW2, size: 10)
        old.backingPath = "/Templates/base.qvd"

        let result = update(manager, old: old, new: drive(format: QemuConstants.FORMAT_RAW, size: 10))

        XCTAssertEqual(-1, result.code)
        XCTAssertEqual(NSLocalizedString("DiskImageManager.convertLinkedFailed", comment: ""), result.message)
        XCTAssertTrue(manager.resizes.isEmpty)
    }

    func testUnchangedDriveIsNotResized() {
        let manager = RecordingDiskImageManager()

        let result = update(manager, old: drive(format: QemuConstants.FORMAT_QCOW2, size: 10), new: drive(format: QemuConstants.FORMAT_QCOW2, size: 10))

        XCTAssertEqual(0, result.code)
        XCTAssertTrue(manager.resizes.isEmpty)
    }

    func testResizeGrowsOrShrinks() {
        let manager = RecordingDiskImageManager()

        XCTAssertEqual(0, update(manager, old: drive(format: QemuConstants.FORMAT_QCOW2, size: 10), new: drive(format: QemuConstants.FORMAT_QCOW2, size: 20)).code)
        XCTAssertEqual(0, update(manager, old: drive(format: QemuConstants.FORMAT_QCOW2, size: 20), new: drive(format: QemuConstants.FORMAT_QCOW2, size: 15)).code)

        XCTAssertEqual([Resize(size: 20, shrink: false), Resize(size: 15, shrink: true)], manager.resizes)
    }

    func testFormatChangeConvertsThenResizes() throws {
        WorkspaceState.shared.useBundledQemu = false
        WorkspaceState.shared.qemuPath = qemu.path
        let manager = RecordingDiskImageManager()
        let old = drive(format: QemuConstants.FORMAT_RAW, size: 10)
        try Data("raw".utf8).write(to: URL(fileURLWithPath: old.path))

        let result = update(manager, old: old, new: drive(format: QemuConstants.FORMAT_QCOW2, size: 12))

        XCTAssertEqual(0, result.code)
        XCTAssertEqual(["convert", "-p", "-f", "raw", "-O", "qcow2"], qemu.invocations.first.map { Array($0.prefix(6)) })
        XCTAssertEqual([Resize(size: 12, shrink: false)], manager.resizes)
    }

    private func drive(format: String, size: Int32) -> VirtualDrive {
        VirtualDrive(path: root.appendingPathComponent("disk-0.qvd").path, name: "disk-0", format: format, mediaType: QemuConstants.MEDIATYPE_DISK, size: size)
    }

    private func update(_ manager: RecordingDiskImageManager, old: VirtualDrive, new: VirtualDrive) -> (code: Int32, message: String?) {
        let done = expectation(description: "update")
        var result: (Int32, String?) = (Int32.min, nil)
        manager.updateDiskImage(oldVirtualDrive: old, newVirtualDrive: new, path: root.path, uponCompletion: { code, message in
            result = (code, message)
            done.fulfill()
        })
        wait(for: [done], timeout: 30)
        return result
    }

    private func details(_ imagePath: String, qemuPath: String? = nil) -> (details: DiskImageDetails?, error: String?) {
        let done = expectation(description: "details")
        var result: (DiskImageDetails?, String?) = (nil, nil)
        QemuDiskImageManager().getDiskImageDetails(imagePath, qemuPath: qemuPath ?? noQemuPath, uponCompletion: { details, error in
            result = (details, error)
            done.fulfill()
        })
        wait(for: [done], timeout: 30)
        return result
    }

    private func qcowHeader(version: UInt32, backingFileOffset: UInt64, size: UInt64) -> Data {
        var header = Data([0x51, 0x46, 0x49, 0xFB])
        header += bigEndian(version)
        header += bigEndian(backingFileOffset)
        header += Data(count: 8)
        header += bigEndian(size)
        header += Data(count: 72 - header.count)
        return header
    }

    private func bigEndian(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private func makeImage(_ name: String, _ data: Data) throws -> String {
        let path = root.appendingPathComponent(name).path
        try data.write(to: URL(fileURLWithPath: path))
        return path
    }
}

private struct Resize: Equatable {
    let size: Int32
    let shrink: Bool
}

private final class RecordingDiskImageManager: DiskImageManager {
    private(set) var resizes: [Resize] = []

    func createDiskImage(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func createLinkedDiskImage(_: VirtualDrive, backingDrive _: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func flattenLinkedDiskImage(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        callback(0, nil)
    }

    func resizeDiskImage(_ virtualDrive: VirtualDrive, _: String, shrink: Bool, progress _: ((Double) -> Void)?, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        resizes.append(Resize(size: virtualDrive.size, shrink: shrink))
        callback(0, nil)
    }

    func getDiskImageInfo(_: VirtualDrive, _: String, uponCompletion callback: @escaping (Int32, String) -> Void) {
        callback(0, "")
    }
}
