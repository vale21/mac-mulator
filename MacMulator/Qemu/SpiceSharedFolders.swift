//
//  SpiceSharedFolders.swift
//  MacMulator
//
//  Created by Vale on 30/11/2026.
//

import Foundation

enum SpiceSharedFolders {
    // Empty and read only: what the guest sees when MacMulator can't prepare its folders
    static let fallbackRoot = "/var/empty"

    private static let rootPermissions = 0o555
    private static let writablePermissions = 0o755

    static func rootPath(for vm: VirtualMachine) -> String {
        NSTemporaryDirectory() + "MacMulator-shares/" + vm.id
    }

    @discardableResult
    static func sync(for vm: VirtualMachine) throws -> String {
        let fileManager = FileManager.default
        let root = rootPath(for: vm)
        try fileManager.createDirectory(atPath: root, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: writablePermissions], ofItemAtPath: root)
        defer {
            // A read-only root keeps the guest from creating files beside the shared folders
            try? fileManager.setAttributes([.posixPermissions: rootPermissions], ofItemAtPath: root)
        }

        var wanted = linkTargets(for: vm)
        for name in try fileManager.contentsOfDirectory(atPath: root) {
            let linkPath = root + "/" + name
            guard let target = try? fileManager.destinationOfSymbolicLink(atPath: linkPath) else { continue }
            if wanted[name] == target {
                wanted.removeValue(forKey: name)
            } else {
                // unlink() removes the link only, never the folder it points to
                unlink(linkPath)
            }
        }
        for (name, target) in wanted {
            try fileManager.createSymbolicLink(atPath: root + "/" + name, withDestinationPath: target)
        }
        return root
    }

    static func remove(for vm: VirtualMachine) {
        let fileManager = FileManager.default
        let root = rootPath(for: vm)
        guard fileManager.fileExists(atPath: root) else { return }
        try? fileManager.setAttributes([.posixPermissions: writablePermissions], ofItemAtPath: root)
        for name in (try? fileManager.contentsOfDirectory(atPath: root)) ?? [] where (try? fileManager.destinationOfSymbolicLink(atPath: root + "/" + name)) != nil {
            unlink(root + "/" + name)
        }
        // rmdir() fails, leaving it in place, if anything but the links was in it
        rmdir(root)
    }

    private static func linkTargets(for vm: VirtualMachine) -> [String: String] {
        guard Utils.sharedFoldersBackend(vm) == .spice else { return [:] }

        var targets: [String: String] = [:]
        for sharedFolder in vm.sharedFolders ?? [] where FileManager.default.fileExists(atPath: sharedFolder.path) {
            var name = sharedFolder.name
            var counter = 2
            while targets.keys.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                name = sharedFolder.name + " " + String(counter)
                counter += 1
            }
            targets[name] = sharedFolder.path
        }
        return targets
    }
}
