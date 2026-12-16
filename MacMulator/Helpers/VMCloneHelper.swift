//
//  VMCloneHelper.swift
//  MacMulator
//

import Foundation
import Virtualization

final class VMCloneHelper {
    private let parentFolder: String
    private let diskImageManager: (VirtualMachine) -> DiskImageManager

    init(parentFolder: String = Utils.getParentDir(WorkspaceState.shared.filePath), diskImageManager: @escaping (VirtualMachine) -> DiskImageManager = { DiskImageManagerFactory().create(isVirtualizationFrameworkInUse: $0.type == MacMulatorConstants.APPLE_TEMPLATE_VM) }) {
        self.parentFolder = parentFolder
        self.diskImageManager = diskImageManager
    }

    static func adoptIfCopy(_ vm: VirtualMachine, of registeredVMs: [VirtualMachine]) {
        // A copy of an already registered bundle carries the same ID as the original.
        guard let existing = registeredVMs.first(where: { $0.id == vm.id }), existing.path != vm.path else { return }
        vm.assignNewIdForClone()
        Utils.reassignConflictingHostPorts(vm)
        vm.writeToPlist()
    }

    func path(forVMNamed name: String) -> String {
        parentFolder + "/" + name + "." + MacMulatorConstants.VM_EXTENSION
    }

    /// Name for a new clone, with a " (2)", " (3)", ... suffix if a VM or a folder with the same name already exists.
    func cloneName(of name: String, linked: Bool, existingNames: [String]) -> String {
        let baseName = String(format: NSLocalizedString(linked ? "RootViewController.linkedCloneOf" : "RootViewController.fullCloneOf", comment: ""), name)
        var candidate = baseName
        var counter = 2
        while existingNames.contains(candidate) || FileManager.default.fileExists(atPath: path(forVMNamed: candidate)) {
            candidate = "\(baseName) (\(counter))"
            counter += 1
        }
        return candidate
    }

    func fullClone(_ vmToClone: VirtualMachine, named name: String, uponCompletion callback: @escaping (String?, String?) -> Void) {
        let newVMPath = path(forVMNamed: name)
        let shell = Shell()
        shell.runCommand("cp -c -R " + Utils.shellQuote(vmToClone.path) + " " + Utils.shellQuote(newVMPath), NSHomeDirectory(), uponCompletion: { terminationCode, errorMessage in
            guard terminationCode == 0 else {
                try? FileManager.default.removeItem(atPath: newVMPath)
                DispatchQueue.main.async {
                    callback(nil, String(format: NSLocalizedString("RootViewController.fullCloneFailed", comment: ""), errorMessage ?? ""))
                }
                return
            }
            self.completeClone(at: newVMPath, displayName: name, uponCompletion: callback)
        })
    }

    func linkedClone(_ vmToClone: VirtualMachine, named name: String, uponCompletion callback: @escaping (String?, String?) -> Void) {
        let newVMPath = path(forVMNamed: name)
        let templateDisks = vmToClone.drives.filter { $0.mediaType == QemuConstants.MEDIATYPE_DISK || $0.mediaType == QemuConstants.MEDIATYPE_NVME }
        let fail: (String) -> Void = { reason in
            DispatchQueue.main.async {
                callback(nil, String(format: NSLocalizedString("RootViewController.linkedCloneFailed", comment: ""), reason))
            }
        }

        // Overlays can only be stacked on top of sparse images, which is guaranteed by the template conversion.
        guard !templateDisks.isEmpty, templateDisks.allSatisfy({ $0.format == QemuConstants.FORMAT_QCOW2 || $0.format == QemuConstants.FORMAT_ASIF }) else {
            fail(NSLocalizedString("RootViewController.linkedCloneUnsupportedDrives", comment: ""))
            return
        }

        let fileManager = FileManager.default
        let templateDiskPaths = Set(templateDisks.map(\.path))
        do {
            // Copy everything but the disks, which are replaced by the overlays.
            try fileManager.createDirectory(atPath: newVMPath, withIntermediateDirectories: true)
            for item in try fileManager.contentsOfDirectory(atPath: vmToClone.path) {
                let sourcePath = vmToClone.path + "/" + item
                if !templateDiskPaths.contains(sourcePath) {
                    try fileManager.copyItem(atPath: sourcePath, toPath: newVMPath + "/" + item)
                }
            }
        } catch {
            try? fileManager.removeItem(atPath: newVMPath)
            fail("\(error)")
            return
        }

        let diskImageManager = diskImageManager(vmToClone)
        let overlays = templateDisks.map { templateDisk -> VirtualDrive in
            let overlay = templateDisk.clone()
            overlay.path = newVMPath + "/" + templateDisk.name + "." + MacMulatorConstants.DISK_EXTENSION
            overlay.backingPath = templateDisk.path
            return overlay
        }

        func createOverlay(at index: Int) {
            guard index < overlays.count else {
                completeClone(at: newVMPath, displayName: name, linkedDrives: overlays, uponCompletion: callback)
                return
            }
            diskImageManager.createLinkedDiskImage(overlays[index], backingDrive: templateDisks[index], newVMPath, uponCompletion: { errorCode, errorMessage in
                guard errorCode == 0 else {
                    try? fileManager.removeItem(atPath: newVMPath)
                    fail(errorMessage ?? "")
                    return
                }
                createOverlay(at: index + 1)
            })
        }
        createOverlay(at: 0)
    }

