//
//  VMImportExportHelper.swift
//  MacMulator
//
//  Created by Vale on 27/11/22.
//

import Foundation
import UniformTypeIdentifiers
import Virtualization

enum VMImportExportError: LocalizedError {
    case unsupportedUTMVM(name: String)
    case utmKernelBoot(name: String)
    case utmArchitectureUnsupported(name: String, architecture: String)
    case hostUnsupported(name: String)
    case linkedDrives
    case notParallelsVM(name: String)
    case parallelsDiskUnsupported(name: String)
    case parallelsDiskInvalid(name: String)
    case parallelsDiskOutside(name: String)
    case parallelsFirmwareUnknown(name: String)
    case parallelsMacUnsupported(name: String)
    case copyFailed(reason: String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedUTMVM(name):
            String(format: NSLocalizedString("VMImportExportError.unsupportedUTMVM", comment: ""), name)
        case let .utmKernelBoot(name):
            String(format: NSLocalizedString("VMImportExportError.utmKernelBoot", comment: ""), name)
        case let .utmArchitectureUnsupported(name, architecture):
            String(format: NSLocalizedString("VMImportExportError.utmArchitectureUnsupported", comment: ""), name, architecture)
        case let .hostUnsupported(name):
            String(format: NSLocalizedString("VMImportExportError.hostUnsupported", comment: ""), name)
        case .linkedDrives:
            NSLocalizedString("VMImportExportError.linkedDrives", comment: "")
        case let .notParallelsVM(name):
            String(format: NSLocalizedString("VMImportExportError.notParallelsVM", comment: ""), name)
        case let .parallelsDiskUnsupported(name):
            String(format: NSLocalizedString("VMImportExportError.parallelsDiskUnsupported", comment: ""), name)
        case let .parallelsDiskInvalid(name):
            String(format: NSLocalizedString("VMImportExportError.parallelsDiskInvalid", comment: ""), name)
        case let .parallelsDiskOutside(name):
            String(format: NSLocalizedString("VMImportExportError.parallelsDiskOutside", comment: ""), name)
        case let .parallelsFirmwareUnknown(name):
            String(format: NSLocalizedString("VMImportExportError.parallelsFirmwareUnknown", comment: ""), name)
        case let .parallelsMacUnsupported(name):
            String(format: NSLocalizedString("VMImportExportError.parallelsMacUnsupported", comment: ""), name)
        case let .copyFailed(reason):
            reason
        }
    }
}

@available(macOS 11.0, *)
class VMImportExportHelper {
    static let PARALLELS_EXTENSION = "macvm"
    static let PARALLELS_CONTENT_TYPE = UTType(importedAs: "com.parallels.vm.macvmpackage")
    static let PARALLELS_TEMPLATE = "parallels_template"
    static let PARALLELS_AUXILIARY_STORAGE_NAME = "aux.bin"
    static let PARALLELS_DISK_NAME = "disk0.img"
    static let PARALLELS_HARDWARE_MODEL_NAME = "machw.bin"
    static let PARALLELS_MACHINE_IDENTIFIER_NAME = "macid.bin"
    static let PARALLELS_VM_EXTENSION = "pvm"
    static let PARALLELS_VM_CONTENT_TYPE = UTType(importedAs: "com.parallels.vm.vmpackage")
    static let PARALLELS_DISK_NAME_PREFIX = "harddisk"
    static let UTM_EXTENSION = "utm"
    static let UTM_CONTENT_TYPE = UTType(importedAs: "com.utmapp.utm")
    static let UTM_CONFIG_NAME = "config.plist"
    static let UTM_DATA_FOLDER = "Data"
    static let UTM_AUXILIARY_STORAGE_NAME = "AuxiliaryStorage"
    static let UTM_EFI_VARIABLE_STORE_NAME = "efi_vars.fd"
    static let UTM_DISK_EXTENSION = "img"
    static let UTM_BACKEND_APPLE = "Apple"
    static let UTM_BACKEND_QEMU = "QEMU"
    static let UTM_CONFIGURATION_VERSION = 4
    static let UTM_OS_MACOS = "macOS"
    static let UTM_OS_LINUX = "Linux"
    static let UTM_ARCH_ARM64 = "aarch64"
    static let UTM_ARCH_X64 = "x86_64"
    static let UTM_NETWORK_SHARED = "Shared"
    static let UTM_NETWORK_NAT_NETWORK = "NATNetwork"
    static let UTM_NETWORK_HOST = "Host"
    static let UTM_NETWORK_BRIDGED = "Bridged"

    /// What the user has to confirm before the import of a Parallels VM
    struct ParallelsImportCheck {
        var externalDisks: [String] = []
        var losesTPMState = false
    }

    private static let MAX_DISK_SIZE: Int64 = 1 << 50

    static func exportVmToParallels(vm: VirtualMachine, destinationPath: String, operation: ImportExportOperation? = nil, progress: ((Double) -> Void)? = nil) throws {
        if vm.os == QemuConstants.OS_MAC, vm.type == MacMulatorConstants.APPLE_VM {
            try exportMacVmToParallels(vm: vm, destinationPath: destinationPath, operation: operation, progress: progress)
        } else {
            try exportVmToParallelsPackage(vm: vm, destinationPath: destinationPath, operation: operation, progress: progress)
        }
    }

    static func importVmFromParallels(sourcePath: String, into folderPath: String? = nil, qemuPath: String = QemuUtils.getQemuPath(), allowedExternalDisks: [String] = [], operation: ImportExportOperation? = nil, progress: ((Double) -> Void)? = nil) throws -> VirtualMachine {
        if (sourcePath as NSString).pathExtension.lowercased() == PARALLELS_VM_EXTENSION {
            try importVmFromParallelsPackage(sourcePath: sourcePath, into: folderPath, qemuPath: qemuPath, allowedExternalDisks: allowedExternalDisks, operation: operation, progress: progress)
        } else {
            try importMacVmFromParallels(sourcePath: sourcePath, into: folderPath, qemuPath: qemuPath, operation: operation, progress: progress)
        }
    }

    static func checkParallelsImport(sourcePath: String) -> ParallelsImportCheck {
        guard (sourcePath as NSString).pathExtension.lowercased() == PARALLELS_VM_EXTENSION,
              let data = FileManager.default.contents(atPath: sourcePath + "/" + ParallelsConfiguration.CONFIG_NAME),
              let configuration = try? ParallelsConfiguration(data: data)
        else {
            // The import itself reports what is wrong
            return ParallelsImportCheck()
        }
        let externalDisks = importableDisks(configuration).filter { $0.systemName.hasPrefix("/") }.compactMap { disk -> String? in
            guard let location = try? locate(disk.systemName, in: sourcePath), !location.isInside else { return nil }
            return location.path
        }
        // Any guest can keep keys in it, not only Windows
        return ParallelsImportCheck(externalDisks: externalDisks, losesTPMState: configuration.tpmType != ParallelsConfiguration.TPM_NONE)
    }

    static func losesTPMState(exportedToParallels vm: VirtualMachine) -> Bool {
        Utils.isQemuVirtualMachine(vm) && Utils.getTPMForSubType(vm.os, vm.subtype)
    }

    static func exportVmToUTM(vm: VirtualMachine, destinationPath: String) throws {
        guard !vm.hasLinkedDrives else {
            throw VMImportExportError.linkedDrives
        }
        let utmPath = destinationPath + "/" + vm.displayName + "." + UTM_EXTENSION
        try FileManager.default.createDirectory(atPath: utmPath, withIntermediateDirectories: false)
        do {
            let dataPath = utmPath + "/" + UTM_DATA_FOLDER
            try FileManager.default.createDirectory(atPath: dataPath, withIntermediateDirectories: false)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            let configuration: Data = if Utils.isQemuVirtualMachine(vm) {
                try encoder.encode(UTMQemuConfiguration(exporting: vm, dataPath: dataPath))
            } else {
                try encoder.encode(UTMConfiguration(exporting: vm, dataPath: dataPath))
            }
            try configuration.write(to: URL(fileURLWithPath: utmPath + "/" + UTM_CONFIG_NAME))
        } catch {
            try? FileManager.default.removeItem(atPath: utmPath)
            throw error
        }
    }

