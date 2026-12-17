//
//  SpiceSharedFoldersTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class SpiceSharedFoldersTest: XCTestCase {
    private var root: URL!
    private var vm: VirtualMachine!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SpiceSharedFoldersTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // The bundled Qemu always has SPICE: shared folders of a Linux guest go through its WebDAV server
        vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.useBundledQemu = true
        vm.headless = false
    }

    override func tearDownWithError() throws {
        SpiceSharedFolders.remove(for: vm)
        try? FileManager.default.removeItem(at: root)
    }

    func testTheBundledQemuSharesFoldersThroughSpice() {
        XCTAssertEqual(.spice, Utils.sharedFoldersBackend(vm))
    }

    func testSyncLinksEveryExistingFolderUnderAUniqueName() throws {
        vm.sharedFolders = try [folder("a/data"), folder("b/Data"), folder("c/data"), folder("Photos"),
                                SharedFolder(path: root.path + "/missing", readOnly: false)]

        let shareRoot = try SpiceSharedFolders.sync(for: vm)

        XCTAssertEqual(SpiceSharedFolders.rootPath(for: vm), shareRoot)
        XCTAssertEqual([
            "Data 2": root.path + "/b/Data",
            "Photos": root.path + "/Photos",
            "data": root.path + "/a/data",
            "data 3": root.path + "/c/data",
        ], try links(in: shareRoot))
    }

    func testTheShareRootIsReadOnly() throws {
        vm.sharedFolders = try [folder("Photos")]

        let shareRoot = try SpiceSharedFolders.sync(for: vm)

        let permissions = try FileManager.default.attributesOfItem(atPath: shareRoot)[.posixPermissions] as? Int
        XCTAssertEqual(0o555, permissions)
    }

    func testSyncUpdatesTheLinksAndNeverTouchesTheFolders() throws {
        let photos = try folder("Photos")
        let music = try folder("Music")
        let movedMusic = try folder("Elsewhere/Music")
        try Data("keep me".utf8).write(to: URL(fileURLWithPath: photos.path + "/picture.jpg"))
        vm.sharedFolders = [photos, music]
        try SpiceSharedFolders.sync(for: vm)

        vm.sharedFolders = [movedMusic]
        let shareRoot = try SpiceSharedFolders.sync(for: vm)

        XCTAssertEqual(["Music": movedMusic.path], try links(in: shareRoot))
        XCTAssertEqual(Data("keep me".utf8), FileManager.default.contents(atPath: photos.path + "/picture.jpg"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: music.path))
    }

    func testFoldersAreUnlinkedWhenSpiceNoLongerSharesThem() throws {
        vm.sharedFolders = try [folder("Photos")]
        try SpiceSharedFolders.sync(for: vm)

        vm.headless = true
        let shareRoot = try SpiceSharedFolders.sync(for: vm)

        XCTAssertNotEqual(.spice, Utils.sharedFoldersBackend(vm))
        XCTAssertEqual([:], try links(in: shareRoot))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path + "/Photos"))
    }

    func testRemoveDeletesTheLinksAndTheRootOnly() throws {
        let photos = try folder("Photos")
        try Data("keep me".utf8).write(to: URL(fileURLWithPath: photos.path + "/picture.jpg"))
        vm.sharedFolders = [photos]
        let shareRoot = try SpiceSharedFolders.sync(for: vm)

        SpiceSharedFolders.remove(for: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: shareRoot))
        XCTAssertEqual(Data("keep me".utf8), FileManager.default.contents(atPath: photos.path + "/picture.jpg"))
        // Removing twice is harmless
        SpiceSharedFolders.remove(for: vm)
    }

    func testEveryVMHasItsOwnRoot() {
        let other = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        XCTAssertNotEqual(SpiceSharedFolders.rootPath(for: vm), SpiceSharedFolders.rootPath(for: other))
        XCTAssertTrue(SpiceSharedFolders.rootPath(for: vm).hasSuffix("/" + vm.id))
    }

    private func folder(_ relativePath: String) throws -> SharedFolder {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return SharedFolder(path: url.path, readOnly: false)
    }

    private func links(in directory: String) throws -> [String: String] {
        var links: [String: String] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: directory) {
            links[name] = try FileManager.default.destinationOfSymbolicLink(atPath: directory + "/" + name)
        }
        return links
    }
}
