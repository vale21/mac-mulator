//
//  DriveEditHelper.swift
//  MacMulator
//

import Foundation

enum DriveImportPlan: Equatable {
    case unsupported
    case importAs(String)
    case askToConvertToAsif
    case askToConvertToQcow2
}

enum DriveEditHelper {
    static func drive(forImageAt path: String, in virtualMachine: VirtualMachine) -> VirtualDrive? {
        guard !virtualMachine.drives.contains(where: { $0.path == path }) else { return nil }

        let (mediaType, format): (String, String) = if path.hasSuffix(QemuConstants.FORMAT_QCOW2) || path.hasSuffix(MacMulatorConstants.DISK_EXTENSION) {
            (QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_UNKNOWN)
        } else if path.hasSuffix(MacMulatorConstants.EFI_EXTENSION) {
            (QemuConstants.MEDIATYPE_EFI, QemuConstants.FORMAT_RAW)
        } else if path.hasSuffix(MacMulatorConstants.IPSW_EXTENSION) {
            (QemuConstants.MEDIATYPE_IPSW, QemuConstants.FORMAT_RAW)
        } else if virtualMachine.type == MacMulatorConstants.APPLE_VM {
            (QemuConstants.MEDIATYPE_USB, QemuConstants.FORMAT_RAW)
        } else if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
            (QemuConstants.MEDIATYPE_USB_CDROM, QemuConstants.FORMAT_RAW)
        } else if virtualMachine.architecture == QemuConstants.ARCH_X64, virtualMachine.os == QemuConstants.OS_MAC {
            (QemuConstants.MEDIATYPE_USB, QemuConstants.FORMAT_RAW)
        } else {
            (QemuConstants.MEDIATYPE_CDROM, QemuConstants.FORMAT_RAW)
        }
        return VirtualDrive(path: path, name: mediaType + "-" + String(Utils.computeNextDriveIndex(virtualMachine, mediaType)), format: format, mediaType: mediaType, size: 0)
    }

    static func usbDrive(forImageAt path: String, in virtualMachine: VirtualMachine) -> VirtualDrive? {
        guard !virtualMachine.drives.contains(where: { $0.path == path }) else { return nil }

        // Qemu shows disc images to the guest as a USB CD-ROM drive
        let isDiscImage = ["iso", "cdr"].contains((path as NSString).pathExtension.lowercased())
        let mediaType = Utils.isQemuVirtualMachine(virtualMachine) && isDiscImage ? QemuConstants.MEDIATYPE_USB_CDROM : QemuConstants.MEDIATYPE_USB
        return VirtualDrive(path: path, name: mediaType + "-" + String(Utils.computeNextDriveIndex(virtualMachine, mediaType)), format: QemuConstants.FORMAT_RAW, mediaType: mediaType, size: 0)
    }

    static func importPlan(for details: DiskImageDetails, into virtualMachine: VirtualMachine) -> DriveImportPlan {
        guard Utils.isDiskImageImportSupported(details, virtualMachine) else { return .unsupported }
        // A drive saved by MacMulator, in a format this VM uses, is imported as it is
        if details.metadata != nil, Utils.getDirectlyImportableDiskFormats(virtualMachine).contains(details.format) {
            return .importAs(details.format)
        }
        if virtualMachine.type == MacMulatorConstants.APPLE_VM {
            if details.format == QemuConstants.FORMAT_ASIF {
                return .importAs(QemuConstants.FORMAT_ASIF)
            }
            return Utils.isAsifSupported(virtualMachine) ? .askToConvertToAsif : .importAs(QemuConstants.FORMAT_RAW)
        }
        if details.format == QemuConstants.FORMAT_RAW {
            return Utils.isQemuImgSupported(virtualMachine) ? .askToConvertToQcow2 : .importAs(QemuConstants.FORMAT_RAW)
        }
        return .importAs(QemuConstants.FORMAT_QCOW2)
    }

    static func importNotSupportedMessage(_ fileName: String, _ details: DiskImageDetails, _ virtualMachine: VirtualMachine) -> String {
        if details.format == QemuConstants.FORMAT_ASIF, details.hasBackingFile {
            // An ASIF linked clone is a layer over its template drive, which no tool can merge outside its VM
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveLinkedClone", comment: ""), fileName)
        } else if details.format == QemuConstants.FORMAT_ASIF {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveAsifNotSupported", comment: ""), fileName)
        } else if details.hasBackingFile {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveBackingRequiresQemuImg", comment: ""), fileName)
        } else {
            String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveRequiresQemuImg", comment: ""), fileName, details.format.uppercased(),
                   Utils.getDirectlyImportableDiskFormats(virtualMachine).map { $0.uppercased() }.joined(separator: ", "))
        }
    }

    static func importedDrive(_ details: DiskImageDetails, targetFormat: String, into virtualMachine: VirtualMachine) -> VirtualDrive {
        // A drive saved by MacMulator keeps its media type
        let savedMediaType = details.metadata?.mediaType
        let mediaType = savedMediaType == QemuConstants.MEDIATYPE_DISK || savedMediaType == QemuConstants.MEDIATYPE_NVME ? savedMediaType! : Utils.getMediaTypeForSubType(virtualMachine.os, virtualMachine.subtype)
        let name = mediaType + "-" + String(Utils.computeNextDriveIndex(virtualMachine, mediaType))
        let gigabyte = 1024.0 * 1024.0 * 1024.0
        let virtualDrive = VirtualDrive(path: virtualMachine.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION, name: name, format: targetFormat, mediaType: mediaType, size: Int32((Double(details.virtualSize) / gigabyte).rounded(.up)))
        virtualDrive.setBlank(blank: false)
        // A VM without a boot drive (e.g. one made to run a cloud image) boots from the imported one
        if !virtualMachine.drives.contains(where: \.isBootDrive) {
            virtualDrive.isBootDrive = true
        }
        return virtualDrive
    }

    static func deletesImageFile(_ drive: VirtualDrive) -> Bool {
        ![QemuConstants.MEDIATYPE_CDROM, QemuConstants.MEDIATYPE_USB, QemuConstants.MEDIATYPE_USB_CDROM, QemuConstants.MEDIATYPE_IPSW].contains(drive.mediaType)
    }

    /// The rules are checked in order: the first matching one decides.
    static func driveButtonStates(_ virtualMachine: VirtualMachine, vmLocked: Bool, usbHotPlugAvailable: Bool) -> (openImage: (enabled: Bool, tooltip: String), createNewDisk: (enabled: Bool, tooltip: String), importDrive: (enabled: Bool, tooltip: String)) {
        let isTemplate = Utils.isVMTemplate(virtualMachine)
        let isAppleVM = virtualMachine.type == MacMulatorConstants.APPLE_VM
        // Apple VMs have a single drive
        let hasAppleMainDrive = isAppleVM && Utils.findMainDrive(virtualMachine.drives) != nil

        let openImage: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked, !usbHotPlugAvailable {
            (false, "drivesVMRunningTooltip")
        } else if vmLocked {
            (true, "openImageVMRunningTooltip")
        } else if isAppleVM, Utils.findIPSWInstallDrive(virtualMachine.drives) != nil {
            (false, "openImageIPSWTooltip")
        } else {
            (true, "openImageTooltip")
        }

        let createNewDisk: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked {
            (false, "drivesVMRunningTooltip")
        } else if hasAppleMainDrive {
            (false, "drivesOneDriveTooltip")
        } else {
            (true, "createNewDiskTooltip")
        }

        let importDrive: (enabled: Bool, tooltip: String) = if isTemplate {
            (false, "drivesTemplateTooltip")
        } else if vmLocked {
            (false, "drivesVMRunningTooltip")
        } else if isAppleVM, virtualMachine.os != QemuConstants.OS_LINUX {
            // A macOS drive cannot be imported: it needs the files created by the macOS installation
            (false, "importDriveMacOSTooltip")
        } else if hasAppleMainDrive {
            (false, "drivesOneDriveTooltip")
        } else {
            (true, "importDriveTooltip")
        }
        return (openImage, createNewDisk, importDrive)
    }
}