    static func importVmFromUTM(sourcePath: String, into folderPath: String? = nil) throws -> VirtualMachine {
        let bundleName = (sourcePath as NSString).lastPathComponent
        let data = try Data(contentsOf: URL(fileURLWithPath: sourcePath + "/" + UTM_CONFIG_NAME))
        let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard plist?[UTMConfiguration.CodingKeys.configurationVersion.rawValue] as? Int == UTM_CONFIGURATION_VERSION else {
            throw VMImportExportError.unsupportedUTMVM(name: bundleName)
        }
        switch plist?[UTMConfiguration.CodingKeys.backend.rawValue] as? String {
        case UTM_BACKEND_APPLE:
            guard let configuration = try? PropertyListDecoder().decode(UTMConfiguration.self, from: data) else {
                throw VMImportExportError.unsupportedUTMVM(name: bundleName)
            }
            return try importAppleVmFromUTM(configuration, sourcePath: sourcePath, into: folderPath)
        case UTM_BACKEND_QEMU:
            guard let configuration = try? PropertyListDecoder().decode(UTMQemuConfiguration.self, from: data) else {
                throw VMImportExportError.unsupportedUTMVM(name: bundleName)
            }
            return try importQemuVmFromUTM(configuration, sourcePath: sourcePath, into: folderPath)
        default:
            throw VMImportExportError.unsupportedUTMVM(name: bundleName)
        }
    }

