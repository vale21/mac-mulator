//
//  FatImage.swift
//  MacMulator
//

import Foundation

enum FatImageError: LocalizedError {
    case unsupportedFormat
    case fileNotFound(String)
    case diskFull

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            NSLocalizedString("FatImage.unsupportedFormat", comment: "")
        case let .fileNotFound(path):
            String(format: NSLocalizedString("FatImage.fileNotFound", comment: ""), path)
        case .diskFull:
            NSLocalizedString("FatImage.diskFull", comment: "")
        }
    }
}

final class FatImage {
    private struct DirectoryEntry {
        let name: String
        let shortName: String
        let attributes: UInt8
        let firstCluster: UInt32
        let size: UInt32
        let offset: UInt64

        var isDirectory: Bool { attributes & 0x10 != 0 }
    }

    private let handle: FileHandle
    private let isFat32: Bool
    private let bytesPerSector: Int
    private let clusterSize: Int
    private let clusterCount: UInt32
    private let fatOffset: UInt64
    private let fatByteCount: Int
    private let numberOfFats: Int
    private let rootDirectoryOffset: UInt64
    private let rootEntryCount: Int
    private let rootCluster: UInt32
    private let dataOffset: UInt64
    private var fat: Data
    private var fatChanged = false

    init(path: String) throws {
        handle = try FileHandle(forUpdating: URL(fileURLWithPath: path))
        do {
            let volumeOffset = try FatImage.volumeOffset(handle)
            let bootSector = try FatImage.read(handle, at: volumeOffset, count: 512)
            guard bootSector.count == 512, bootSector.uint16(at: 510) == 0xAA55 else { throw FatImageError.unsupportedFormat }

            bytesPerSector = Int(bootSector.uint16(at: 11))
            let sectorsPerCluster = Int(bootSector[bootSector.startIndex + 13])
            let reservedSectors = Int(bootSector.uint16(at: 14))
            numberOfFats = Int(bootSector[bootSector.startIndex + 16])
            rootEntryCount = Int(bootSector.uint16(at: 17))
            let totalSectors = bootSector.uint16(at: 19) != 0 ? Int(bootSector.uint16(at: 19)) : Int(bootSector.uint32(at: 32))
            let fatSectors = bootSector.uint16(at: 22) != 0 ? Int(bootSector.uint16(at: 22)) : Int(bootSector.uint32(at: 36))
            guard [512, 1024, 2048, 4096].contains(bytesPerSector), sectorsPerCluster > 0, sectorsPerCluster & (sectorsPerCluster - 1) == 0,
                  numberOfFats > 0, reservedSectors > 0, fatSectors > 0
            else { throw FatImageError.unsupportedFormat }

            let rootDirectorySectors = (rootEntryCount * 32 + bytesPerSector - 1) / bytesPerSector
            let firstDataSector = reservedSectors + numberOfFats * fatSectors + rootDirectorySectors
            guard totalSectors > firstDataSector else { throw FatImageError.unsupportedFormat }
            clusterCount = UInt32((totalSectors - firstDataSector) / sectorsPerCluster)
            // FAT12 is only used by volumes far smaller than a boot image
            guard clusterCount >= 4085 else { throw FatImageError.unsupportedFormat }
            isFat32 = clusterCount >= 65525

            clusterSize = sectorsPerCluster * bytesPerSector
            fatOffset = volumeOffset + UInt64(reservedSectors * bytesPerSector)
            fatByteCount = fatSectors * bytesPerSector
            rootDirectoryOffset = fatOffset + UInt64(numberOfFats * fatByteCount)
            rootCluster = isFat32 ? bootSector.uint32(at: 44) & 0x0FFF_FFFF : 0
            dataOffset = volumeOffset + UInt64(firstDataSector * bytesPerSector)
            fat = try FatImage.read(handle, at: fatOffset, count: fatByteCount)
            guard fat.count == fatByteCount, fat.count >= (Int(clusterCount) + 2) * (isFat32 ? 4 : 2) else { throw FatImageError.unsupportedFormat }
        } catch {
            try? handle.close()
            throw error
        }
    }

    deinit {
        try? handle.close()
    }

    func readFile(_ path: String) throws -> Data {
        let entry = try findEntry(path)
        var data = Data()
        for cluster in try clusterChain(from: entry.firstCluster) {
            try data.append(FatImage.read(handle, at: clusterOffset(cluster), count: clusterSize))
        }
        guard data.count >= Int(entry.size) else { throw FatImageError.unsupportedFormat }
        return data.prefix(Int(entry.size))
    }

