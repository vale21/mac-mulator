//
//  FatImageTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class FatImageTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("FatImageTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testReadFilesFromFat16() throws {
        try assertReadsFiles(makeImage(fat32: false))
    }

    func testReadFilesFromFat32() throws {
        try assertReadsFiles(makeImage(fat32: true))
    }

    func testReadFilesFromGPTPartition() throws {
        try assertReadsFiles(makeImage(fat32: false, volumeOffset: 64 * 512, gpt: true))
    }

    func testMissingPathsAreNotFound() throws {
        let image = try FatImage(path: makeImage(fat32: false).path)

        for path in ["", "/", "MISSING.TXT", "EFI", "EFI/OC", "README.TXT/inner", "EFI/MISSING/config.plist", "MACMULATOR", "DELETED.TXT", "EFI/OC/wrong.plist"] {
            XCTAssertThrowsError(try image.readFile(path), path) { error in
                guard case FatImageError.fileNotFound = error else { return XCTFail("\(path): \(error)") }
            }
        }
    }

    func testRewriteWithTheSameSize() throws {
        try assertRewrite(fat32: false, size: FatImageBuilder.config.count)
        try assertRewrite(fat32: true, size: FatImageBuilder.config.count)
    }

    func testRewriteGrowsTheFileIntoFreeClusters() throws {
        let (url, builder) = try makeImageAndBuilder(fat32: false)
        try assertRewrite(url: url, builder: builder, size: 5000)

        let raw = try Data(contentsOf: url)
        let chain = builder.chain(of: "EFI/OC/config.plist", in: raw)
        XCTAssertEqual(10, chain.count)
        XCTAssertEqual(Array(builder.originalConfigChain), Array(chain.prefix(3)))
        XCTAssertEqual(Set(chain).count, chain.count)
    }

    func testRewriteShrinksTheFileAndFreesItsClusters() throws {
        let (url, builder) = try makeImageAndBuilder(fat32: true)
        try assertRewrite(url: url, builder: builder, size: 100)

        let raw = try Data(contentsOf: url)
        XCTAssertEqual([builder.originalConfigChain[0]], builder.chain(of: "EFI/OC/config.plist", in: raw))
        for cluster in builder.originalConfigChain.dropFirst() {
            XCTAssertEqual(0, builder.fatEntry(cluster, in: raw) & 0x0FFF_FFFF)
        }
    }

    func testRewriteToEmptyFreesEveryCluster() throws {
        let (url, builder) = try makeImageAndBuilder(fat32: false)
        try assertRewrite(url: url, builder: builder, size: 0)

        let raw = try Data(contentsOf: url)
        for cluster in builder.originalConfigChain {
            XCTAssertEqual(0, builder.fatEntry(cluster, in: raw))
        }
    }

    func testFat32WritesPreserveTheReservedBits() throws {
        let (url, builder) = try makeImageAndBuilder(fat32: true)
        try assertRewrite(url: url, builder: builder, size: 2000)

        let raw = try Data(contentsOf: url)
        XCTAssertEqual(0xF000_0000, builder.fatEntry(builder.originalConfigChain[0], in: raw) & 0xF000_0000)
    }

    func testWriteFailsWhenTheDiskIsFull() throws {
        let url = try makeImage(fat32: false)
        let image = try FatImage(path: url.path)

        XCTAssertThrowsError(try image.writeFile("EFI/OC/config.plist", Data(count: 5000 * 512))) { error in
            guard case FatImageError.diskFull = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(FatImageBuilder.config, try FatImage(path: url.path).readFile("EFI/OC/config.plist"))
    }

    func testWriteThroughTheShortAlias() throws {
        let url = try makeImage(fat32: false)
        try FatImage(path: url.path).writeFile("EFI/OC/CONFIG~1.PLI", Data("rewritten".utf8))

        XCTAssertEqual(Data("rewritten".utf8), try FatImage(path: url.path).readFile("EFI/OC/config.plist"))
        XCTAssertEqual(Data("decoy".utf8), try FatImage(path: url.path).readFile("EFI/OC/CONFIG.PLI"))
    }

    func testWriteToMissingFileFails() throws {
        let image = try FatImage(path: makeImage(fat32: false).path)

        XCTAssertThrowsError(try image.writeFile("EFI/OC/missing.plist", Data("x".utf8)))
    }

    func testUnsupportedImages() throws {
        let missingSignature = root.appendingPathComponent("garbage.img")
        try Data(count: 4096).write(to: missingSignature)
        let tooSmall = root.appendingPathComponent("fat12.img")
        var fat12 = FatImageBuilder(fat32: false, clusterCount: 2000)
        try fat12.build().write(to: tooSmall)
        let truncated = root.appendingPathComponent("truncated.img")
        var fat16 = FatImageBuilder(fat32: false)
        try fat16.build().prefix(1024).write(to: truncated)
        let empty = root.appendingPathComponent("empty.img")
        try Data().write(to: empty)
        let badGPT = root.appendingPathComponent("gpt.img")
        var gpt = Data(count: 4096)
        gpt.replaceSubrange(512 ..< 520, with: Data("EFI PART".utf8))
        try gpt.write(to: badGPT)

        for url in [missingSignature, tooSmall, truncated, empty, badGPT] {
            XCTAssertThrowsError(try FatImage(path: url.path), url.lastPathComponent) { error in
                guard case FatImageError.unsupportedFormat = error else { return XCTFail("\(url.lastPathComponent): \(error)") }
            }
        }
        XCTAssertThrowsError(try FatImage(path: root.appendingPathComponent("missing.img").path))
    }

    private func assertReadsFiles(_ url: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let image = try FatImage(path: url.path)

        XCTAssertEqual(Data("Hello FAT!".utf8), try image.readFile("README.TXT"), file: file, line: line)
        XCTAssertEqual(Data("Hello FAT!".utf8), try image.readFile("readme.txt"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.longFile, try image.readFile("Long File Name.txt"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.longFile, try image.readFile("longfi~1.txt"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.config, try image.readFile("EFI/OC/config.plist"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.config, try image.readFile("EFI/OC/CONFIG~1.PLI"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.config, try image.readFile("/efi//oc/CONFIG.PLIST"), file: file, line: line)
        XCTAssertEqual(Data("Hello FAT!".utf8), try image.readFile("EFI/OC/../../README.TXT"), file: file, line: line)
        XCTAssertEqual(Data(), try image.readFile("EMPTY.TXT"), file: file, line: line)
        XCTAssertEqual(Data("decoy".utf8), try image.readFile("EFI/OC/CONFIG.PLI"), file: file, line: line)
    }

    private func assertRewrite(fat32: Bool, size: Int) throws {
        let (url, builder) = try makeImageAndBuilder(fat32: fat32)
        try assertRewrite(url: url, builder: builder, size: size)
    }

    private func assertRewrite(url: URL, builder: FatImageBuilder, size: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let contents = Data((0 ..< size).map { UInt8(($0 * 7) % 256) })
        try FatImage(path: url.path).writeFile("EFI/OC/config.plist", contents)

        let reopened = try FatImage(path: url.path)
        XCTAssertEqual(contents, try reopened.readFile("EFI/OC/config.plist"), file: file, line: line)
        XCTAssertEqual(Data("Hello FAT!".utf8), try reopened.readFile("README.TXT"), file: file, line: line)
        XCTAssertEqual(FatImageBuilder.longFile, try reopened.readFile("Long File Name.txt"), file: file, line: line)
        let raw = try Data(contentsOf: url)
        XCTAssertEqual(builder.fat(0, in: raw), builder.fat(1, in: raw), "The FAT copies differ", file: file, line: line)
    }

    private func makeImage(fat32: Bool, volumeOffset: Int = 0, gpt: Bool = false) throws -> URL {
        try makeImageAndBuilder(fat32: fat32, volumeOffset: volumeOffset, gpt: gpt).url
    }

    private func makeImageAndBuilder(fat32: Bool, volumeOffset: Int = 0, gpt: Bool = false) throws -> (url: URL, builder: FatImageBuilder) {
        var builder = FatImageBuilder(fat32: fat32, volumeOffset: volumeOffset)
        var image = builder.build()
        if gpt {
            image.replaceSubrange(512 ..< 520, with: Data("EFI PART".utf8))
            image.replaceSubrange(512 + 72 ..< 512 + 76, with: FatImageBuilder.littleEndian(UInt32(2)))
            image.replaceSubrange(512 + 80 ..< 512 + 84, with: FatImageBuilder.littleEndian(UInt32(4)))
            image.replaceSubrange(512 + 84 ..< 512 + 88, with: FatImageBuilder.littleEndian(UInt32(128)))
            // The first entry is unused, the second one is the FAT partition
            let entry = 2 * 512 + 128
            image.replaceSubrange(entry ..< entry + 16, with: Data(repeating: 0xAB, count: 16))
            image.replaceSubrange(entry + 32 ..< entry + 36, with: FatImageBuilder.littleEndian(UInt32(volumeOffset / 512)))
        }
        let url = root.appendingPathComponent(UUID().uuidString + ".img")
        try image.write(to: url)
        return (url, builder)
    }
}

/// Builds a FAT16 or FAT32 volume holding:
///   MACMULATOR (volume label), a deleted entry, "Long File Name.txt" (LONGFI~1.TXT), README.TXT, EMPTY.TXT,
///   EFI/OC/CONFIG.PLI (after a long name that belongs to another entry) and EFI/OC/config.plist (CONFIG~1.PLI),
///   spread over fragmented clusters
private struct FatImageBuilder {
    static let longFile = Data((0 ..< 700).map { UInt8($0 % 256) })
    static let config = Data(String(repeating: "<key>config</key>\n", count: 70).utf8)
    private static let bytesPerSector = 512

    let isFat32: Bool
    let volumeOffset: Int
    private let clusterCount: Int
    private let reservedSectors: Int
    private let rootEntryCount: Int
    private let fatSectors: Int
    private var image = Data()
    private var nextCluster = 2
    private(set) var originalConfigChain: [Int] = []

    init(fat32: Bool, volumeOffset: Int = 0, clusterCount: Int? = nil) {
        isFat32 = fat32
        self.volumeOffset = volumeOffset
        self.clusterCount = clusterCount ?? (fat32 ? 66000 : 5000)
        reservedSectors = fat32 ? 32 : 1
        rootEntryCount = fat32 ? 0 : 512
        fatSectors = ((self.clusterCount + 2) * (fat32 ? 4 : 2) + Self.bytesPerSector - 1) / Self.bytesPerSector
    }

    private var fatOffset: Int {
        volumeOffset + reservedSectors * Self.bytesPerSector
    }

    private var rootDirectoryOffset: Int {
        fatOffset + 2 * fatSectors * Self.bytesPerSector
    }

    private var dataOffset: Int {
        rootDirectoryOffset + rootEntryCount * 32
    }

    private var endOfChain: UInt32 {
        isFat32 ? 0x0FFF_FFFF : 0xFFFF
    }

    mutating func build() -> Data {
        let totalSectors = (dataOffset - volumeOffset) / Self.bytesPerSector + clusterCount
        image = Data(count: volumeOffset + totalSectors * Self.bytesPerSector)
        writeBootSector(totalSectors: totalSectors)
        setFat(0, isFat32 ? 0x0FFF_FFF8 : 0xFFF8)
        setFat(1, endOfChain)
        nextCluster = 2

        var rootCluster = 0
        if isFat32 {
            rootCluster = allocate(Data(count: Self.bytesPerSector))
        }
        let efiCluster = allocate(Data(count: Self.bytesPerSector))
        let ocCluster = allocate(Data(count: Self.bytesPerSector))
        let configCluster = allocate(Self.config, reservedBits: isFat32)
        originalConfigChain = chain(from: configCluster, in: image)

        let decoyShortName = "CONFIG  PLI"
        var oc = [entry(".          ", 0x10, ocCluster, 0), entry("..         ", 0x10, efiCluster, 0)]
        // A long name whose checksum belongs to another entry must be ignored
        oc += longNameEntries("wrong.plist", checksumOf: "WRONG   PLI")
        oc.append(entry(decoyShortName, 0x20, allocate(Data("decoy".utf8)), 5))
        oc += longNameEntries("config.plist", checksumOf: "CONFIG~1PLI")
        oc.append(entry("CONFIG~1PLI", 0x20, configCluster, Self.config.count))
        put(oc, at: clusterOffset(ocCluster))

        put([entry(".          ", 0x10, efiCluster, 0), entry("..         ", 0x10, 0, 0), entry("OC         ", 0x10, ocCluster, 0)], at: clusterOffset(efiCluster))

        var rootEntries = [entry("MACMULATOR ", 0x08, 0, 0)]
        var deleted = entry("DELETED TXT", 0x20, 0, 0)
        deleted[0] = 0xE5
        rootEntries.append(deleted)
        rootEntries += longNameEntries("Long File Name.txt", checksumOf: "LONGFI~1TXT")
        rootEntries.append(entry("LONGFI~1TXT", 0x20, allocate(Self.longFile), Self.longFile.count))
        // FAT16 uses the high word of the first cluster for other purposes: it must be ignored
        var readme = entry("README  TXT", 0x20, allocate(Data("Hello FAT!".utf8)), 10)
        if !isFat32 {
            readme.replaceSubrange(20 ..< 22, with: [0x34, 0x12])
        }
        rootEntries.append(readme)
        rootEntries.append(entry("EMPTY   TXT", 0x20, 0, 0))

        rootEntries.append(entry("EFI        ", 0x10, efiCluster, 0))
        put(rootEntries, at: isFat32 ? clusterOffset(rootCluster) : rootDirectoryOffset)
        return image
    }

    func fat(_ copy: Int, in raw: Data) -> Data {
        let start = fatOffset + copy * fatSectors * Self.bytesPerSector
        return raw.subdata(in: start ..< start + fatSectors * Self.bytesPerSector)
    }

    func fatEntry(_ cluster: Int, in raw: Data) -> UInt32 {
        let size = isFat32 ? 4 : 2
        let start = fatOffset + cluster * size
        return (0 ..< size).reduce(UInt32(0)) { $0 | UInt32(raw[start + $1]) << (8 * $1) }
    }

    /// The cluster chain of a file, found through the directory entries of the image
    func chain(of path: String, in raw: Data) -> [Int] {
        var directory = isFat32 ? clusterOffset(2) : rootDirectoryOffset
        var firstCluster = 0
        for component in path.split(separator: "/") {
            let shortName = component == "config.plist" ? "CONFIG~1PLI" : component.padding(toLength: 11, withPad: " ", startingAt: 0)
            for offset in stride(from: directory, to: directory + Self.bytesPerSector, by: 32) where raw.subdata(in: offset ..< offset + 11) == Data(shortName.utf8) {
                firstCluster = Int(raw[offset + 26]) | Int(raw[offset + 27]) << 8 | (isFat32 ? Int(raw[offset + 20]) << 16 | Int(raw[offset + 21]) << 24 : 0)
                directory = clusterOffset(firstCluster)
            }
        }
        return chain(from: firstCluster, in: raw)
    }

    static func littleEndian(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    private func chain(from firstCluster: Int, in raw: Data) -> [Int] {
        var chain: [Int] = []
        var cluster = firstCluster
        while cluster >= 2, Int64(cluster) < (isFat32 ? 0x0FFF_FFF8 : 0xFFF8) {
            chain.append(cluster)
            cluster = Int(fatEntry(cluster, in: raw) & 0x0FFF_FFFF)
        }
        return chain
    }

    private func clusterOffset(_ cluster: Int) -> Int {
        dataOffset + (cluster - 2) * Self.bytesPerSector
    }

    private mutating func writeBootSector(totalSectors: Int) {
        var boot = Data(count: Self.bytesPerSector)
        boot.replaceSubrange(0 ..< 3, with: [0xEB, 0x3C, 0x90])
        boot.replaceSubrange(11 ..< 13, with: Self.littleEndian(UInt16(Self.bytesPerSector)))
        boot[13] = 1
        boot.replaceSubrange(14 ..< 16, with: Self.littleEndian(UInt16(reservedSectors)))
        boot[16] = 2
        boot.replaceSubrange(17 ..< 19, with: Self.littleEndian(UInt16(rootEntryCount)))
        if isFat32 || totalSectors > 0xFFFF {
            boot.replaceSubrange(32 ..< 36, with: Self.littleEndian(UInt32(totalSectors)))
        } else {
            boot.replaceSubrange(19 ..< 21, with: Self.littleEndian(UInt16(totalSectors)))
        }
        boot[21] = 0xF8
        if isFat32 {
            boot.replaceSubrange(36 ..< 40, with: Self.littleEndian(UInt32(fatSectors)))
            boot.replaceSubrange(44 ..< 48, with: Self.littleEndian(UInt32(2)))
        } else {
            boot.replaceSubrange(22 ..< 24, with: Self.littleEndian(UInt16(fatSectors)))
        }
        boot.replaceSubrange(510 ..< 512, with: [0x55, 0xAA])
        image.replaceSubrange(volumeOffset ..< volumeOffset + Self.bytesPerSector, with: boot)
    }

    private mutating func setFat(_ cluster: Int, _ value: UInt32) {
        let bytes = isFat32 ? Self.littleEndian(value) : Self.littleEndian(UInt16(value & 0xFFFF))
        for copy in 0 ..< 2 {
            let start = fatOffset + copy * fatSectors * Self.bytesPerSector + cluster * bytes.count
            image.replaceSubrange(start ..< start + bytes.count, with: bytes)
        }
    }

    /// Stores the data in a cluster chain that leaves a free cluster after each of its clusters
    private mutating func allocate(_ data: Data, reservedBits: Bool = false) -> Int {
        guard !data.isEmpty else { return 0 }
        let clusters = (0 ..< (data.count + Self.bytesPerSector - 1) / Self.bytesPerSector).map { _ in
            defer { nextCluster += 2 }
            return nextCluster
        }
        for (index, cluster) in clusters.enumerated() {
            let next = index + 1 < clusters.count ? UInt32(clusters[index + 1]) : endOfChain
            setFat(cluster, next | (reservedBits ? 0xF000_0000 : 0))
            let chunk = data.subdata(in: index * Self.bytesPerSector ..< min(data.count, (index + 1) * Self.bytesPerSector))
            image.replaceSubrange(clusterOffset(cluster) ..< clusterOffset(cluster) + chunk.count, with: chunk)
        }
        return clusters[0]
    }

    private mutating func put(_ entries: [Data], at offset: Int) {
        let data = entries.reduce(Data(), +)
        image.replaceSubrange(offset ..< offset + data.count, with: data)
    }

    private func entry(_ shortName: String, _ attributes: UInt8, _ cluster: Int, _ size: Int) -> Data {
        var d = Data(shortName.utf8)
        d.append(attributes)
        d.append(Data(count: 8))
        d.append(Self.littleEndian(UInt16(cluster >> 16)))
        d.append(Data(count: 4))
        d.append(Self.littleEndian(UInt16(cluster & 0xFFFF)))
        d.append(Self.littleEndian(UInt32(size)))
        return d
    }

    /// The long name entries of a file, last part first, as they are stored before its short name entry
    private func longNameEntries(_ name: String, checksumOf shortName: String) -> [Data] {
        let checksum = Array(shortName.utf8).reduce(UInt8(0)) { ((($0 & 1) << 7) &+ ($0 >> 1)) &+ $1 }
        var units = Array(name.utf16)
        if units.count % 13 != 0 {
            units.append(0)
        }
        while units.count % 13 != 0 {
            units.append(0xFFFF)
        }
        let parts = stride(from: 0, to: units.count, by: 13).map { Array(units[$0 ..< $0 + 13]) }
        return parts.enumerated().reversed().map { index, part in
            var d = Data([UInt8(index + 1) | (index == parts.count - 1 ? 0x40 : 0)])
            part[0 ..< 5].forEach { d.append(Self.littleEndian($0)) }
            d.append(contentsOf: [0x0F, 0, checksum])
            part[5 ..< 11].forEach { d.append(Self.littleEndian($0)) }
            d.append(contentsOf: [0, 0])
            part[11 ..< 13].forEach { d.append(Self.littleEndian($0)) }
            return d
        }
    }
}
