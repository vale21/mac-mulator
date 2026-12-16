//
//  VirtualMachine.swift
//  MacMulator
//
//  Created by Vale on 26/01/21.
//

import Foundation

class VirtualMachine: Codable, Hashable {
    private enum CodingKeys: String, CodingKey {
        case storedId = "id"
        case os, subtype, architecture, displayName, description, cpus, memory, displayResolution, displayOrigin, networkDevice, physicalBridgeNetworkDevice, videoDevice, qemuDisplay, enable3DAcceleration, enableSpiceDisplay, headless, drives, qemuPath, useBundledQemu, qemuCommand, hvf, portMappings, macAddress, type, bootMode, snapshots, usbPassthroughDevices, usbPassthroughDeviceNames, provisioningInformation, guestUserName, vmnetNetworkId, networkEnabled, networkMode, sharedFolders, sharedFoldersReadOnly, rosettaEnabled
    }

    /// Persisted as "id". Optional only so that plists written before IDs existed can be decoded.
    private var storedId: String?
    var os: String
    var subtype: String
    var architecture: String
    var path: String = ""
    var displayName: String
    var description: String
    var cpus: Int
    var memory: Int32
    var displayResolution: String
    var displayOrigin: String?
    var networkDevice: String?
    var physicalBridgeNetworkDevice: String?
    var videoDevice: String?
    var qemuDisplay: String? = QemuConstants.DISPLAY_DEFAULT
    var enable3DAcceleration: Bool? = true
    var enableSpiceDisplay: Bool? = true
    var headless: Bool? = false
    var drives: [VirtualDrive]
    var qemuPath: String?
    var useBundledQemu: Bool?
    var qemuCommand: String?
    var hvf: Bool?
    var portMappings: [PortMapping]?
    var macAddress: String?
    var type: String?
    var pauseSupported: Bool? = false
    var bootMode: String?
    var snapshots: [VirtualMachineSnapshot]?
    var usbPassthroughDevices: [String]?
    var usbPassthroughDeviceNames: [String: String]?
    var provisioningInformation: ProvisioningInformation? = nil
    var guestUserName: String?
    var vmnetNetworkId: String?
    var networkEnabled: Bool?
    var networkMode: String?
    var sharedFolders: [SharedFolder]?
    var sharedFoldersReadOnly: Bool?
    var rosettaEnabled: Bool?

    /// Unique identifier, assigned at creation time and never modified afterwards.
    /// VMs loaded from a legacy plist without an ID receive one in `readFromPlist`.
    var id: String {
        if let storedId {
            return storedId
        }
        let newId = UUID().uuidString
        storedId = newId
        return newId
    }

    var isNetworkEnabled: Bool {
        networkEnabled ?? true
    }

    var isRosettaEnabled: Bool {
        rosettaEnabled ?? Utils.isRosettaEnabledByDefault()
    }

    var usesVmnetNetwork: Bool {
        guard isNetworkEnabled else { return false }
        if type == MacMulatorConstants.APPLE_VM {
            return networkDevice == QemuConstants.ATTACHMENT_VMNET
        }
        return Utils.isQemuVirtualMachine(self) && networkMode == QemuConstants.NETWORK_MODE_VMNET
    }

    var hasLinkedDrives: Bool {
        drives.contains(where: \.isLinked)
    }

    init(os: String, subtype: String, architecture: String, path: String, displayName: String, description: String, memory: Int32, cpus: Int, displayResolution: String, displayOrigin: String, networkDevice: String, physicalBridgeNetworkDevice: String?, videoDevice: String, qemuDisplay: String, enable3DAcceleration: Bool, enableSpiceDisplay: Bool, hvf: Bool, macAddress: String?, type: String, bootMode: String) {
        storedId = UUID().uuidString
        self.os = os
        self.subtype = subtype
        self.architecture = architecture
        self.path = path
        self.displayName = displayName
        self.description = description
        self.memory = memory
        self.cpus = cpus
        self.displayResolution = displayResolution
        self.displayOrigin = displayOrigin
        self.networkDevice = networkDevice
        self.physicalBridgeNetworkDevice = physicalBridgeNetworkDevice
        self.videoDevice = videoDevice
        self.qemuDisplay = qemuDisplay
        self.enable3DAcceleration = enable3DAcceleration
        self.enableSpiceDisplay = enableSpiceDisplay
        self.hvf = hvf
        drives = []
        portMappings = Utils.defaultPortMappings(os: os)
        self.macAddress = macAddress
        self.type = type
        self.bootMode = bootMode
        snapshots = []
    }

