//
//  DiskImageConversionHelperTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class DiskImageConversionHelperTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("DiskImageConversionHelperTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testSameFormatIsCopied() throws {
        let source = try makeImage("source.qvd", Data(repeating: 7, count: 3 * 1024 * 1024 + 5))
        let destination = path("copy.qvd")
        var progress: [Double] = []

        let result = convert(source, from: QemuConstants.FORMAT_RAW, to: destination, format: QemuConstants.FORMAT_RAW, progress: { progress.append($0) })

        XCTAssertEqual(0, result.code)
        XCTAssertNil(result.message)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: source)), try Data(contentsOf: URL(fileURLWithPath: destination)))
        XCTAssertEqual(100, progress.last)
        XCTAssertTrue(qemu.invocations.isEmpty)
    }

    func testExistingDestinationIsNotOverwritten() throws {
        let source = try makeImage("source.qvd", Data("new".utf8))
        let destination = try makeImage("existing.qvd", Data("old".utf8))

        let result = convert(source, from: QemuConstants.FORMAT_RAW, to: destination, format: QemuConstants.FORMAT_QCOW2)

        XCTAssertEqual(-1, result.code)
        XCTAssertEqual(CocoaError(.fileWriteFileExists).localizedDescription, result.message)
        XCTAssertEqual("old", try String(contentsOfFile: destination, encoding: .utf8))
        XCTAssertTrue(qemu.invocations.isEmpty)
    }

    func testOtherFormatsAreConvertedByQemuImgWithTheKnownSourceFormat() throws {
        let source = try makeImage("source.qvd", Data("disk".utf8))
        let destination = path("converted.qvd")
        var progress: [Double] = []

        let result = convert(source, from: QemuConstants.FORMAT_RAW, to: destination, format: QemuConstants.FORMAT_QCOW2, progress: { progress.append($0) })

        XCTAssertEqual(0, result.code)
        XCTAssertNil(result.message)
        XCTAssertEqual([["convert", "-p", "-f", "raw", "-O", "qcow2", source, destination]], qemu.invocations)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination))
        XCTAssertTrue(progress.contains(50))
        XCTAssertEqual(100, progress.last)
    }

    func testLinkedImageOfTheSameFormatIsMergedByQemuImg() throws {
        let source = try makeImage("overlay.qvd", Data("overlay".utf8))
        let destination = path("flat.qvd")

        let result = convert(source, from: QemuConstants.FORMAT_QCOW2, to: destination, format: QemuConstants.FORMAT_QCOW2, hasBackingFile: true)

        XCTAssertEqual(0, result.code)
        XCTAssertEqual([["convert", "-p", "-f", "qcow2", "-O", "qcow2", source, destination]], qemu.invocations)
    }

    func testQemuImgFailureReportsItsErrorAndLeavesNoImage() throws {
        let source = try makeImage("source.qvd", Data("disk".utf8))
        let destination = path("converted.qvd")
        try qemu.fail(exitCode: 1, message: "qemu-img: Could not open image")

        let result = convert(source, from: QemuConstants.FORMAT_RAW, to: destination, format: QemuConstants.FORMAT_QCOW2)

        XCTAssertEqual(1, result.code)
        XCTAssertEqual("qemu-img: Could not open image", result.message?.trimmingCharacters(in: .whitespacesAndNewlines))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination))
    }

    func testConversionWithoutQemuImgIsRefused() throws {
        let source = try makeImage("source.qvd", Data("disk".utf8))
        let converter = DiskImageConversionHelper(qemuPath: root.appendingPathComponent("No Qemu").path)

        let result = wait { converter.convert(source, from: QemuConstants.FORMAT_VHDX, to: self.path("out.qvd"), format: QemuConstants.FORMAT_QCOW2, uponCompletion: $0) }

        XCTAssertEqual(-1, result.code)
        XCTAssertEqual(String(format: NSLocalizedString("DiskImageManager.conversionRequiresQemuImg", comment: ""), QemuConstants.FORMAT_VHDX, QemuConstants.FORMAT_QCOW2), result.message)
    }

    func testFailedConversionThroughRawLeavesNoIntermediateImage() throws {
        // Not a real ASIF image: diskutil fails on the first step, from ASIF to RAW
        let source = try makeImage("source.asif", Data("not an image".utf8))
        let destination = path("converted.qvd")

        let result = convert(source, from: QemuConstants.FORMAT_ASIF, to: destination, format: QemuConstants.FORMAT_QCOW2)

        XCTAssertNotEqual(0, result.code)
        XCTAssertEqual(["source.asif"], try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0 != "Fake Qemu" })
    }

    func testDriveIsConvertedInPlace() throws {
        let drivePath = try makeImage("disk-0.qvd", Data("raw disk".utf8))
        let drive = VirtualDrive(path: drivePath, name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
        let converter = DiskImageConversionHelper(qemuPath: qemu.path)

        let result = wait { converter.convert(drive, from: QemuConstants.FORMAT_RAW, uponCompletion: $0) }

        XCTAssertEqual(0, result.code)
        let temporaryPath = path("disk-0-qcow2-conversion.qvd")
        XCTAssertEqual([["convert", "-p", "-f", "raw", "-O", "qcow2", drivePath, temporaryPath]], qemu.invocations)
        XCTAssertEqual("raw disk", try String(contentsOfFile: drivePath, encoding: .utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryPath))
    }

    func testFailedDriveConversionKeepsTheDrive() throws {
        let drivePath = try makeImage("disk-0.qvd", Data("raw disk".utf8))
        let drive = VirtualDrive(path: drivePath, name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
        try qemu.fail(exitCode: 1, message: "no space left")
        let converter = DiskImageConversionHelper(qemuPath: qemu.path)

        let result = wait { converter.convert(drive, from: QemuConstants.FORMAT_RAW, uponCompletion: $0) }

        XCTAssertEqual(1, result.code)
        XCTAssertEqual("raw disk", try String(contentsOfFile: drivePath, encoding: .utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path("disk-0-qcow2-conversion.qvd")))
    }

    func testReplaceDiskImage() throws {
        let drivePath = try makeImage("disk-0.qvd", Data("old".utf8))
        let temporaryPath = try makeImage("new.qvd", Data("new".utf8))

        let result = wait { DiskImageConversionHelper.replaceDiskImage(drivePath, with: temporaryPath, format: QemuConstants.FORMAT_QCOW2, uponCompletion: $0) }

        XCTAssertEqual(0, result.code)
        XCTAssertEqual("new", try String(contentsOfFile: drivePath, encoding: .utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryPath))
    }

    func testFailedReplaceKeepsTheDrive() throws {
        let drivePath = try makeImage("disk-0.qvd", Data("old".utf8))

        let result = wait { DiskImageConversionHelper.replaceDiskImage(drivePath, with: self.path("missing.qvd"), format: QemuConstants.FORMAT_QCOW2, uponCompletion: $0) }

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
        XCTAssertEqual("old", try String(contentsOfFile: drivePath, encoding: .utf8))
    }

    private func convert(_ source: String, from sourceFormat: String, to destination: String, format: String, hasBackingFile: Bool = false, progress: ((Double) -> Void)? = nil) -> (code: Int32, message: String?) {
        let converter = DiskImageConversionHelper(qemuPath: qemu.path)
        let lock = NSLock()
        return wait { completion in
            converter.convert(source, from: sourceFormat, to: destination, format: format, hasBackingFile: hasBackingFile, progress: progress.map { report in { value in lock.withLock { report(value) } } }, uponCompletion: completion)
        }
    }

    private func wait(_ body: (@escaping (Int32, String?) -> Void) -> Void) -> (code: Int32, message: String?) {
        let done = expectation(description: "completion")
        var result: (Int32, String?) = (Int32.min, nil)
        body { code, message in
            result = (code, message)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    private func path(_ name: String) -> String {
        root.appendingPathComponent(name).path
    }

    private func makeImage(_ name: String, _ data: Data) throws -> String {
        try data.write(to: URL(fileURLWithPath: path(name)))
        return path(name)
    }
}