    func renamedPath(of vm: VirtualMachine) -> String? {
        let invalidCharacters = CharacterSet(charactersIn: "/:")
        let name = vm.displayName.components(separatedBy: invalidCharacters).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, URL(fileURLWithPath: vm.path).deletingPathExtension().lastPathComponent != name else { return nil }

        var newPath = path(forVMNamed: name)
        var counter = 2
        while FileManager.default.fileExists(atPath: newPath) {
            newPath = path(forVMNamed: "\(name) (\(counter))")
            counter += 1
        }
        return newPath
    }

    func moveVM(_ vm: VirtualMachine, to newPath: String, dependentClones: [VirtualMachine]) throws {
        let fileManager = FileManager.default
        let oldPath = vm.path
        let oldPrefix = oldPath + "/"
        let qemuDiskImageManager = QemuDiskImageManager()
        var rebasedImages: [(vm: VirtualMachine, path: String, backingPath: String)] = []
        func rollbackRebasedImages() {
            for image in rebasedImages.reversed() {
                do {
                    try qemuDiskImageManager.rebaseLinkedDiskImage(at: image.path, to: image.backingPath, for: image.vm)
                } catch {
                    NSLog("Failed to restore backing file for \(image.path): \(error.localizedDescription)")
                }
            }
        }

        do {
            for clone in dependentClones {
                for drive in clone.drives {
                    guard let backingPath = drive.backingPath, backingPath.hasPrefix(oldPrefix) else { continue }
                    guard drive.format == QemuConstants.FORMAT_QCOW2 else { continue }
                    let newBackingPath = newPath + "/" + backingPath.dropFirst(oldPrefix.count)
                    let diskName = URL(fileURLWithPath: drive.path).lastPathComponent
                    let snapshotImages = (clone.snapshots ?? []).flatMap(\.driveSnapshotPaths).filter {
                        URL(fileURLWithPath: $0).lastPathComponent == diskName
                    }
                    for imagePath in [drive.path] + snapshotImages {
                        try qemuDiskImageManager.rebaseLinkedDiskImage(at: imagePath, to: newBackingPath, for: clone)
                        rebasedImages.append((clone, imagePath, backingPath))
                    }
                }
            }
            try fileManager.moveItem(atPath: oldPath, toPath: newPath)
        } catch {
            rollbackRebasedImages()
            throw error
        }

        VirtualMachine.setupPaths(vm, newPath)
        vm.writeToPlist()

        // Linked clones refer to the drives of their template by absolute path.
        for other in dependentClones {
            var changed = false
            for drive in other.drives {
                if let backingPath = drive.backingPath, backingPath.hasPrefix(oldPrefix) {
                    drive.backingPath = newPath + "/" + backingPath.dropFirst(oldPrefix.count)
                    changed = true
                }
            }
            if changed {
                other.writeToPlist()
            }
        }
    }

    private func completeClone(at newVMPath: String, displayName: String, linkedDrives: [VirtualDrive] = [], uponCompletion callback: @escaping (String?, String?) -> Void) {
        guard let tempVm = VirtualMachine.readFromPlist(newVMPath, MacMulatorConstants.INFO_PLIST) else {
            DispatchQueue.main.async { callback(nil, nil) }
            return
        }
        tempVm.assignNewIdForClone()
        tempVm.macAddress = VZMACAddress.randomLocallyAdministered().string
        Utils.reassignConflictingHostPorts(tempVm)
        tempVm.displayName = displayName
        if tempVm.type == MacMulatorConstants.APPLE_TEMPLATE_VM {
            tempVm.type = MacMulatorConstants.APPLE_VM
        }
        if tempVm.type == MacMulatorConstants.QEMU_TEMPLATE_VM {
            tempVm.type = MacMulatorConstants.QEMU_VM
        }

        for linkedDrive in linkedDrives {
            tempVm.drives.first(where: { $0.path == linkedDrive.path })?.backingPath = linkedDrive.backingPath
        }

        if let provisioningInformation = tempVm.provisioningInformation {
            // The cloned plist points at the original's Keychain item; give the clone its own.
            let password = provisioningInformation.userPassword
            provisioningInformation.passwordKeychainId = UUID().uuidString
            provisioningInformation.userPassword = password
        }
        tempVm.writeToPlist()
        DispatchQueue.main.async { callback(newVMPath, nil) }
    }
}
