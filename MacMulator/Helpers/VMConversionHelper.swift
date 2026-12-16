//
//  VMConversionHelper.swift
//  MacMulator
//

import Foundation

enum VMConversionOperation {
    case convertToApple
    case convertToQemu
    case convertToTemplate
    case convertToFullClone
}

@available(macOS 13.0, *)
final class VMConversionHelper {
    var progress: ((Double) -> Void)?

    private let diskImageConverter: DiskImageConversionHelper
    private let diskImageManager: (VirtualMachine) -> DiskImageManager

    init(diskImageConverter: DiskImageConversionHelper = DiskImageConversionHelper(), diskImageManager: @escaping (VirtualMachine) -> DiskImageManager = { DiskImageManagerFactory().create(forVM: $0) }) {
        self.diskImageConverter = diskImageConverter
        self.diskImageManager = diskImageManager
    }

    func convert(_ currentVm: VirtualMachine, operation: VMConversionOperation, uponCompletion callback: @escaping (String?) -> Void) {
        let finish: (String?) -> Void = { error in
            DispatchQueue.main.async { callback(error) }
        }
        switch operation {
        case .convertToTemplate:
            for drive in Utils.findExternalDrives(currentVm.drives) {
                currentVm.removeVirtualDrive(drive.path)
            }
            // EFI code and OpenCore images are re-created on start, so drop them. EFI variable stores are kept to preserve boot entries.
            for drive in Utils.findFirmwareDrives(currentVm.drives) {
                currentVm.removeVirtualDrive(drive.path)
                try? FileManager.default.removeItem(atPath: drive.path)
            }
            let drives = Utils.findRawDrives(currentVm.drives)
            let targetFormat = currentVm.type == MacMulatorConstants.QEMU_VM ? QemuConstants.FORMAT_QCOW2 : QemuConstants.FORMAT_ASIF
            convertDrives(drives, of: currentVm, to: targetFormat) { code, message in
                guard code == 0 else { return finish(message) }
                do {
                    let snapshotsPath = currentVm.path + "/Snapshots"
                    if FileManager.default.fileExists(atPath: snapshotsPath) {
                        try FileManager.default.removeItem(atPath: snapshotsPath)
                    }
                    for snapshot in currentVm.snapshots ?? [] {
                        currentVm.removeSnapshot(snapshot.timestamp)
                    }
                    if currentVm.type == MacMulatorConstants.APPLE_VM, #available(macOS 27.0, *) {
                        currentVm.type = MacMulatorConstants.APPLE_TEMPLATE_VM
                    } else if currentVm.type == MacMulatorConstants.QEMU_VM {
                        currentVm.type = MacMulatorConstants.QEMU_TEMPLATE_VM
                    }
                    currentVm.writeToPlist()
                    finish(nil)
                } catch {
                    finish(error.localizedDescription)
                }
            }
        case .convertToFullClone:
            checkSnapshotDrives(currentVm) { code, message in
                DispatchQueue.main.async {
                    guard code == 0 else { return finish(message) }
                    self.flattenDrives(currentVm.drives.filter(\.isLinked), of: currentVm) { code, message in
                        finish(code == 0 ? nil : message)
                    }
                }
            }
        case .convertToQemu:
            let drives = currentVm.drives.filter { ($0.mediaType == QemuConstants.MEDIATYPE_DISK || $0.mediaType == QemuConstants.MEDIATYPE_NVME) && $0.format == QemuConstants.FORMAT_ASIF }
            convertDrives(drives, of: currentVm, to: QemuConstants.FORMAT_QCOW2) { code, message in
                guard code == 0 else { return finish(message) }
                QemuUtils.createAuxiliaryDriveFilesOnDisk(currentVm)
                VirtualizationFrameworkLinuxSupport.deleteLinuxVirtualMachineData(vm: currentVm)
                currentVm.networkDevice = Utils.getNetworkForSubType(currentVm.os, currentVm.subtype, MacMulatorConstants.QEMU_VM)
                currentVm.physicalBridgeNetworkDevice = nil
                currentVm.type = MacMulatorConstants.QEMU_VM
                currentVm.writeToPlist()
                finish(nil)
            }
        case .convertToApple:
            let drives = currentVm.drives.filter { ($0.mediaType == QemuConstants.MEDIATYPE_DISK || $0.mediaType == QemuConstants.MEDIATYPE_NVME) && $0.format == QemuConstants.FORMAT_QCOW2 }
            let targetFormat: String = if #available(macOS 26.0, *) {
                QemuConstants.FORMAT_ASIF
            } else {
                QemuConstants.FORMAT_RAW
            }
            convertDrives(drives, of: currentVm, to: targetFormat) { code, message in
                guard code == 0 else { return finish(message) }
                do {
                    try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: currentVm)
                    QemuUtils.deleteAuxiliaryDriveFilesOnDisk(currentVm)
                    currentVm.type = MacMulatorConstants.APPLE_VM
                    currentVm.writeToPlist()
                    finish(nil)
                } catch {
                    finish(error.localizedDescription)
                }
            }
        }
    }

    private func convertDrives(_ drives: [VirtualDrive], of vm: VirtualMachine, to format: String, totalDrives: Int? = nil, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        guard let drive = drives.first else {
            callback(0, nil)
            return
        }

        let totalDrives = totalDrives ?? drives.count
        let index = totalDrives - drives.count
        let progress: (Double) -> Void = { percentage in
            self.progress?((Double(index) * 100 + percentage) / Double(totalDrives))
        }

        convertDrive(drive, to: format, progress: progress) { code, message in
            DispatchQueue.main.async {
                vm.writeToPlist()
                if code == 0 {
                    self.convertDrives(Array(drives.dropFirst()), of: vm, to: format, totalDrives: totalDrives, uponCompletion: callback)
                } else {
                    callback(code, message)
                }
            }
        }
    }

    private func checkSnapshotDrives(_ vm: VirtualMachine, index: Int = 0, drives: [VirtualDrive]? = nil, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        let snapshotDrives: [VirtualDrive]
        if let drives {
            snapshotDrives = drives
        } else {
            var snapshotDrivesToCheck: [VirtualDrive] = []
            for snapshotPath in (vm.snapshots ?? []).flatMap(\.driveSnapshotPaths) {
                let filename = URL(fileURLWithPath: snapshotPath).lastPathComponent
                guard let drive = vm.drives.first(where: { $0.name + "." + MacMulatorConstants.DISK_EXTENSION == filename }) else {
                    callback(-1, NSLocalizedString("ConvertVMViewController.linkedSnapshotsPreventFullClone", comment: ""))
                    return
                }
                let snapshotDrive = drive.clone()
                snapshotDrive.path = snapshotPath
                snapshotDrive.backingPath = nil
                snapshotDrivesToCheck.append(snapshotDrive)
            }
            snapshotDrives = snapshotDrivesToCheck
        }

        guard index < snapshotDrives.count else {
            callback(0, nil)
            return
        }

        diskImageManager(vm).getDiskImageInfo(snapshotDrives[index], vm.path) { code, info in
            guard code == 0 else {
                callback(code, info)
                return
            }

            let linkedImagePattern = #"(?im)^\s*(backing file|parent uuid):"#
            if info.range(of: linkedImagePattern, options: .regularExpression) != nil {
                callback(-1, NSLocalizedString("ConvertVMViewController.linkedSnapshotsPreventFullClone", comment: ""))
            } else {
                self.checkSnapshotDrives(vm, index: index + 1, drives: snapshotDrives, uponCompletion: callback)
            }
        }
    }

    /// Merges linked drives with the template ones, one at a time. Drives merged so far stay standalone if one fails.
    private func flattenDrives(_ drives: [VirtualDrive], of vm: VirtualMachine, totalDrives: Int? = nil, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        guard let drive = drives.first else {
            callback(0, nil)
            return
        }

        let totalDrives = totalDrives ?? drives.count
        let index = totalDrives - drives.count
        diskImageManager(vm).flattenLinkedDiskImage(drive, vm.path, uponCompletion: { code, message in
            DispatchQueue.main.async {
                if code == 0 {
                    drive.backingPath = nil
                    vm.writeToPlist()
                    self.progress?(Double(index + 1) * 100 / Double(totalDrives))
                    self.flattenDrives(Array(drives.dropFirst()), of: vm, totalDrives: totalDrives, uponCompletion: callback)
                } else {
                    callback(code, message)
                }
            }
        })
    }

    private func convertDrive(_ drive: VirtualDrive, to format: String, progress: @escaping (Double) -> Void, uponCompletion callback: @escaping (Int32, String?) -> Void) {
        let originalFormat = drive.format
        drive.format = format
        diskImageConverter.convert(drive, from: originalFormat, progress: progress, uponCompletion: { code, message in
            if code != 0 {
                drive.format = originalFormat
            }
            callback(code, message)
        })
    }
}