    func writeFile(_ path: String, _ data: Data) throws {
        let entry = try findEntry(path)
        let chain = try clusterChain(from: entry.firstCluster)
        let neededClusters = (data.count + clusterSize - 1) / clusterSize

        var clusters = Array(chain.prefix(neededClusters))
        var candidate: UInt32 = 2
        while clusters.count < neededClusters {
            guard candidate < clusterCount + 2 else { throw FatImageError.diskFull }
            if fatEntry(candidate) == 0 {
                clusters.append(candidate)
            }
            candidate += 1
        }

        for (index, cluster) in clusters.enumerated() {
            setFatEntry(cluster, index + 1 < clusters.count ? clusters[index + 1] : endOfChain)
            var chunk = data.subdata(in: index * clusterSize ..< min(data.count, (index + 1) * clusterSize))
            chunk.append(Data(count: clusterSize - chunk.count))
            try FatImage.write(handle, chunk, at: clusterOffset(cluster))
        }
        for cluster in chain.dropFirst(neededClusters) {
            setFatEntry(cluster, 0)
        }
        try flushFat()

        let firstCluster = clusters.first ?? 0
        var entryFields = Data()
        entryFields.appendLittleEndian(UInt16(firstCluster >> 16))
        try FatImage.write(handle, entryFields, at: entry.offset + 20)
        entryFields = Data()
        entryFields.appendLittleEndian(UInt16(firstCluster & 0xFFFF))
        entryFields.appendLittleEndian(UInt32(data.count))
        try FatImage.write(handle, entryFields, at: entry.offset + 26)
        try handle.synchronize()
    }

    private var endOfChain: UInt32 {
        isFat32 ? 0x0FFF_FFFF : 0xFFFF
    }

    private func fatEntry(_ cluster: UInt32) -> UInt32 {
        isFat32 ? fat.uint32(at: Int(cluster) * 4) & 0x0FFF_FFFF : UInt32(fat.uint16(at: Int(cluster) * 2))
    }

    private func setFatEntry(_ cluster: UInt32, _ value: UInt32) {
        var bytes = Data()
        if isFat32 {
            // The top 4 bits of a FAT32 entry are reserved and must be preserved
            bytes.appendLittleEndian(fat.uint32(at: Int(cluster) * 4) & 0xF000_0000 | value & 0x0FFF_FFFF)
        } else {
            bytes.appendLittleEndian(UInt16(value & 0xFFFF))
        }
        let start = fat.startIndex + Int(cluster) * bytes.count
        fat.replaceSubrange(start ..< start + bytes.count, with: bytes)
        fatChanged = true
    }

    private func flushFat() throws {
        guard fatChanged else { return }
        for index in 0 ..< numberOfFats {
            try FatImage.write(handle, fat, at: fatOffset + UInt64(index * fatByteCount))
        }
        fatChanged = false
    }

    private func clusterChain(from firstCluster: UInt32) throws -> [UInt32] {
        var chain: [UInt32] = []
        var cluster = firstCluster
        while cluster != 0 {
            guard cluster >= 2, cluster < clusterCount + 2, chain.count < Int(clusterCount) else { throw FatImageError.unsupportedFormat }
            chain.append(cluster)
            let next = fatEntry(cluster)
            if next >= (isFat32 ? 0x0FFF_FFF8 : 0xFFF8) {
                break
            }
            cluster = next
        }
        return chain
    }

    private func clusterOffset(_ cluster: UInt32) -> UInt64 {
        dataOffset + UInt64(cluster - 2) * UInt64(clusterSize)
    }

    private func findEntry(_ path: String) throws -> DirectoryEntry {
        let components = path.split(separator: "/").map(String.init)
        guard !components.isEmpty else { throw FatImageError.fileNotFound(path) }

        var directoryCluster: UInt32? = isFat32 ? rootCluster : nil
        for (index, component) in components.enumerated() {
            let entries = try directoryEntries(directoryCluster)
            guard let entry = entries.first(where: { $0.name.caseInsensitiveCompare(component) == .orderedSame || $0.shortName.caseInsensitiveCompare(component) == .orderedSame }) else {
                throw FatImageError.fileNotFound(path)
            }
            if index == components.count - 1 {
                guard !entry.isDirectory else { throw FatImageError.fileNotFound(path) }
                return entry
            }
            guard entry.isDirectory else { throw FatImageError.fileNotFound(path) }
            directoryCluster = entry.firstCluster == 0 && isFat32 ? rootCluster : entry.firstCluster
        }
        throw FatImageError.fileNotFound(path)
    }