    func addVirtualDrive(_ drive: VirtualDrive) {
        drives.append(drive)
    }

    func removeVirtualDrive(_ path: String) {
        if let index = drives.firstIndex(where: { $0.path == path }) {
            drives.remove(at: index)
        }
    }

    func containsVirtualDrive(_ path: String) -> Bool {
        if drives.firstIndex(where: { $0.path == path }) != nil {
            return true
        }
        return false
    }

    func addSnapshot(_ snapshot: VirtualMachineSnapshot) {
        if snapshots == nil {
            snapshots = []
        }
        snapshots?.append(snapshot)
        notifySnapshotsChanged()
    }

    func removeSnapshot(_ timestamp: Int64) {
        if let index = snapshots?.firstIndex(where: { $0.timestamp == timestamp }) {
            snapshots?.remove(at: index)
            notifySnapshotsChanged()
        }
    }

    func addPortMapping(_ portMapping: PortMapping) {
        portMappings?.append(portMapping)
    }

    func containsSharedFolder(_ path: String) -> Bool {
        sharedFolders?.contains(where: { $0.path == path }) ?? false
    }

    func addSharedFolder(_ sharedFolder: SharedFolder) {
        if sharedFolders == nil {
            sharedFolders = []
        }
        sharedFolders?.append(sharedFolder)
        notifySharedFoldersChanged()
    }

    var isSharedFoldersShareReadOnly: Bool {
        // SPICE has one read-only flag for the whole share: a folder that is read only on its own keeps the share read only
        sharedFoldersReadOnly == true || (sharedFolders ?? []).contains(where: \.readOnly)
    }

    func isSharedFolderReadOnly(_ sharedFolder: SharedFolder) -> Bool {
        sharedFolder.readOnly || sharedFoldersReadOnly == true
    }

    func setSharedFoldersReadOnly(_ readOnly: Bool) {
        sharedFoldersReadOnly = readOnly
        for sharedFolder in sharedFolders ?? [] {
            sharedFolder.readOnly = readOnly
        }
        notifySharedFoldersChanged()
    }

    func setSharedFolder(_ sharedFolder: SharedFolder, readOnly: Bool) {
        if sharedFoldersReadOnly == true {
            // The flag for the whole share also covers the other folders: keep them read only one by one
            for other in sharedFolders ?? [] {
                other.readOnly = true
            }
            sharedFoldersReadOnly = false
        }
        sharedFolder.readOnly = readOnly
        notifySharedFoldersChanged()
    }

    func removeSharedFolder(_ path: String) {
        if let index = sharedFolders?.firstIndex(where: { $0.path == path }) {
            sharedFolders?.remove(at: index)
            notifySharedFoldersChanged()
        }
    }