    private static func importAppleVmFromUTM(_ configuration: UTMConfiguration, sourcePath: String, into folderPath: String?) throws -> VirtualMachine {
        let bundleName = (sourcePath as NSString).lastPathComponent
        let vmName = (bundleName as NSString).deletingPathExtension
        let boot = configuration.system.boot

        let isMacOS = boot.operatingSystem == UTM_OS_MACOS
        guard isMacOS || boot.operatingSystem == UTM_OS_LINUX else {
            throw VMImportExportError.unsupportedUTMVM(name: bundleName)
        }
        guard isMacOS || boot.hasUefiBoot == true else {
            throw VMImportExportError.utmKernelBoot(name: bundleName)
        }

        let os = isMacOS ? QemuConstants.OS_MAC : QemuConstants.OS_LINUX
        // UTM does not record the macOS version, so the VM gets the latest one, as from Parallels
        let subtype = isMacOS ? QemuConstants.SUB_MAC_LATEST : QemuConstants.SUB_LINUX_GENERIC
        let architecture = configuration.system.architecture == UTM_ARCH_X64 ? QemuConstants.ARCH_X64 : QemuConstants.ARCH_ARM64
        let vmType = VMCreatorFactory().getVMType(os: os, subtype: subtype, architecture: architecture)
        guard vmType == MacMulatorConstants.APPLE_VM else {
            throw VMImportExportError.hostUnsupported(name: bundleName)
        }

        let path = folderPath.map { $0 + "/" + vmName + "." + MacMulatorConstants.VM_EXTENSION } ?? Utils.computeVMPath(vmName: vmName)
        let description = configuration.information.notes ?? "Automatically imported from UTM VM"
        let memory = configuration.system.memorySize > 0 ? configuration.system.memorySize : Utils.getDefaultMemoryForSubType(os, subtype)
        // In UTM 0 CPUs means as many as the performance cores of the host
        let cpus = configuration.system.cpuCount > 0 ? configuration.system.cpuCount : Utils.getCpusForSubType(os, subtype)
        let display = configuration.displays?.first
        let displayResolution = display.map { String($0.widthInPixels) + "x" + String($0.heightInPixels) + "x32" } ?? QemuConstants.RES_1280_768
        let network = configuration.networks?.first
        let enable3DAcceleration = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath())?.virGLSupported ?? false
        let enableSpiceDisplay = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath())?.spiceSupported ?? false

        let vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: configuration.information.name, description: description, memory: Int32(memory), cpus: cpus, displayResolution: displayResolution, displayOrigin: QemuConstants.ORIGIN, networkDevice: Utils.getNetworkForSubType(os, subtype, vmType), physicalBridgeNetworkDevice: nil, videoDevice: Utils.getVideoForSubType(os, subtype), qemuDisplay: Utils.getDisplayForSubType(os, subtype), enable3DAcceleration: enable3DAcceleration, enableSpiceDisplay: enableSpiceDisplay, hvf: Utils.getAccelForSubType(os, subtype), macAddress: network?.macAddress ?? VZMACAddress.randomLocallyAdministered().string, type: vmType, bootMode: Utils.getBootModeForSubType(os, subtype))
        vm.displayResolution = Utils.allowedResolution(for: vm)
        if let network {
            if network.mode == UTM_NETWORK_BRIDGED {
                vm.networkDevice = QemuConstants.ATTACHMENT_BRIDGED
                vm.physicalBridgeNetworkDevice = network.bridgeInterface
            } else if network.mode == UTM_NETWORK_NAT_NETWORK || network.mode == UTM_NETWORK_HOST, Utils.isVmnetSupported(vm) {
                // In Apple VMs "Shared" is the NAT of Virtualization, while the vmnet networks are "NATNetwork" and "Host"
                vm.networkDevice = QemuConstants.ATTACHMENT_VMNET
                vm.vmnetNetworkId = network.mode == UTM_NETWORK_HOST ? VmnetNetwork.HOST_ONLY_ID : VmnetNetwork.SHARED_ID
            }
        } else {
            vm.networkEnabled = false
        }
        if !isMacOS, let hasRosetta = configuration.virtualization?.hasRosetta {
            vm.rosettaEnabled = hasRosetta
        }

        try Utils.createDocumentPackage(vm.path)
        do {
            let dataPath = sourcePath + "/" + UTM_DATA_FOLDER
            try importUTMPlatformFiles(configuration, from: dataPath, into: vm, bundleName: bundleName)
            try importUTMDrives(configuration, from: dataPath, into: vm)
        } catch {
            try? Utils.removeDocumentPackage(vm.path)
            throw error
        }

        vm.writeToPlist()
        updateAsifDriveSizes(vm)
        return vm
    }

    /// Bundles are made next to their destination and moved there once complete: an operation that is interrupted, even by
    /// the end of MacMulator, never leaves half a VM that looks like a good one, or that is in the way of the next attempt
    private static func makeBundle(at path: String, operation: ImportExportOperation?, _ make: (String) throws -> Void) throws {
        guard !FileManager.default.fileExists(atPath: path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: path])
        }
        let folder = (path as NSString).deletingLastPathComponent
        let stagingPath = folder + "/." + (path as NSString).lastPathComponent + ".partial"
        // Left by an operation that could not clean up after itself
        try? FileManager.default.removeItem(atPath: stagingPath)
        do {
            try operation?.checkCancelled()
            try make(stagingPath)
            try operation?.checkCancelled()
            try FileManager.default.moveItem(atPath: stagingPath, toPath: path)
        } catch {
            try? FileManager.default.removeItem(atPath: stagingPath)
            throw error
        }
    }

    private static func makePackage(of vm: VirtualMachine, operation: ImportExportOperation?, _ make: () throws -> Void) throws {
        let path = vm.path
        try makeBundle(at: path, operation: operation) { stagingPath in
            try Utils.createDocumentPackage(stagingPath)
            vm.path = stagingPath
            try make()
            vm.writeToPlist()
        }
        VirtualMachine.setupPaths(vm, path)
        vm.writeToPlist()
    }

    /// The real path of a file that a bundle refers to, with its links resolved, and whether it is inside the bundle.
    /// Bundles come from anywhere: without this check, one could bring any file of the user into the disk of its guest
    private static func locate(_ name: String, in folderPath: String) throws -> (path: String, isInside: Bool) {
        let folder = try realPath(folderPath)
        let path = try realPath(name.hasPrefix("/") ? name : folder + "/" + name)
        return (path, path.hasPrefix(folder + "/"))
    }

    private static func realPath(_ path: String) throws -> String {
        guard let resolved = realpath(path, nil) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: path])
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func locateInside(_ name: String, in folderPath: String) throws -> String {
        let location = try locate(name, in: folderPath)
        guard location.isInside else {
            throw VMImportExportError.parallelsDiskOutside(name: name)
        }
        return location.path
    }

    private static func copyDisk(_ sourcePath: String, to destinationPath: String, operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws {
        let result = DiskImageConversionHelper(operation: operation).copy(sourcePath, to: destinationPath, progress: progress)
        try operation?.checkCancelled()
        guard result.0 == 0 else {
            throw VMImportExportError.copyFailed(reason: result.1 ?? (sourcePath as NSString).lastPathComponent)
        }
    }

    private static func exportMacVmToParallels(vm: VirtualMachine, destinationPath: String, operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws {
        try makeBundle(at: destinationPath + "/" + vm.displayName + "." + PARALLELS_EXTENSION, operation: operation) { bundlePath in
            try FileManager.default.copyItem(atPath: Bundle.main.path(forResource: PARALLELS_TEMPLATE, ofType: nil)!, toPath: bundlePath)
            try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0", toPath: bundlePath + "/" + PARALLELS_AUXILIARY_STORAGE_NAME)
            try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0", toPath: bundlePath + "/" + PARALLELS_HARDWARE_MODEL_NAME)
            try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0", toPath: bundlePath + "/" + PARALLELS_MACHINE_IDENTIFIER_NAME)
            try copyDisk(vm.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION, to: bundlePath + "/" + PARALLELS_DISK_NAME, operation: operation, progress: progress)
        }
    }

    private static func importMacVmFromParallels(sourcePath: String, into folderPath: String?, qemuPath: String, operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws -> VirtualMachine {
        let vmName = NSURL(fileURLWithPath: sourcePath)
            .lastPathComponent!
            .replacingOccurrences(of: "." + VMImportExportHelper.PARALLELS_EXTENSION, with: "")

        let os = QemuConstants.OS_MAC
        let subtype = QemuConstants.SUB_MAC_LATEST
        let architecture = QemuConstants.ARCH_ARM64
        let vmType = VMCreatorFactory().getVMType(os: os, subtype: subtype, architecture: architecture)
        let path = folderPath.map { $0 + "/" + vmName + "." + MacMulatorConstants.VM_EXTENSION } ?? Utils.computeVMPath(vmName: vmName)
        let displayName = vmName
        let description = "Automatically imported from Parallels VM"
        let memory = Utils.getDefaultMemoryForSubType(os, subtype)
        let cpus = Utils.getCpusForSubType(os, subtype)
        let displayResolution = QemuConstants.RES_1280_768
        let displayOrigin = QemuConstants.ORIGIN
        let networkDevice = Utils.getNetworkForSubType(os, subtype, vmType)
        let videoDevice = Utils.getVideoForSubType(os, subtype)
        let qemuDisplay = Utils.getDisplayForSubType(os, subtype)
        let enable3DAcceleration = QemuCapabilities.getInstance(forQemuPath: qemuPath)?.virGLSupported ?? false
        let enableSpiceDisplay = QemuCapabilities.getInstance(forQemuPath: qemuPath)?.spiceSupported ?? false
        let hvf = Utils.getAccelForSubType(os, subtype)
        let bootMode = Utils.getBootModeForSubType(os, subtype)

        let vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: displayName, description: description, memory: Int32(memory), cpus: cpus, displayResolution: displayResolution, displayOrigin: displayOrigin, networkDevice: networkDevice, physicalBridgeNetworkDevice: nil, videoDevice: videoDevice, qemuDisplay: qemuDisplay, enable3DAcceleration: enable3DAcceleration, enableSpiceDisplay: enableSpiceDisplay, hvf: hvf, macAddress: VZMACAddress.randomLocallyAdministered().string, type: vmType, bootMode: bootMode)
        vm.displayResolution = Utils.allowedResolution(for: vm)

        try makePackage(of: vm, operation: operation) {
            for (parallelsName, name) in [
                (PARALLELS_AUXILIARY_STORAGE_NAME, VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME),
                (PARALLELS_HARDWARE_MODEL_NAME, VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME),
                (PARALLELS_MACHINE_IDENTIFIER_NAME, VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME),
            ] {
                try FileManager.default.copyItem(atPath: locateInside(parallelsName, in: sourcePath), toPath: vm.path + "/" + name + "-0")
            }
            let name = QemuConstants.MEDIATYPE_DISK + "-0"
            let drivePath = vm.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION
            try copyDisk(locateInside(PARALLELS_DISK_NAME, in: sourcePath), to: drivePath, operation: operation, progress: progress)
            // The size of a RAW image is the one of its file. The VM is only complete with its disk, so it is not returned before
            let drive = VirtualDrive(path: drivePath, name: name, format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_DISK, size: gigabytes(fileSize(drivePath)))
            drive.setBlank(blank: false)
            vm.addVirtualDrive(drive)
        }
        return vm
    }

    private static func exportVmToParallelsPackage(vm: VirtualMachine, destinationPath: String, operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws {
        typealias Parallels = ParallelsConfiguration
        guard !vm.hasLinkedDrives else {
            throw VMImportExportError.linkedDrives
        }
        try makeBundle(at: destinationPath + "/" + vm.displayName + "." + PARALLELS_VM_EXTENSION, operation: operation) { pvmPath in
            try FileManager.default.createDirectory(atPath: pvmPath, withIntermediateDirectories: false)
            let disks = vm.drives.filter { $0.mediaType == QemuConstants.MEDIATYPE_DISK || $0.mediaType == QemuConstants.MEDIATYPE_NVME }
            // Parallels boots from the first disk
            let orderedDisks = disks.filter(\.isBootDrive) + disks.filter { !$0.isBootDrive }
            let sizes = orderedDisks.map { fileSize($0.path) }
            let qemuPath = QemuUtils.getQemuPath(for: vm)
            var hardDisks: [Parallels.HardDisk] = []
            for (index, drive) in orderedDisks.enumerated() {
                let diskName = PARALLELS_DISK_NAME_PREFIX + (index == 0 ? "" : String(index))
                let hddName = diskName + "." + Parallels.DISK_EXTENSION
                let hddPath = pvmPath + "/" + hddName
                try FileManager.default.createDirectory(atPath: hddPath, withIntermediateDirectories: false)
                let imageName = hddName + ".0." + Parallels.BASE_IMAGE_GUID + "." + Parallels.IMAGE_EXTENSION
                let imagePath = hddPath + "/" + imageName
                try convertImage(drive.path, from: detectFormatIfUnknown(drive, qemuPath: qemuPath), to: imagePath, format: QemuConstants.FORMAT_PARALLELS, qemuPath: qemuPath, operation: operation, progress: diskProgress(progress, sizes: sizes, index: index))
                let geometry = Parallels.imageGeometry(imagePath) ?? (sectors: fileSize(imagePath) / 512, blockSize: 2048)
                try Parallels.diskDescriptor(name: diskName, imageFileName: imageName, sectors: geometry.sectors, blockSize: geometry.blockSize)
                    .write(to: URL(fileURLWithPath: hddPath + "/" + Parallels.DISK_DESCRIPTOR_NAME))
                // Parallels keeps an empty file named as the disk in its folder
                guard FileManager.default.createFile(atPath: hddPath + "/" + hddName, contents: Data()) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: hddPath + "/" + hddName])
                }
                let interfaceType = Parallels.diskInterface(os: vm.os, mediaType: drive.mediaType)
                hardDisks.append(Parallels.HardDisk(systemName: hddName, interfaceType: interfaceType, sizeInMegabytes: Int(geometry.sectors / 2048)))
            }
            try Parallels(exporting: vm, hardDisks: hardDisks).xmlData().write(to: URL(fileURLWithPath: pvmPath + "/" + Parallels.CONFIG_NAME))
            try verifyParallelsPackage(pvmPath, diskCount: hardDisks.count)
        }
    }

    private static func verifyParallelsPackage(_ pvmPath: String, diskCount: Int) throws {
        let configuration = try ParallelsConfiguration(data: Data(contentsOf: URL(fileURLWithPath: pvmPath + "/" + ParallelsConfiguration.CONFIG_NAME)))
        guard configuration.hardDisks.count == diskCount else {
            throw ParallelsConfigurationError.invalidConfiguration
        }
        for disk in configuration.hardDisks {
            _ = try locateParallelsImage(of: disk, in: pvmPath, allowedExternalDisks: [])
            _ = try locateInside(disk.systemName, in: pvmPath + "/" + disk.systemName)
        }
    }

    private static func detectFormatIfUnknown(_ drive: VirtualDrive, qemuPath: String) throws -> String {
        // The images added with "Open image" have no known format: Qemu detects it too when it runs the VM
        guard drive.format == QemuConstants.FORMAT_UNKNOWN else {
            return drive.format
        }
        let semaphore = DispatchSemaphore(value: 0)
        var result: (details: DiskImageDetails?, errorMessage: String?) = (nil, nil)
        QemuDiskImageManager(qemuPath: qemuPath).getDiskImageDetails(drive.path, qemuPath: qemuPath, uponCompletion: { details, errorMessage in
            result = (details, errorMessage)
            semaphore.signal()
        })
        semaphore.wait()
        guard let details = result.details else {
            throw VMImportExportError.copyFailed(reason: result.errorMessage ?? (drive.path as NSString).lastPathComponent)
        }
        return details.format
    }

    private static func importVmFromParallelsPackage(sourcePath: String, into folderPath: String?, qemuPath: String, allowedExternalDisks: [String], operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws -> VirtualMachine {
        typealias Parallels = ParallelsConfiguration
        let bundleName = (sourcePath as NSString).lastPathComponent
        let vmName = (bundleName as NSString).deletingPathExtension
        guard let data = FileManager.default.contents(atPath: sourcePath + "/" + Parallels.CONFIG_NAME),
              let configuration = try? Parallels(data: data)
        else {
            throw VMImportExportError.notParallelsVM(name: bundleName)
        }

        // A .pvm macOS guest is an Intel one, which only the Enthusiast flavor runs, with OpenCore
        let isMac = configuration.osType == Parallels.OS_TYPE_MAC
        if isMac, !Utils.QEMU_MAC_GUESTS_SUPPORTED {
            throw VMImportExportError.parallelsMacUnsupported(name: bundleName)
        }
        // The VM may come from another Mac: a guest of the other architecture is emulated
        guard let firmwareArchitecture = configuration.architecture else {
            throw VMImportExportError.parallelsFirmwareUnknown(name: bundleName)
        }
        let guestArchitecture = isMac ? QemuConstants.ARCH_X64 : firmwareArchitecture
        let (os, subtype) = Parallels.guestOS(osType: configuration.osType, osNumber: configuration.osNumber, architecture: guestArchitecture)
        let architecture = Parallels.virtualMachineArchitecture(os: os, subtype: subtype, architecture: guestArchitecture)
        let isProfileOfGuest = Utils.getArchitectureForSubType(os, subtype) == architecture
        let vmType = MacMulatorConstants.QEMU_VM
        let path = folderPath.map { $0 + "/" + vmName + "." + MacMulatorConstants.VM_EXTENSION } ?? Utils.computeVMPath(vmName: vmName)
        let displayName = configuration.name.isEmpty ? vmName : configuration.name
        let description = configuration.description.isEmpty ? "Automatically imported from Parallels VM" : configuration.description
        let memory = configuration.memory > 0 ? configuration.memory : Utils.getDefaultMemoryForSubType(os, subtype)
        let cpus = configuration.cpus > 0 ? configuration.cpus : Utils.getCpusForSubType(os, subtype)
        let bootMode = if isMac {
            Utils.getBootModeForSubType(os, subtype)
        } else if architecture == QemuConstants.ARCH_X86 || !configuration.isEfiEnabled {
            QemuConstants.BOOT_BIOS
        } else if configuration.isSecureBootEnabled {
            QemuConstants.BOOT_UEFI_SECURE
        } else {
            QemuConstants.BOOT_UEFI
        }
        let network = configuration.networkAdapters.first(where: \.isEnabled)
        let networkDevice = network.flatMap { parallelsNetworkCard($0, os: os) } ?? defaultNetworkCard(os, subtype, architecture: architecture)
        // The profile is for the architecture of this Mac: BIOS guests need a VGA card, and ARM ones cannot have it
        let videoDevice = if isProfileOfGuest {
            Utils.getVideoForSubType(os, subtype)
        } else {
            architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.VGA_RAMFB : QemuConstants.VGA_VIRTIO
        }
        let capabilities = QemuCapabilities.getInstance(forQemuPath: qemuPath)
        let macAddress = network.flatMap { Parallels.macMulatorMACAddress($0.macAddress) } ?? VZMACAddress.randomLocallyAdministered().string

        let vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: displayName, description: description, memory: Int32(clamping: memory), cpus: cpus, displayResolution: QemuConstants.RES_1280_768, displayOrigin: QemuConstants.ORIGIN, networkDevice: networkDevice, physicalBridgeNetworkDevice: nil, videoDevice: videoDevice, qemuDisplay: Utils.getDisplayForSubType(os, subtype), enable3DAcceleration: capabilities?.virGLSupported ?? false, enableSpiceDisplay: capabilities?.spiceSupported ?? false, hvf: Utils.getAccelForSubType(os, subtype), macAddress: macAddress, type: vmType, bootMode: bootMode)
        vm.displayResolution = Utils.allowedResolution(for: vm)
        if let network {
            switch network.emulatedType {
            case Parallels.NETWORK_BRIDGED:
                vm.networkMode = QemuConstants.NETWORK_MODE_BRIDGED
                vm.physicalBridgeNetworkDevice = VZBridgedNetworkInterface.networkInterfaces.first { $0.localizedDisplayName == network.adapterName }?.identifier
            case Parallels.NETWORK_HOST_ONLY where Utils.isVmnetSupported(vm) && Utils.isQemuForwardedNetworkSupported(vm):
                vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
                vm.vmnetNetworkId = VmnetNetwork.HOST_ONLY_ID
            default:
                vm.networkMode = QemuConstants.NETWORK_MODE_USER
            }
        } else {
            vm.networkEnabled = false
        }

        try makePackage(of: vm, operation: operation) {
            try importParallelsDisks(configuration, from: sourcePath, into: vm, qemuPath: qemuPath, allowedExternalDisks: allowedExternalDisks, operation: operation, progress: progress)
            // An installed guest needs no drivers disc, and its boot index would make the firmware skip the disks without one
            QemuUtils.createAuxiliaryDriveFilesOnDisk(vm, withWindowsDrivers: false)
        }
        return vm
    }

    private static func defaultNetworkCard(_ os: String, _ subtype: String, architecture: String) -> String {
        // Windows on Intel has no virtio drivers until they are installed, and the profile of Windows 11 is for this Mac
        if os == QemuConstants.OS_WIN, Utils.getArchitectureForSubType(os, subtype) != architecture {
            return architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.NETWORK_VIRTIO_NET_PCI : QemuConstants.NETWORK_E1000
        }
        return Utils.getNetworkForSubType(os, subtype, MacMulatorConstants.QEMU_VM)
    }

    private static func importableDisks(_ configuration: ParallelsConfiguration) -> [ParallelsConfiguration.HardDisk] {
        configuration.disksInBootOrder.filter { $0.isImage && $0.isEnabled && !$0.systemName.isEmpty }
    }

    private static func locateParallelsImage(of disk: ParallelsConfiguration.HardDisk, in pvmPath: String, allowedExternalDisks: [String]) throws -> (path: String, image: ParallelsConfiguration.DiskImage) {
        let (hddPath, isInside) = try locate(disk.systemName, in: pvmPath)
        let name = (hddPath as NSString).lastPathComponent
        guard isInside || (disk.systemName.hasPrefix("/") && allowedExternalDisks.contains(hddPath)) else {
            throw VMImportExportError.parallelsDiskOutside(name: disk.systemName)
        }
        guard let descriptor = FileManager.default.contents(atPath: hddPath + "/" + ParallelsConfiguration.DISK_DESCRIPTOR_NAME) else {
            throw VMImportExportError.parallelsDiskInvalid(name: name)
        }
        let supportedImage: ParallelsConfiguration.DiskImage?
        do {
            supportedImage = try ParallelsConfiguration.diskImage(descriptor: descriptor)
        } catch {
            throw VMImportExportError.parallelsDiskInvalid(name: name)
        }
        guard let image = supportedImage else {
            throw VMImportExportError.parallelsDiskUnsupported(name: name)
        }
        return try (locateInside(image.fileName, in: hddPath), image)
    }

    private static func importParallelsDisks(_ configuration: ParallelsConfiguration, from sourcePath: String, into vm: VirtualMachine, qemuPath: String, allowedExternalDisks: [String], operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws {
        // Every disk is checked before the first, maybe long, conversion
        let disks = try importableDisks(configuration).map { disk in
            let (path, image) = try locateParallelsImage(of: disk, in: sourcePath, allowedExternalDisks: allowedExternalDisks)
            let configuredSize = disk.sizeInMegabytes.multipliedReportingOverflow(by: 1024 * 1024)
            let size = image.size ?? (configuredSize.overflow ? 0 : Int64(configuredSize.partialValue))
            guard size > 0, size <= MAX_DISK_SIZE else {
                throw VMImportExportError.parallelsDiskInvalid(name: (disk.systemName as NSString).lastPathComponent)
            }
            return (disk: disk, path: path, size: size, isCompressed: image.isCompressed)
        }
        let fileSizes = disks.map { fileSize($0.path) }
        for (index, source) in disks.enumerated() {
            let mediaType = ParallelsConfiguration.importedMediaType(os: vm.os, subtype: vm.subtype, interfaceType: source.disk.interfaceType)
            let name = mediaType + "-" + String(index)
            let drivePath = vm.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION
            let imageFormat = source.isCompressed ? QemuConstants.FORMAT_PARALLELS : QemuConstants.FORMAT_RAW
            try convertImage(source.path, from: imageFormat, to: drivePath, format: QemuConstants.FORMAT_QCOW2, qemuPath: qemuPath, operation: operation, progress: diskProgress(progress, sizes: fileSizes, index: index))
            let size = qcow2VirtualSize(drivePath) ?? source.size
            // A smaller image is a truncated one. The declared size may be rounded up to a block, of 1 MB
            guard size > 0, size <= MAX_DISK_SIZE, size >= source.size - 1024 * 1024 else {
                throw VMImportExportError.parallelsDiskInvalid(name: (source.disk.systemName as NSString).lastPathComponent)
            }
            let drive = VirtualDrive(path: drivePath, name: name, format: QemuConstants.FORMAT_QCOW2, mediaType: mediaType, size: gigabytes(size))
            drive.setBlank(blank: false)
            // Intel macOS guests boot from OpenCore, not from their disk
            drive.isBootDrive = index == 0 && vm.os != QemuConstants.OS_MAC
            vm.addVirtualDrive(drive)
        }
    }

    private static func parallelsNetworkCard(_ adapter: ParallelsConfiguration.NetworkAdapter, os: String) -> String? {
        // macOS only has drivers for the card of its profile
        guard os != QemuConstants.OS_MAC else {
            return nil
        }
        return switch adapter.adapterType {
        case ParallelsConfiguration.ADAPTER_RTL8139:
            QemuConstants.NETWORK_RTL8139
        case ParallelsConfiguration.ADAPTER_E1000:
            QemuConstants.NETWORK_E1000
        // The virtio drivers of Parallels Tools are not those of QEMU: Windows gets the card of its profile
        case ParallelsConfiguration.ADAPTER_VIRTIO where os != QemuConstants.OS_WIN:
            QemuConstants.NETWORK_VIRTIO_NET_PCI
        default:
            nil
        }
    }

    private static func convertImage(_ sourcePath: String, from sourceFormat: String, to destinationPath: String, format targetFormat: String, qemuPath: String, operation: ImportExportOperation?, progress: ((Double) -> Void)?) throws {
        try operation?.checkCancelled()
        let semaphore = DispatchSemaphore(value: 0)
        var result: (terminationCode: Int32, errorMessage: String?) = (-1, nil)
        DiskImageConversionHelper(qemuPath: qemuPath, operation: operation).convert(sourcePath, from: sourceFormat, to: destinationPath, format: targetFormat, progress: progress, uponCompletion: { terminationCode, errorMessage in
            result = (terminationCode, errorMessage)
            semaphore.signal()
        })
        semaphore.wait()
        try operation?.checkCancelled()
        guard result.terminationCode == 0 else {
            throw VMImportExportError.copyFailed(reason: result.errorMessage ?? (sourcePath as NSString).lastPathComponent)
        }
    }

    private static func diskProgress(_ progress: ((Double) -> Void)?, sizes: [Int64], index: Int) -> ((Double) -> Void)? {
        guard let progress else { return nil }
        // Each disk weighs as much as its image, so the overall percentage moves at a steady pace
        let total = Double(sizes.reduce(0, +))
        let done = Double(sizes.prefix(index).reduce(0, +))
        let size = Double(sizes[index])
        return { percentage in
            progress(total > 0 ? (done + size * percentage / 100) * 100 / total : percentage)
        }
    }

    private static func fileSize(_ path: String) -> Int64 {
        max((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0, 1)
    }

    private static func qcow2VirtualSize(_ path: String) -> Int64? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 32), header.count == 32, header.prefix(4) == Data([0x51, 0x46, 0x49, 0xFB]) else {
            return nil
        }
        return Int64(bitPattern: header.subdata(in: 24 ..< 32).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian })
    }

    private static func importQemuVmFromUTM(_ configuration: UTMQemuConfiguration, sourcePath: String, into folderPath: String?) throws -> VirtualMachine {
        typealias UTM = UTMQemuConfiguration
        let bundleName = (sourcePath as NSString).lastPathComponent
        let vmName = (bundleName as NSString).deletingPathExtension
        guard let architecture = UTM.macMulatorArchitecture(configuration.system.architecture) else {
            throw VMImportExportError.utmArchitectureUnsupported(name: bundleName, architecture: configuration.system.architecture)
        }
        guard !(configuration.drives ?? []).contains(where: { $0.imageType == UTM.IMAGE_TYPE_LINUX_KERNEL }) else {
            throw VMImportExportError.utmKernelBoot(name: bundleName)
        }

        let information = configuration.information
        var (os, subtype) = UTM.guestOS(icon: information.isIconCustom ? nil : information.icon, architecture: architecture)
        var additionalArguments = configuration.qemu.additionalArguments ?? []
        let isIntelMac = os == QemuConstants.OS_MAC && architecture == QemuConstants.ARCH_X64
        if isIntelMac {
            (subtype, additionalArguments) = UTM.intelMacGuest(arguments: additionalArguments, hvf: configuration.qemu.hasHypervisor)
        }
        let vmType = MacMulatorConstants.QEMU_VM
        let path = folderPath.map { $0 + "/" + vmName + "." + MacMulatorConstants.VM_EXTENSION } ?? Utils.computeVMPath(vmName: vmName)
        let description = information.notes ?? "Automatically imported from UTM VM"
        let memory = configuration.system.memorySize > 0 ? configuration.system.memorySize : Utils.getDefaultMemoryForSubType(os, subtype)
        let cpus = configuration.system.cpuCount > 0 ? configuration.system.cpuCount : Utils.getCpusForSubType(os, subtype)
        let display = configuration.displays?.first
        let network = configuration.networks?.first
        let capabilities = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath())
        var videoDevice = display.flatMap { UTM.macMulatorVideoDevice($0.hardware) } ?? Utils.getVideoForSubType(os, subtype)
        var enable3DAcceleration = display.map { UTM.isGLVideoDevice($0.hardware) } == true && capabilities?.virGLSupported == true
        if isIntelMac {
            // For Intel macOS guests 3D acceleration means paravirtualized graphics, and virtio-vga is the device without it
            videoDevice = QemuConstants.VGA_VIRTIO
            enable3DAcceleration = display?.hardware == QemuConstants.VGA_APPLE_GFX_PCI
        }
        let networkDevice = network.map(\.hardware).flatMap { QemuConstants.ALL_NETWORK_ADAPTERS.contains($0) ? $0 : nil } ?? Utils.getNetworkForSubType(os, subtype, vmType)
        let bootMode = !configuration.qemu.hasUefiBoot ? QemuConstants.BOOT_BIOS : configuration.isSecureBootUsed ? QemuConstants.BOOT_UEFI_SECURE : QemuConstants.BOOT_UEFI

        let vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: information.name, description: description, memory: Int32(memory), cpus: cpus, displayResolution: QemuConstants.RES_1280_768, displayOrigin: QemuConstants.ORIGIN, networkDevice: networkDevice, physicalBridgeNetworkDevice: nil, videoDevice: videoDevice, qemuDisplay: Utils.getDisplayForSubType(os, subtype), enable3DAcceleration: enable3DAcceleration, enableSpiceDisplay: capabilities?.spiceSupported ?? false, hvf: configuration.qemu.hasHypervisor, macAddress: network?.macAddress ?? VZMACAddress.randomLocallyAdministered().string, type: vmType, bootMode: bootMode)
        vm.displayResolution = Utils.allowedResolution(for: vm)
        if display == nil {
            vm.headless = true
        }
        if let network {
            let isVmnetNetwork = network.mode == UTM.NETWORK_SHARED || network.mode == UTM.NETWORK_HOST
            if network.mode == UTM.NETWORK_BRIDGED {
                vm.networkMode = QemuConstants.NETWORK_MODE_BRIDGED
                vm.physicalBridgeNetworkDevice = network.bridgeInterface
            } else if isVmnetNetwork, Utils.isVmnetSupported(vm), Utils.isQemuForwardedNetworkSupported(vm) {
                vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
                vm.vmnetNetworkId = if network.mode == UTM.NETWORK_SHARED {
                    VmnetNetwork.SHARED_ID
                } else if network.isIsolateFromHost == true {
                    VmnetNetwork.ISOLATED_ID
                } else {
                    VmnetNetwork.HOST_ONLY_ID
                }
            } else {
                // Without vmnet (before macOS 26, or on the ARM and m68k machines) NAT is the closest to the networks of UTM
                vm.networkMode = QemuConstants.NETWORK_MODE_USER
            }
            let portForwards = (network.portForward ?? []).filter { $0.networkProtocol == UTM.PROTOCOL_TCP }
            if network.mode == UTM.NETWORK_EMULATED, !portForwards.isEmpty {
                vm.portMappings = portForwards.map { PortMapping(name: "UTM " + String($0.guestPort), vmPort: Int32($0.guestPort), hostPort: Int32($0.hostPort)) }
            }
        } else {
            vm.networkEnabled = false
        }

        try Utils.createDocumentPackage(vm.path)
        do {
            let dataPath = sourcePath + "/" + UTM_DATA_FOLDER
            try importUTMQemuDrives(configuration, from: dataPath, into: vm)
            // An installed guest needs no drivers disc, and its boot index would make the firmware skip the disks without one
            QemuUtils.createAuxiliaryDriveFilesOnDisk(vm, withWindowsDrivers: false)
            try importUTMQemuEfiVariables(from: dataPath, into: vm)
            try importUTMQemuTPMState(from: dataPath, into: vm)
            if !additionalArguments.isEmpty {
                // MacMulator has no extra arguments: they go after its own command, which becomes the custom command of the VM
                vm.qemuCommand = QemuRunner(virtualMachine: vm).getQemuCommand() + " " + additionalArguments.map(Utils.shellQuote).joined(separator: " ")
            }
        } catch {
            try? Utils.removeDocumentPackage(vm.path)
            throw error
        }

        vm.writeToPlist()
        return vm
    }

    private static func importUTMQemuDrives(_ configuration: UTMQemuConfiguration, from dataPath: String, into vm: VirtualMachine) throws {
        typealias UTM = UTMQemuConfiguration
        var diskIndex = 0
        var cdIndex = 0
        // Removable drives have no image in the bundle: UTM only keeps a placeholder for them
        for utmDrive in configuration.drives ?? [] {
            guard let imageName = utmDrive.imageName else { continue }
            let sourcePath = dataPath + "/" + imageName
            if QemuUtils.requiresOpenCore(vm), UTM.isOpenCoreImage(sourcePath) {
                // MacMulator builds its own OpenCore image on every start
                continue
            }
            let drive: VirtualDrive
            if utmDrive.imageType == UTM.IMAGE_TYPE_DISK {
                let mediaType = utmDrive.interface == UTM.INTERFACE_NVME ? QemuConstants.MEDIATYPE_NVME : QemuConstants.MEDIATYPE_DISK
                let name = mediaType + "-" + String(diskIndex)
                diskIndex += 1
                let drivePath = vm.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION
                try copyUTMImage(sourcePath, to: drivePath)
                let virtualSize = UTM.qcow2VirtualSize(drivePath)
                let fileSize = (try? FileManager.default.attributesOfItem(atPath: drivePath)[.size] as? NSNumber)?.int64Value ?? 0
                drive = VirtualDrive(path: drivePath, name: name, format: virtualSize != nil ? QemuConstants.FORMAT_QCOW2 : QemuConstants.FORMAT_RAW, mediaType: mediaType, size: gigabytes(virtualSize ?? fileSize))
                drive.setBlank(blank: false)
            } else if utmDrive.imageType == UTM.IMAGE_TYPE_CD {
                let mediaType = vm.architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.MEDIATYPE_USB_CDROM : QemuConstants.MEDIATYPE_CDROM
                let name = mediaType + "-" + String(cdIndex)
                cdIndex += 1
                let drivePath = vm.path + "/" + name + "." + MacMulatorConstants.ISO_EXTENSION
                try copyUTMImage(sourcePath, to: drivePath)
                drive = VirtualDrive(path: drivePath, name: name, format: QemuConstants.FORMAT_RAW, mediaType: mediaType, size: 0)
            } else {
                continue
            }
            vm.addVirtualDrive(drive)
        }
    }

    private static func importUTMQemuEfiVariables(from dataPath: String, into vm: VirtualMachine) throws {
        let isSecureBoot = vm.bootMode == QemuConstants.BOOT_UEFI_SECURE
        guard vm.bootMode == QemuConstants.BOOT_UEFI || isSecureBoot else { return }
        if isSecureBoot {
            QemuUtils.populateUEFISecureConfig(virtualMachine: vm)
        } else {
            QemuUtils.populateUEFIConfig(virtualMachine: vm)
        }
        // Without the UTM variable store the firmware starts from its defaults, and boots from the fallback path of the disk
        // The boot order of UTM only works here with the entry of an installed system: without one, the firmware
        // replaces the entry of the disk with a new one after the EFI shell, which would start instead of the guest
        guard let variables = FileManager.default.contents(atPath: dataPath + "/" + UTM_EFI_VARIABLE_STORE_NAME),
              UTMQemuConfiguration.hasInstalledSystemBootEntry(variables)
        else {
            return
        }
        if vm.architecture == QemuConstants.ARCH_ARM64 {
            let name = isSecureBoot ? QemuConstants.MEDIATYPE_EFI_SECURE_VARS : QemuConstants.MEDIATYPE_EFI_VARS
            let url = URL(fileURLWithPath: vm.path + "/" + name + "-0." + MacMulatorConstants.EFI_EXTENSION)
            let currentSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
            if currentSize == variables.count {
                try variables.write(to: url)
            }
        } else if vm.architecture == QemuConstants.ARCH_X64 {
            let name = isSecureBoot ? QemuConstants.MEDIATYPE_EFI_SECURE : QemuConstants.MEDIATYPE_EFI
            let url = URL(fileURLWithPath: vm.path + "/" + name + "-0." + MacMulatorConstants.EFI_EXTENSION)
            guard var firmware = try? Data(contentsOf: url), let length = UTMQemuConfiguration.variableStoreLength(firmware), length == variables.count,
                  UTMQemuConfiguration.variableStoreLength(variables) == length
            else {
                return
            }
            firmware.replaceSubrange(0 ..< length, with: variables)
            try firmware.write(to: url)
        }
    }

    private static func importUTMQemuTPMState(from dataPath: String, into vm: VirtualMachine) throws {
        typealias UTM = UTMQemuConfiguration
        guard Utils.getTPMForSubType(vm.os, vm.subtype),
              let linearState = FileManager.default.contents(atPath: dataPath + "/" + UTM.TPM_DATA_NAME),
              let permanentState = UTM.permanentTPMState(linearState: linearState)
        else {
            return
        }
        let folder = vm.path + "/" + UTM.TPM_STATE_FOLDER
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try permanentState.write(to: URL(fileURLWithPath: folder + "/" + UTM.TPM_PERMANENT_STATE_NAME))
    }

    private static func copyUTMImage(_ sourcePath: String, to destinationPath: String) throws {
        let (terminationCode, errorMessage) = DiskImageConversionHelper().copy(sourcePath, to: destinationPath, progress: nil)
        guard terminationCode == 0 else {
            throw VMImportExportError.copyFailed(reason: errorMessage ?? (sourcePath as NSString).lastPathComponent)
        }
    }

    private static func importUTMPlatformFiles(_ configuration: UTMConfiguration, from dataPath: String, into vm: VirtualMachine, bundleName: String) throws {
        let machineIdentifierURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0")
        if vm.os == QemuConstants.OS_MAC {
            guard let macPlatform = configuration.system.macPlatform else {
                throw VMImportExportError.unsupportedUTMVM(name: bundleName)
            }
            try FileManager.default.copyItem(atPath: dataPath + "/" + (macPlatform.auxiliaryStoragePath ?? UTM_AUXILIARY_STORAGE_NAME), toPath: vm.path + "/" + VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0")
            try macPlatform.hardwareModel.write(to: URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0"))
            try macPlatform.machineIdentifier.write(to: machineIdentifierURL)
        } else {
            try FileManager.default.copyItem(atPath: dataPath + "/" + (configuration.system.boot.efiVariableStoragePath ?? UTM_EFI_VARIABLE_STORE_NAME), toPath: vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0")
            if let machineIdentifier = configuration.system.genericPlatform?.machineIdentifier {
                try machineIdentifier.write(to: machineIdentifierURL)
            } else if #available(macOS 13.0, *) {
                try VZGenericMachineIdentifier().dataRepresentation.write(to: machineIdentifierURL)
            } else {
                throw VMImportExportError.hostUnsupported(name: bundleName)
            }
        }
    }

    private static func importUTMDrives(_ configuration: UTMConfiguration, from dataPath: String, into vm: VirtualMachine) throws {
        // Removable drives have no image in the bundle: UTM only keeps a placeholder for them
        let imageNames = (configuration.drives ?? []).compactMap(\.imageName)
        for (index, imageName) in imageNames.enumerated() {
            let name = QemuConstants.MEDIATYPE_DISK + "-" + String(index)
            let drivePath = vm.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION
            let (terminationCode, errorMessage) = DiskImageConversionHelper().copy(dataPath + "/" + imageName, to: drivePath, progress: nil)
            guard terminationCode == 0 else {
                throw VMImportExportError.copyFailed(reason: errorMessage ?? imageName)
            }
            let isAsif = VirtualizationFrameworkDiskImageManager().isAsifImage(drivePath)
            // The size of an ASIF image is not its file size: it is read afterwards
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: drivePath)[.size] as? NSNumber)?.int64Value ?? 0
            let drive = VirtualDrive(path: drivePath, name: name, format: isAsif ? QemuConstants.FORMAT_ASIF : QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_DISK, size: isAsif ? 0 : gigabytes(fileSize))
            drive.setBlank(blank: false)
            vm.addVirtualDrive(drive)
        }
    }

    private static func updateAsifDriveSizes(_ vm: VirtualMachine) {
        for drive in vm.drives where drive.format == QemuConstants.FORMAT_ASIF {
            VirtualizationFrameworkDiskImageManager().getDiskImageDetails(drive.path, qemuPath: QemuUtils.getQemuPath(for: vm), uponCompletion: { details, _ in
                guard let details else { return }
                DispatchQueue.main.async {
                    drive.size = gigabytes(details.virtualSize)
                    vm.writeToPlist()
                }
            })
        }
    }

    private static func gigabytes(_ bytes: Int64) -> Int32 {
        Int32((Double(bytes) / (1024.0 * 1024.0 * 1024.0)).rounded(.up))
    }
}