    private func directoryEntries(_ cluster: UInt32?) throws -> [DirectoryEntry] {
        var regions: [(offset: UInt64, data: Data)] = []
        if let cluster, cluster != 0 {
            for chainCluster in try clusterChain(from: cluster) {
                let offset = clusterOffset(chainCluster)
                try regions.append((offset, FatImage.read(handle, at: offset, count: clusterSize)))
            }
        } else {
            try regions.append((rootDirectoryOffset, FatImage.read(handle, at: rootDirectoryOffset, count: rootEntryCount * 32)))
        }

        var entries: [DirectoryEntry] = []
        var longNameParts: [Int: String] = [:]
        var longNameChecksum: UInt8?
        for region in regions {
            for entryStart in stride(from: 0, to: region.data.count - 31, by: 32) {
                let raw = region.data.subdata(in: region.data.startIndex + entryStart ..< region.data.startIndex + entryStart + 32)
                let attributes = raw[11]
                if raw[0] == 0x00 {
                    return entries
                }
                if raw[0] == 0xE5 {
                    longNameParts = [:]
                    continue
                }
                if attributes & 0x3F == 0x0F {
                    if raw[0] & 0x40 != 0 {
                        longNameParts = [:]
                        longNameChecksum = raw[13]
                    }
                    longNameParts[Int(raw[0] & 0x1F)] = FatImage.longNamePart(raw)
                    continue
                }

                let shortName = FatImage.shortName(raw)
                var name = shortName
                if !longNameParts.isEmpty, longNameChecksum == FatImage.checksum(Array(raw[0 ..< 11])) {
                    name = longNameParts.keys.sorted().compactMap { longNameParts[$0] }.joined()
                }
                longNameParts = [:]
                longNameChecksum = nil
                guard attributes & 0x08 == 0 else { continue }

                let firstCluster = UInt32(raw.uint16(at: 20)) << 16 | UInt32(raw.uint16(at: 26))
                entries.append(DirectoryEntry(name: name, shortName: shortName, attributes: attributes, firstCluster: isFat32 ? firstCluster : firstCluster & 0xFFFF, size: raw.uint32(at: 28), offset: region.offset + UInt64(entryStart)))
            }
        }
        return entries
    }

    private static func longNamePart(_ raw: Data) -> String {
        var units: [UInt16] = []
        for range in [1 ..< 11, 14 ..< 26, 28 ..< 32] {
            for offset in stride(from: range.lowerBound, to: range.upperBound, by: 2) {
                let unit = raw.uint16(at: offset)
                if unit == 0x0000 || unit == 0xFFFF {
                    return String(decoding: units, as: UTF16.self)
                }
                units.append(unit)
            }
        }
        return String(decoding: units, as: UTF16.self)
    }

    private static func shortName(_ raw: Data) -> String {
        let base = String(decoding: raw[0 ..< 8], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        let ext = String(decoding: raw[8 ..< 11], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return ext.isEmpty ? base : base + "." + ext
    }

    private static func checksum(_ shortName: [UInt8]) -> UInt8 {
        shortName.reduce(UInt8(0)) { sum, byte in
            ((sum & 1) << 7) &+ (sum >> 1) &+ byte
        }
    }

    private static func volumeOffset(_ handle: FileHandle) throws -> UInt64 {
        let header = try read(handle, at: 512, count: 92)
        guard header.count == 92, header.prefix(8) == Data("EFI PART".utf8) else { return 0 }

        let entriesOffset = (UInt64(header.uint32(at: 72)) | UInt64(header.uint32(at: 76)) << 32) * 512
        let entryCount = Int(header.uint32(at: 80))
        let entrySize = Int(header.uint32(at: 84))
        guard entrySize >= 128, entryCount > 0, entryCount <= 1024 else { throw FatImageError.unsupportedFormat }

        let entries = try read(handle, at: entriesOffset, count: entryCount * entrySize)
        for start in stride(from: 0, to: entries.count - entrySize + 1, by: entrySize) {
            let entry = entries.subdata(in: entries.startIndex + start ..< entries.startIndex + start + entrySize)
            if entry.prefix(16).contains(where: { $0 != 0 }) {
                return (UInt64(entry.uint32(at: 32)) | UInt64(entry.uint32(at: 36)) << 32) * 512
            }
        }
        throw FatImageError.unsupportedFormat
    }

    private static func read(_ handle: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        try handle.seek(toOffset: offset)
        return try handle.read(upToCount: count) ?? Data()
    }

    private static func write(_ handle: FileHandle, _ data: Data, at offset: UInt64) throws {
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: data)
    }
}

private extension Data {
    func uint16(at offset: Int) -> UInt16 {
        UInt16(self[startIndex + offset]) | UInt16(self[startIndex + offset + 1]) << 8
    }

    func uint32(at offset: Int) -> UInt32 {
        UInt32(uint16(at: offset)) | UInt32(uint16(at: offset + 2)) << 16
    }

    mutating func appendLittleEndian(_ value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