    static func readFromPlist(_ plistFilePath: String, _ plistFileName: String) -> VirtualMachine? {
        let fileManager = FileManager.default
        do {
            guard let xml = fileManager.contents(atPath: plistFilePath + "/" + plistFileName) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let vm = try PropertyListDecoder().decode(VirtualMachine.self, from: xml)
            setupPaths(vm, plistFilePath)
            var migrated = false
            if vm.storedId == nil {
                // Legacy VM created before IDs were introduced: assign one.
                _ = vm.id
                migrated = true
            }
            if vm.type == nil {
                // Legacy VM created before VM types were introduced: it can only be a QEMU one.
                vm.type = MacMulatorConstants.QEMU_VM
                migrated = true
            }
            if vm.type == MacMulatorConstants.QEMU_VM, vm.os == QemuConstants.OS_MAC,
               vm.architecture == QemuConstants.ARCH_X64, vm.videoDevice != QemuConstants.VGA_VIRTIO
            {
                // Intel macOS guests only work with virtio-vga without paravirtualized graphics (see QemuRunner): older
                // VMs have virtio-gpu or nothing, which the Edit window does not let change for them
                vm.videoDevice = QemuConstants.VGA_VIRTIO
                migrated = true
            }
            if migrated {
                vm.writeToPlist()
            }
            if vm.portMappings == nil {
                vm.portMappings = Utils.defaultPortMappings(os: vm.os)
            }
            return vm
        } catch {
            print(String(format: NSLocalizedString("VirtualMachine.infoPlistReadError", comment: ""), error.localizedDescription))
            return nil
        }
    }

    static func setupPaths(_ vm: VirtualMachine, _ plistFilePath: String) {
        vm.path = plistFilePath
        for drive in vm.drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME {
                drive.path = plistFilePath + "/" + drive.name + "." + MacMulatorConstants.DISK_EXTENSION
            } else if drive.mediaType == QemuConstants.MEDIATYPE_EFI || drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE || drive.mediaType == QemuConstants.MEDIATYPE_EFI_VARS || drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE_VARS {
                drive.path = plistFilePath + "/" + drive.name + "." + MacMulatorConstants.EFI_EXTENSION
            } else if drive.mediaType == QemuConstants.MEDIATYPE_OPENCORE {
                drive.path = plistFilePath + "/" + drive.name + "." + MacMulatorConstants.IMG_EXTENSION
            }
        }
        if let snapshots = vm.snapshots {
            for snapshot in snapshots {
                let snapshotFolderPath = plistFilePath + "/Snapshots/" + String(snapshot.timestamp)
                snapshot.memorySnapshotPath = snapshotFolderPath + "/" + MacMulatorConstants.SAVE_FILE_NAME
                snapshot.screenshotPath = snapshotFolderPath + "/" + MacMulatorConstants.SCREENSHOT_FILE_NAME
                snapshot.driveSnapshotPaths = snapshot.driveSnapshotPaths.map { drivePath in
                    snapshotFolderPath + "/" + URL(fileURLWithPath: drivePath).lastPathComponent
                }
            }
        }
    }

    func writeToPlist(_ plistFilePath: String) {
        do {
            let data = try PropertyListEncoder().encode(self)
            try data.write(to: URL(fileURLWithPath: plistFilePath))
            writeDriveMetadata()
        } catch {
            print(String(format: NSLocalizedString("VirtualMachine.infoPlistWriteError", comment: ""), error.localizedDescription))
        }
    }

    func writeToPlist() {
        do {
            let data = try PropertyListEncoder().encode(self)
            try data.write(to: URL(fileURLWithPath: path + "/" + MacMulatorConstants.INFO_PLIST))
            writeDriveMetadata()
        } catch {
            print(String(format: NSLocalizedString("VirtualMachine.infoPlistWriteError", comment: ""), error.localizedDescription))
        }
    }

    static func == (lhs: VirtualMachine, rhs: VirtualMachine) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    func assignNewIdForClone() {
        storedId = UUID().uuidString
    }

    func cleanup() {
        provisioningInformation?.cleanup()
    }

    private func notifySnapshotsChanged() {
        NotificationCenter.default.post(name: MacMulatorConstants.SNAPSHOTS_CHANGED_NOTIFICATION, object: self)
    }

    private func notifySharedFoldersChanged() {
        NotificationCenter.default.post(name: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: self)
    }

    private func writeDriveMetadata() {
        for drive in drives where (drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME) && drive.path.hasPrefix(path + "/") {
            drive.writeMetadataToImage()
        }
    }
}
