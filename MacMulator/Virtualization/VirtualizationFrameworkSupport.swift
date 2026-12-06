//
//  VirtualizationFrameworkSupport.swift
//  MacMulator
//
//  Created by Vale on 17/09/22.
//

import Foundation
import Virtualization

class VirtualizationFrameworkSupport {
    static let RESTORE_IMAGE_NAME = "macos-restore-image.ipsw"
    static let AUXILIARY_STORAGE_NAME = "auxiliary-storage"
    static let MACHINE_IDENTIFIER_NAME = "machine-identifier"
    static let HARDWARE_MODEL_NAME = "hardware-model"
    static let EFI_VARIABLE_STORE_NAME = "efi-var-store"
    static let SHARED_FOLDERS_TAG = "MacMulator"

    @available(macOS 13.0, *)
    static func createDirectorySharingDevices(vm: VirtualMachine) -> [VZDirectorySharingDeviceConfiguration] {
        guard Utils.sharedFoldersBackend(vm) == .virtioFS else { return [] }
        // Added even without folders, so that folders can be shared while the VM is running
        let tag = vm.os == QemuConstants.OS_MAC ? VZVirtioFileSystemDeviceConfiguration.macOSGuestAutomountTag : SHARED_FOLDERS_TAG
        let device = VZVirtioFileSystemDeviceConfiguration(tag: tag)
        device.share = createDirectoryShare(vm: vm)
        return [device]
    }

    static func createDirectoryShare(vm: VirtualMachine) -> VZMultipleDirectoryShare {
        var directories: [String: VZSharedDirectory] = [:]
        guard Utils.sharedFoldersBackend(vm) == .virtioFS else { return VZMultipleDirectoryShare(directories: directories) }

        for sharedFolder in vm.sharedFolders ?? [] {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: sharedFolder.path, isDirectory: &isDirectory), isDirectory.boolValue, let baseName = directoryName(for: sharedFolder) else { continue }
            var name = baseName
            var counter = 2
            while directories.keys.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                name = baseName + " " + String(counter)
                counter += 1
            }
            directories[name] = VZSharedDirectory(url: URL(fileURLWithPath: sharedFolder.path), readOnly: vm.isSharedFolderReadOnly(sharedFolder))
        }
        return VZMultipleDirectoryShare(directories: directories)
    }

    private static func directoryName(for sharedFolder: SharedFolder) -> String? {
        // Folders like the root of a volume ("/") have no valid name of their own: the Finder one is used instead
        for name in [sharedFolder.name, FileManager.default.displayName(atPath: sharedFolder.path)] where (try? VZMultipleDirectoryShare.validateName(name)) != nil {
            return name
        }
        return nil
    }
}