struct UTMConfiguration: Codable {
    struct Information: Codable {
        var name: String
        var isIconCustom: Bool
        var icon: String?
        var notes: String?
        var uuid: String

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case isIconCustom = "IconCustom"
            case icon = "Icon"
            case notes = "Notes"
            case uuid = "UUID"
        }
    }

    struct System: Codable {
        var architecture: String
        var cpuCount: Int
        var memorySize: Int
        var boot: Boot
        var macPlatform: MacPlatform?
        var genericPlatform: GenericPlatform?

        enum CodingKeys: String, CodingKey {
            case architecture = "Architecture"
            case cpuCount = "CPUCount"
            case memorySize = "MemorySize"
            case boot = "Boot"
            case macPlatform = "MacPlatform"
            case genericPlatform = "GenericPlatform"
        }
    }

    struct Boot: Codable {
        var operatingSystem: String
        var hasUefiBoot: Bool?
        var hasSecureBoot: Bool?
        var linuxKernelPath: String?
        var efiVariableStoragePath: String?

        enum CodingKeys: String, CodingKey {
            case operatingSystem = "OperatingSystem"
            case hasUefiBoot = "UEFIBoot"
            case hasSecureBoot = "SecureBoot"
            case linuxKernelPath = "LinuxKernelPath"
            case efiVariableStoragePath = "EfiVariableStoragePath"
        }
    }

    struct MacPlatform: Codable {
        var hardwareModel: Data
        var machineIdentifier: Data
        var auxiliaryStoragePath: String?

        enum CodingKeys: String, CodingKey {
            case hardwareModel = "HardwareModel"
            case machineIdentifier = "MachineIdentifier"
            case auxiliaryStoragePath = "AuxiliaryStoragePath"
        }
    }

    struct GenericPlatform: Codable {
        var machineIdentifier: Data?
    }

    struct Virtualization: Codable {
        var hasAudio: Bool
        var hasAudioInput: Bool
        var hasBalloon: Bool
        var hasEntropy: Bool
        var keyboard: String
        var pointer: String
        var hasRosetta: Bool?
        var hasClipboardSharing: Bool

        enum CodingKeys: String, CodingKey {
            case hasAudio = "Audio"
            case hasAudioInput = "AudioInput"
            case hasBalloon = "Balloon"
            case hasEntropy = "Entropy"
            case keyboard = "Keyboard"
            case pointer = "Pointer"
            case hasRosetta = "Rosetta"
            case hasClipboardSharing = "ClipboardSharing"
        }
    }

    struct Display: Codable {
        var widthInPixels: Int
        var heightInPixels: Int
        var pixelsPerInch: Int
        var isDynamicResolution: Bool?

        enum CodingKeys: String, CodingKey {
            case widthInPixels = "WidthPixels"
            case heightInPixels = "HeightPixels"
            case pixelsPerInch = "PixelsPerInch"
            case isDynamicResolution = "DynamicResolution"
        }
    }

    struct Drive: Codable {
        var imageName: String?
        var isReadOnly: Bool?
        var isNvme: Bool?
        var identifier: String

        enum CodingKeys: String, CodingKey {
            case imageName = "ImageName"
            case isReadOnly = "ReadOnly"
            case isNvme = "Nvme"
            case identifier = "Identifier"
        }
    }

    struct Network: Codable {
        var mode: String
        var macAddress: String
        var bridgeInterface: String?

        enum CodingKeys: String, CodingKey {
            case mode = "Mode"
            case macAddress = "MacAddress"
            case bridgeInterface = "BridgeInterface"
        }
    }

    struct Serial: Codable {
        var mode: String

        enum CodingKeys: String, CodingKey {
            case mode = "Mode"
        }
    }

    var information: Information
    var system: System
    var virtualization: Virtualization?
    var displays: [Display]?
    var drives: [Drive]?
    var networks: [Network]?
    var serials: [Serial]?
    var backend: String
    var configurationVersion: Int

    enum CodingKeys: String, CodingKey {
        case information = "Information"
        case system = "System"
        case virtualization = "Virtualization"
        case displays = "Display"
        case drives = "Drive"
        case networks = "Network"
        case serials = "Serial"
        case backend = "Backend"
        case configurationVersion = "ConfigurationVersion"
    }
}

