//
//  VirtualizationFrameworkSupport.swift
//  MacMulator
//
//  Created by Vale on 17/09/22.
//

import Cocoa
import Virtualization

enum VirtualizationFrameworkError: LocalizedError {
    case mainDriveNotFound
    case driveUnavailable(path: String, reason: String)
    case vmFileUnreadable(fileName: String)
    case restoreImageUnsupported
    case diskCreationFailed(reason: String)

    var errorDescription: String? {
        switch self {
        case .mainDriveNotFound:
            NSLocalizedString("VirtualizationFrameworkError.mainDriveNotFound", comment: "")
        case let .driveUnavailable(path, reason):
            String(format: NSLocalizedString("VirtualizationFrameworkError.driveUnavailable", comment: ""), path, reason)
        case let .vmFileUnreadable(fileName):
            String(format: NSLocalizedString("VirtualizationFrameworkError.vmFileUnreadable", comment: ""), fileName)
        case .restoreImageUnsupported:
            NSLocalizedString("VirtualizationFrameworkError.restoreImageUnsupported", comment: "")
        case let .diskCreationFailed(reason):
            String(format: NSLocalizedString("VirtualizationFrameworkError.diskCreationFailed", comment: ""), reason)
        }
    }
}

class VirtualizationFrameworkSupport {
    static let RESTORE_IMAGE_NAME = "macos-restore-image.ipsw"
    static let AUXILIARY_STORAGE_NAME = "auxiliary-storage"
    static let MACHINE_IDENTIFIER_NAME = "machine-identifier"
    static let HARDWARE_MODEL_NAME = "hardware-model"
    static let EFI_VARIABLE_STORE_NAME = "efi-var-store"
    static let SHARED_FOLDERS_TAG = "MacMulator"
    static let ROSETTA_TAG = "rosetta"
    static let ROSETTA_CACHE_SOCKET = "rosetta"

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

    @available(macOS 13.0, *)
    static func createRosettaDevices(vm: VirtualMachine) -> [VZDirectorySharingDeviceConfiguration] {
        #if arch(arm64)
            guard #available(macOS 14.0, *), Utils.isRosettaSupported(vm), vm.isRosettaEnabled, let share = try? VZLinuxRosettaDirectoryShare() else { return [] }
            // rosettad, started by MacMulator Tools in the guest, keeps the translations on this socket. An abstract
            // socket, as x86_64 programs never connect to rosettad through a Unix socket
            try? share.setCachingOptions(.abstractSocket(ROSETTA_CACHE_SOCKET))
            let device = VZVirtioFileSystemDeviceConfiguration(tag: ROSETTA_TAG)
            device.share = share
            return [device]
        #else
            return []
        #endif
    }

    static func isRosettaInstallationNeeded(vm: VirtualMachine) -> Bool {
        #if arch(arm64)
            if #available(macOS 14.0, *) {
                return Utils.isRosettaSupported(vm) && vm.isRosettaEnabled && VZLinuxRosettaDirectoryShare.availability == .notInstalled
            }
        #endif
        return false
    }

    /// Asks to install Rosetta, then installs it: the system shows its own authorization prompt and downloads it.
    static func installRosetta(window: NSWindow?, vm: VirtualMachine, message: String, uponCompletion: @escaping (Bool) -> Void) {
        #if arch(arm64)
            if #available(macOS 14.0, *) {
                Utils.showPrompt(window: window, style: NSAlert.Style.informational, message: message, completionHandler: { response in
                    guard response.rawValue == Utils.ALERT_RESP_OK else {
                        uponCompletion(false)
                        return
                    }
                    VZLinuxRosettaDirectoryShare.installRosetta { error in
                        DispatchQueue.main.async {
                            guard let error else {
                                uponCompletion(true)
                                return
                            }
                            if (error as? VZError)?.code == .operationCancelled {
                                uponCompletion(false)
                                return
                            }
                            Utils.showAlert(window: window, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualizationFrameworkSupport.rosettaInstallFailed", comment: ""), error.localizedDescription), completionHandler: { _ in uponCompletion(false) }, virtualMachine: vm)
                        }
                    }
                }, virtualMachine: vm)
                return
            }
        #endif
        uponCompletion(false)
    }

    private static func directoryName(for sharedFolder: SharedFolder) -> String? {
        // Folders like the root of a volume ("/") have no valid name of their own: the Finder one is used instead
        for name in [sharedFolder.name, FileManager.default.displayName(atPath: sharedFolder.path)] where (try? VZMultipleDirectoryShare.validateName(name)) != nil {
            return name
        }
        return nil
    }
}
