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

    static func exportVmToParallels(vm: VirtualMachine, destinationPath: String) throws {
        let parallelsVMPath = destinationPath + "/" + vm.displayName + "." + PARALLELS_EXTENSION
        try FileManager.default.copyItem(atPath: Bundle.main.path(forResource: PARALLELS_TEMPLATE, ofType: nil)!, toPath: parallelsVMPath)
        try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0", toPath: parallelsVMPath + "/" + PARALLELS_AUXILIARY_STORAGE_NAME)
        try FileManager.default.copyItem(atPath: vm.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION, toPath: parallelsVMPath + "/" + PARALLELS_DISK_NAME)
        try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0", toPath: parallelsVMPath + "/" + PARALLELS_HARDWARE_MODEL_NAME)
        try FileManager.default.copyItem(atPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0", toPath: parallelsVMPath + "/" + PARALLELS_MACHINE_IDENTIFIER_NAME)
    }

    static func importVmFromParallels(sourcePath: String, into folderPath: String? = nil) throws -> VirtualMachine {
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
        let enable3DAcceleration = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath())?.virGLSupported ?? false
        let enableSpiceDisplay = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath())?.spiceSupported ?? false
        let hvf = Utils.getAccelForSubType(os, subtype)
        let bootMode = Utils.getBootModeForSubType(os, subtype)

        let vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: displayName, description: description, memory: Int32(memory), cpus: cpus, displayResolution: displayResolution, displayOrigin: displayOrigin, networkDevice: networkDevice, physicalBridgeNetworkDevice: nil, videoDevice: videoDevice, qemuDisplay: qemuDisplay, enable3DAcceleration: enable3DAcceleration, enableSpiceDisplay: enableSpiceDisplay, hvf: hvf, macAddress: VZMACAddress.randomLocallyAdministered().string, type: vmType, bootMode: bootMode)
        vm.displayResolution = Utils.allowedResolution(for: vm)

        try Utils.createDocumentPackage(vm.path)

        do {
            try FileManager.default.copyItem(atPath: sourcePath + "/" + PARALLELS_AUXILIARY_STORAGE_NAME, toPath: vm.path + "/" + VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0")
            try FileManager.default.copyItem(atPath: sourcePath + "/" + PARALLELS_DISK_NAME, toPath: vm.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION)
            try FileManager.default.copyItem(atPath: sourcePath + "/" + PARALLELS_HARDWARE_MODEL_NAME, toPath: vm.path + "/" + VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0")
            try FileManager.default.copyItem(atPath: sourcePath + "/" + PARALLELS_MACHINE_IDENTIFIER_NAME, toPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0")
        } catch {
            try? Utils.removeDocumentPackage(vm.path)
            throw error
        }

        // Disk drive configured asynchronously
        Utils.computeSizeOfPhysicalDrive(vm.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION, uponCompletion: { _, size in
            let virtualHDD = VirtualDrive(
                path: vm.path + "/" + QemuConstants.MEDIATYPE_DISK + "-0." + MacMulatorConstants.DISK_EXTENSION,
                name: QemuConstants.MEDIATYPE_DISK + "-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_DISK,
                size: size
            )
            virtualHDD.setBlank(blank: false)
            vm.addVirtualDrive(virtualHDD)
            vm.writeToPlist()

        })

        vm.writeToPlist()
        return vm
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
        guard let variables = FileManager.default.contents(atPath: dataPath + "/" + UTM_EFI_VARIABLE_STORE_NAME) else { return }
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