extension UTMConfiguration.Virtualization {
    init(from decoder: Decoder) throws {
        // Keyboard and pointer were booleans in older UTM versions: they are not imported, so they never fail the import
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hasAudio = (try? values.decode(Bool.self, forKey: .hasAudio)) ?? false
        hasAudioInput = (try? values.decode(Bool.self, forKey: .hasAudioInput)) ?? hasAudio
        hasBalloon = (try? values.decode(Bool.self, forKey: .hasBalloon)) ?? true
        hasEntropy = (try? values.decode(Bool.self, forKey: .hasEntropy)) ?? true
        keyboard = (try? values.decode(String.self, forKey: .keyboard)) ?? ""
        pointer = (try? values.decode(String.self, forKey: .pointer)) ?? ""
        hasRosetta = try? values.decode(Bool.self, forKey: .hasRosetta)
        hasClipboardSharing = (try? values.decode(Bool.self, forKey: .hasClipboardSharing)) ?? false
    }
}

@available(macOS 11.0, *)
extension UTMConfiguration {
    init(exporting vm: VirtualMachine, dataPath: String) throws {
        typealias Helper = VMImportExportHelper
        let isMacOS = vm.os == QemuConstants.OS_MAC
        let fileManager = FileManager.default
        let machineIdentifierURL = URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0")

        var macPlatform: MacPlatform?
        var genericPlatform: GenericPlatform?
        if isMacOS {
            try fileManager.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0", toPath: dataPath + "/" + Helper.UTM_AUXILIARY_STORAGE_NAME)
            macPlatform = try MacPlatform(
                hardwareModel: Data(contentsOf: URL(fileURLWithPath: vm.path + "/" + VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0")),
                machineIdentifier: Data(contentsOf: machineIdentifierURL),
                auxiliaryStoragePath: Helper.UTM_AUXILIARY_STORAGE_NAME
            )
        } else {
            try fileManager.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0", toPath: dataPath + "/" + Helper.UTM_EFI_VARIABLE_STORE_NAME)
            genericPlatform = try GenericPlatform(machineIdentifier: Data(contentsOf: machineIdentifierURL))
        }

        var drives: [Drive] = []
        for drive in vm.drives where drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME {
            let identifier = UUID().uuidString
            let imageName = identifier + "." + Helper.UTM_DISK_EXTENSION
            let (terminationCode, errorMessage) = DiskImageConversionHelper().copy(drive.path, to: dataPath + "/" + imageName, progress: nil)
            guard terminationCode == 0 else {
                throw VMImportExportError.copyFailed(reason: errorMessage ?? drive.path)
            }
            drives.append(Drive(imageName: imageName, isReadOnly: false, isNvme: false, identifier: identifier))
        }

        var networks: [Network] = []
        if vm.isNetworkEnabled {
            let isBridged = vm.networkDevice == QemuConstants.ATTACHMENT_BRIDGED
            let mode = switch vm.networkDevice {
            case QemuConstants.ATTACHMENT_BRIDGED: Helper.UTM_NETWORK_BRIDGED
            case QemuConstants.ATTACHMENT_VMNET: VmnetNetwork.effectiveNetwork(withId: vm.vmnetNetworkId)?.mode == .shared ? Helper.UTM_NETWORK_NAT_NETWORK : Helper.UTM_NETWORK_HOST
            default: Helper.UTM_NETWORK_SHARED
            }
            networks.append(Network(
                mode: mode,
                macAddress: vm.macAddress ?? VZMACAddress.randomLocallyAdministered().string,
                bridgeInterface: isBridged ? vm.physicalBridgeNetworkDevice : nil
            ))
        }

        let resolution = Utils.parseDimensions(vm.displayResolution) ?? (width: 1920, height: 1200)
        self.init(
            information: Information(name: vm.displayName, isIconCustom: false, icon: isMacOS ? "mac" : "linux", notes: vm.description.isEmpty ? nil : vm.description, uuid: UUID().uuidString),
            system: System(
                architecture: vm.architecture == QemuConstants.ARCH_X64 ? Helper.UTM_ARCH_X64 : Helper.UTM_ARCH_ARM64,
                cpuCount: vm.cpus,
                memorySize: Int(vm.memory),
                boot: Boot(operatingSystem: isMacOS ? Helper.UTM_OS_MACOS : Helper.UTM_OS_LINUX, hasUefiBoot: !isMacOS, hasSecureBoot: false, linuxKernelPath: nil, efiVariableStoragePath: isMacOS ? nil : Helper.UTM_EFI_VARIABLE_STORE_NAME),
                macPlatform: macPlatform,
                genericPlatform: genericPlatform
            ),
            virtualization: Virtualization(
                hasAudio: true,
                hasAudioInput: true,
                hasBalloon: true,
                hasEntropy: true,
                keyboard: Utils.isMacKeyboardSupported(vm) ? "Mac" : "Generic",
                pointer: Utils.isTrackpadSupported(vm) ? "Trackpad" : "Mouse",
                hasRosetta: isMacOS ? nil : vm.isRosettaEnabled,
                hasClipboardSharing: true
            ),
            displays: [Display(widthInPixels: resolution.width, heightInPixels: resolution.height, pixelsPerInch: 80, isDynamicResolution: true)],
            drives: drives,
            networks: networks,
            serials: [],
            backend: Helper.UTM_BACKEND_APPLE,
            configurationVersion: Helper.UTM_CONFIGURATION_VERSION
        )
    }
}
