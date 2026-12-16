//
//  VirtualizationFrameworkDiskImageManagerTest.swift
//  MacMulatorIntegrationTests
//

#if arch(arm64)
    import DiskImageKit
#endif
@testable import MacMulator
import XCTest

final class VirtualizationFrameworkDiskImageManagerTest: XCTestCase {
    private var root: URL!
    private let manager = VirtualizationFrameworkDiskImageManager()

    override func setUpWithError() throws {
        #if arch(arm64)
            guard #available(macOS 27.0, *) else { throw XCTSkip("Images are made with DiskImageKit from macOS 27") }
        #else
            throw XCTSkip("Images are made with DiskImageKit on Apple silicon")
        #endif
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VZDiskImageManagerTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testRawImageHasTheConfiguredSize() throws {
        let drive = drive("disk-0", format: QemuConstants.FORMAT_RAW, size: 2)

        XCTAssertEqual(0, run { self.manager.createDiskImage(drive, self.root.path, uponCompletion: $0) }.code)

        let size = try FileManager.default.attributesOfItem(atPath: drive.path)[.size] as? NSNumber
        XCTAssertEqual(2_000_000_000, size?.int64Value)
    }

    func testAsifImageHasTheConfiguredSize() throws {
        let drive = drive("disk-0", format: QemuConstants.FORMAT_ASIF, size: 1)

        XCTAssertEqual(0, run { self.manager.createDiskImage(drive, self.root.path, uponCompletion: $0) }.code)

        XCTAssertEqual(1_000_000_000 / 512, try blockCount(drive.path))
    }

    func testLinkedImagesNeedAsif() {
        let template = drive("template", format: QemuConstants.FORMAT_RAW, size: 1)

        let result = run { self.manager.createLinkedDiskImage(self.drive("disk-0", format: QemuConstants.FORMAT_ASIF, size: 1), backingDrive: template, self.root.path, uponCompletion: $0) }

        XCTAssertEqual(-1, result.code)
        XCTAssertEqual(NSLocalizedString("DiskImageManager.linkedNotSupported", comment: ""), result.message)
    }

    func testLinkedImageIsAnOverlayOfTheTemplate() throws {
        let template = drive("template", format: QemuConstants.FORMAT_ASIF, size: 1)
        XCTAssertEqual(0, run { self.manager.createDiskImage(template, self.root.path, uponCompletion: $0) }.code)
        let linked = drive("disk-0", format: QemuConstants.FORMAT_ASIF, size: 1)
        linked.backingPath = template.path

        XCTAssertEqual(0, run { self.manager.createLinkedDiskImage(linked, backingDrive: template, self.root.path, uponCompletion: $0) }.code)

        let info = info(linked)
        XCTAssertEqual(0, info.code)
        XCTAssertTrue(info.text.contains("Parent UUID: "), info.text)
        XCTAssertTrue(info.text.contains("Template: " + template.path), info.text)
        XCTAssertNoThrow(try VirtualizationFrameworkDiskImageManager.createDiskAttachment(for: linked))
        XCTAssertNoThrow(try VirtualizationFrameworkDiskImageManager.createDiskAttachment(for: linked, readOnly: true))
    }

    func testInfoOfRawImage() throws {
        let drive = drive("disk-0", format: QemuConstants.FORMAT_RAW, size: 1)
        XCTAssertEqual(0, run { self.manager.createDiskImage(drive, self.root.path, uponCompletion: $0) }.code)

        let info = info(drive)

        XCTAssertEqual(0, info.code)
        XCTAssertTrue(info.text.hasPrefix("Image Format: "), info.text)
        XCTAssertTrue(info.text.contains("\t\tBlock Size: 512\n"), info.text)
        XCTAssertTrue(info.text.contains("\t\tSector Count: 1953125\n"), info.text)
        XCTAssertTrue(info.text.contains("\t\tTotal Bytes: 1000000000 ("), info.text)
        XCTAssertTrue(info.text.contains("\t\tFile Size: 1000000000 ("), info.text)
        XCTAssertFalse(info.text.contains("Identity Info"), info.text)
    }

    func testInfoOfMissingImageFails() {
        let info = info(drive("missing", format: QemuConstants.FORMAT_ASIF, size: 1))

        XCTAssertEqual(-1, info.code)
        XCTAssertFalse(info.text.isEmpty)
    }

    func testAsifImageIsResized() throws {
        let drive = drive("disk-0", format: QemuConstants.FORMAT_ASIF, size: 1)
        XCTAssertEqual(0, run { self.manager.createDiskImage(drive, self.root.path, uponCompletion: $0) }.code)
        drive.size = 3

        XCTAssertEqual(0, run { self.manager.resizeDiskImage(drive, self.root.path, shrink: false, progress: nil, uponCompletion: $0) }.code)

        XCTAssertEqual(3_000_000_000 / 512, try blockCount(drive.path))
    }

    func testResizeOfMissingImageFails() {
        let result = run { self.manager.resizeDiskImage(self.drive("missing", format: QemuConstants.FORMAT_ASIF, size: 2), self.root.path, shrink: false, progress: nil, uponCompletion: $0) }

        XCTAssertEqual(-1, result.code)
        XCTAssertNotNil(result.message)
    }

    func testAttachmentOfMissingImageThrows() {
        XCTAssertThrowsError(try VirtualizationFrameworkDiskImageManager.createDiskAttachment(for: drive("missing", format: QemuConstants.FORMAT_RAW, size: 1)))
    }

    private func drive(_ name: String, format: String, size: Int32) -> VirtualDrive {
        VirtualDrive(path: root.appendingPathComponent(name + ".qvd").path, name: name, format: format, mediaType: QemuConstants.MEDIATYPE_DISK, size: size)
    }

    private func blockCount(_ path: String) throws -> Int {
        #if arch(arm64)
            if #available(macOS 27.0, *) {
                return try DiskImage(opening: .open(url: URL(fileURLWithPath: path), mode: .readOnly)).blockCount
            }
        #endif
        throw XCTSkip("DiskImageKit is not available")
    }

    private func info(_ drive: VirtualDrive) -> (code: Int32, text: String) {
        let done = expectation(description: "info")
        var result: (Int32, String) = (Int32.min, "")
        manager.getDiskImageInfo(drive, root.path, uponCompletion: { code, text in
            result = (code, text)
            done.fulfill()
        })
        wait(for: [done], timeout: 30)
        return result
    }

    private func run(_ body: (@escaping (Int32, String?) -> Void) -> Void) -> (code: Int32, message: String?) {
        let done = expectation(description: "completion")
        var result: (Int32, String?) = (Int32.min, nil)
        body { code, message in
            result = (code, message)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }
}
