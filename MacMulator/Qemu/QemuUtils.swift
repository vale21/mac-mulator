//
//  QemuUtils.swift
//  MacMulator
//
//  Created by Vale on 18/02/21.
//

import Cocoa
import CryptoKit

class QemuUtils {
    static let bundledQemuPath = Bundle.main.executableURL!.deletingLastPathComponent().path
    static let bundledQemuDataPath = Bundle.main.resourcePath! + "/qemu"

    static let macMulatorToolsQueue = DispatchQueue(label: "MacMulator.tools")
    // Qemu creates the -drive disks after the -device ones: without a fixed, high PCI slot, adding or removing a
    // shared folder would move the disks, and break the UEFI boot entries, which refer to their PCI path.
    // Slots 0x10 to 0x17 are free on the virt, q35 and pc machines; the PowerPC ones keep automatic slots
    static let virtFSPinnedSlots = Array(0x10 ... 0x17)

    private static var extractedMacMulatorTools = Set<String>()

    static func getDriveFormatDescription(_ format: String) -> String {
        if format == QemuConstants.FORMAT_RAW {
            return "(Plain data)"
        } else if format == QemuConstants.FORMAT_QCOW2 {
            return "(Qemu Copy On Write format)"
        }

        return ""
    }

    static func getDriveTypeDescription(_ driveType: String) -> String {
        if driveType == QemuConstants.MEDIATYPE_CDROM {
            return QemuConstants.CD
        } else if driveType == QemuConstants.MEDIATYPE_EFI {
            return QemuConstants.EFI
        } else if driveType == QemuConstants.MEDIATYPE_USB {
            return QemuConstants.USB
        } else if driveType == QemuConstants.MEDIATYPE_USB_CDROM {
            return QemuConstants.USB_CDROM
        } else if driveType == QemuConstants.MEDIATYPE_IPSW {
            return QemuConstants.IPSW
        } else if driveType == QemuConstants.MEDIATYPE_NVRAM {
            return QemuConstants.NVRAM
        } else if driveType == QemuConstants.MEDIATYPE_NVME {
            return QemuConstants.NVME
        }

        return QemuConstants.HD
    }

    static func createAuxiliaryDriveFilesOnDisk(_ vm: VirtualMachine, withWindowsDrivers: Bool = true) {
        if Utils.getTPMForSubType(vm.os, vm.subtype) {
            try? FileManager.default.createDirectory(at: URL(fileURLWithPath: vm.path + "/tpm"), withIntermediateDirectories: false)
        }

        if withWindowsDrivers, vm.subtype == QemuConstants.SUB_WINDOWS_11 {
            let driversCdRom = VirtualDrive(
                path: vm.path + "/" + QemuConstants.MEDIATYPE_USB_CDROM + "-windows-drivers-0." + MacMulatorConstants.ISO_EXTENSION,
                name: QemuConstants.MEDIATYPE_USB_CDROM + "-windows-drivers-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_USB_CDROM,
                size: 0
            )
            vm.addVirtualDrive(driversCdRom)

            let sourceURL = URL(fileURLWithPath: Bundle.main.path(forResource: "windows-11-drivers.iso.zip", ofType: nil)!)
            let destinationURL = URL(fileURLWithPath: vm.path)
            try? FileManager.default.unzipItem(at: sourceURL, to: destinationURL, skipCRC32: true)

            // Rename unzipped image and clean up garbage empty folder
            try? FileManager.default.moveItem(atPath: vm.path + "/windows-11-drivers.iso", toPath: vm.path + "/usb-cdrom-windows-drivers-0.iso")
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: vm.path + "/__MACOSX"))
        }

        if QemuUtils.requiresOpenCore(vm) {
            let openCore = VirtualDrive(
                path: vm.path + "/" + QemuConstants.MEDIATYPE_OPENCORE + "-0." + MacMulatorConstants.IMG_EXTENSION,
                name: QemuConstants.MEDIATYPE_OPENCORE + "-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_OPENCORE,
                size: 0
            )
            vm.addVirtualDrive(openCore)
        }
    }

    static func deleteAuxiliaryDriveFilesOnDisk(_ vm: VirtualMachine) {
        if vm.architecture == QemuConstants.ARCH_ARM64 {
            try? FileManager.default.removeItem(atPath: vm.path + "/efi-0.fd")
            let efiDrive = Utils.findEfiDrive(vm.drives)
            if let efiDrive {
                if let index = vm.drives.firstIndex(of: efiDrive) {
                    vm.drives.remove(at: index)
                }
            }

            try? FileManager.default.removeItem(atPath: vm.path + "/nvram-0")
            let nvramDrive = Utils.findNvramDrive(vm.drives)
            if let nvramDrive {
                if let index = vm.drives.firstIndex(of: nvramDrive) {
                    vm.drives.remove(at: index)
                }
            }
        }

        if vm.architecture == QemuConstants.ARCH_X64, vm.os == QemuConstants.OS_MAC {
            try? FileManager.default.removeItem(atPath: vm.path + "/efi-0.fd")
            try? FileManager.default.removeItem(atPath: vm.path + "/opencore-0")
        }

        if vm.subtype == QemuConstants.SUB_WINDOWS_11 {
            try? FileManager.default.removeItem(atPath: vm.path + "/efi-secure-0.fd")
            try? FileManager.default.removeItem(atPath: vm.path + "/opencore-0")
        }
    }

    static func isBinaryAvailable(_ binary: String, _ qemuPath: String?) -> Bool {
        guard let path = qemuPath == nil ? QemuUtils.getQemuPath() : qemuPath else { return false }

        switch binary {
        case QemuConstants.ARCH_X64:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasx86_64Binary ?? false
        case QemuConstants.ARCH_X86:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasX86Binary ?? false
        case QemuConstants.ARCH_ARM64:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasAarch64Binary ?? false
        case QemuConstants.ARCH_ARM:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasArmBinary ?? false
        case QemuConstants.ARCH_PPC64:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasPowerPC64Binary ?? false
        case QemuConstants.ARCH_PPC:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasPowerPCBinary ?? false
        case QemuConstants.ARCH_RISCV64:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasRiscv64Binary ?? false
        case QemuConstants.ARCH_RISCV32:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasRiscvBinary ?? false
        case QemuConstants.ARCH_68K:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasM68kBinary ?? false
        case QemuConstants.QEMU_IMG:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasQemuImgBinary ?? false
        case QemuConstants.SWTPM:
            return QemuCapabilities.getInstance(forQemuPath: path)?.hasSwtpmBinary ?? false
        default:
            return false
        }
    }

    static func getQemuPath(_ settings: QemuSettings = .workspace) -> String {
        #if APPSTORE
            return bundledQemuPath
        #else
            return settings.useBundledQemu ? bundledQemuPath : settings.qemuPath
        #endif
    }

    static func getQemuPath(for vm: VirtualMachine, _ settings: QemuSettings = .workspace) -> String {
        #if APPSTORE
            return bundledQemuPath
        #else
            return usesBundledQemu(vm, settings) ? bundledQemuPath : vm.qemuPath ?? settings.qemuPath
        #endif
    }

    static func usesBundledQemu(_ vm: VirtualMachine, _ settings: QemuSettings = .workspace) -> Bool {
        #if APPSTORE
            return true
        #else
            return vm.useBundledQemu ?? (vm.qemuPath == nil && settings.useBundledQemu)
        #endif
    }

    /// The bundled (UTM) Qemu differs from a regular installation: no cocoa display, no default audio driver,
    /// firmware outside the executable folder. A custom path pointing to the bundle counts as bundled too.
    static func isBundledQemu(_ qemuPath: String) -> Bool {
        #if APPSTORE
            return true
        #else
            let path = (Utils.cleanFolderPath(Utils.unescape(qemuPath)) as NSString).standardizingPath
            return path == (bundledQemuPath as NSString).standardizingPath
        #endif
    }

    static func isSpiceDisplayEnabled(_ vm: VirtualMachine) -> Bool {
        let qemuPath = QemuUtils.getQemuPath(for: vm)
        if isBundledQemu(qemuPath) {
            return true
        }
        let capabilities = QemuCapabilities.getInstance(forQemuPath: qemuPath)
        if capabilities?.spiceSupported == true {
            return vm.enableSpiceDisplay == true
        } else {
            vm.enableSpiceDisplay = false
            return false
        }
    }

    static func isSpiceSupported(_ vm: VirtualMachine) -> Bool {
        isSpiceDisplayEnabled(vm)
    }

    static func spiceSocketPath(forVMAt vmPath: String) -> String {
        socketPath("sp", vmPath)
    }

    static func usesSSHPortMapping(_ vm: VirtualMachine) -> Bool {
        // Only user mode hides the guest behind Qemu: on bridged and vmnet networks the host reaches it at its own address
        Utils.isQemuVirtualMachine(vm) && (vm.networkMode ?? QemuConstants.NETWORK_MODE_USER) == QemuConstants.NETWORK_MODE_USER
    }

    static func sshPortMapping(for vm: VirtualMachine) -> PortMapping? {
        vm.portMappings?.first { $0.vmPort == 22 }
    }

    static func sshArguments(for vm: VirtualMachine) -> [String]? {
        guard let mapping = sshPortMapping(for: vm) else { return nil }

        var destination = "localhost"
        if let userName = Utils.guestUserName(vm) {
            destination = userName + "@" + destination
        }
        return Utils.sshArguments(for: vm, destination: destination, port: mapping.hostPort)
    }

    static func serialSocketPath(forVMAt vmPath: String) -> String {
        socketPath("se", vmPath)
    }

    static func networkSocketPaths(forVMAt vmPath: String) -> QemuSocketPaths {
        QemuSocketPaths(macMulator: socketPath("nm", vmPath), qemu: socketPath("nq", vmPath))
    }

    static func tpmSocketPath(forVMAt vmPath: String) -> String {
        socketPath("tp", vmPath)
    }

    static func macMulatorToolsArchive(for vm: VirtualMachine) -> String {
        switch vm.os {
        case QemuConstants.OS_LINUX:
            MacMulatorConstants.MACMULATOR_TOOLS_LINUX_ARCHIVE
        case QemuConstants.OS_MAC:
            MacMulatorConstants.MACMULATOR_TOOLS_MACOS_ARCHIVE
        default:
            MacMulatorConstants.MACMULATOR_TOOLS_ARCHIVE
        }
    }

    /// The media type the tools image is attached as. Those of Linux and Windows are ISO images, a CD-ROM drive for the
    /// guest; the one of macOS is a disk with 512 byte blocks (GPT, HFS+), which macOS cannot read as a CD-ROM. Qemu
    /// gets it as a read-only disk. Apple VMs attach it read-only whatever the type, and keep the CD-ROM one
    static func macMulatorToolsMediaType(for vm: VirtualMachine) -> String {
        vm.os == QemuConstants.OS_MAC && vm.type != MacMulatorConstants.APPLE_VM ? QemuConstants.MEDIATYPE_USB_READONLY : QemuConstants.MEDIATYPE_USB_CDROM
    }

    static func macMulatorToolsVersion() -> String {
        // The tools are built with the app and stamped with its version (scripts/embed_macmulator_tools.sh)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return version + " (" + build + ")"
    }

    static func macMulatorToolsStatus(installedVersion: String?) -> MacMulatorToolsStatus {
        guard let installedVersion else { return .notInstalled }
        let current = macMulatorToolsVersion()
        if installedVersion == current {
            return .upToDate
        }
        // Versions end with the build number in parentheses: tools from a later MacMulator are not outdated
        guard let installedBuild = buildNumber(of: installedVersion), let currentBuild = buildNumber(of: current) else { return .outdated }
        return installedBuild < currentBuild ? .outdated : .upToDate
    }

    static func macMulatorToolsImagePath(for vm: VirtualMachine) -> String {
        let image = switch vm.os {
        case QemuConstants.OS_LINUX:
            MacMulatorConstants.MACMULATOR_TOOLS_LINUX_IMAGE
        case QemuConstants.OS_MAC:
            MacMulatorConstants.MACMULATOR_TOOLS_MACOS_IMAGE
        default:
            MacMulatorConstants.MACMULATOR_TOOLS_IMAGE
        }
        return NSTemporaryDirectory() + "MacMulator-tools/" + image
    }

    static func extractMacMulatorTools(for vm: VirtualMachine) throws {
        dispatchPrecondition(condition: .onQueue(macMulatorToolsQueue))
        let archive = macMulatorToolsArchive(for: vm)
        guard let archivePath = Bundle.main.path(forResource: archive, ofType: nil) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: archive])
        }
        // Extracted once per launch, so that the image matches this version of MacMulator, and never again while
        // other VMs may have it attached. All the VMs of the same OS share it, so extractions run one at a time
        let imagePath = macMulatorToolsImagePath(for: vm)
        guard !extractedMacMulatorTools.contains(imagePath) || !FileManager.default.fileExists(atPath: imagePath) else { return }
        try? FileManager.default.removeItem(atPath: imagePath)
        try FileManager.default.unzipItem(at: URL(fileURLWithPath: archivePath), to: URL(fileURLWithPath: (imagePath as NSString).deletingLastPathComponent), skipCRC32: true)
        extractedMacMulatorTools.insert(imagePath)
    }

    static func qmpSocketPath(forVMAt vmPath: String) -> String {
        socketPath("qm", vmPath)
    }

    static func qemuPidFilePath(forVMAt vmPath: String) -> String {
        temporaryPath("qm", vmPath, "pid")
    }

    static func tpmPidFilePath(forVMAt vmPath: String) -> String {
        temporaryPath("tp", vmPath, "pid")
    }

    static func virtFSShares(for vm: VirtualMachine) -> [QemuVirtFSShare] {
        // MacMulator Tools for Linux mounts every "mm." tag at /mnt/MacMulator/<name>. Tags are limited to 31 bytes
        let prefix = "mm."
        let maxNameLength = 31 - prefix.count
        let limit = Utils.virtFSSharesLimit(vm)
        let pinnedSlots = limit != nil ? virtFSPinnedSlots : nil
        var shares: [QemuVirtFSShare] = []
        // The first folders of the list, as the Shared Folders pane says
        for sharedFolder in (vm.sharedFolders ?? []).prefix(limit ?? Int.max) where FileManager.default.fileExists(atPath: sharedFolder.path) {
            let base = String(String(sharedFolder.name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII || "._-".unicodeScalars.contains($0) ? Character($0) : "_" }).prefix(maxNameLength))
            var name = base
            var counter = 2
            while shares.contains(where: { $0.tag == prefix + name }) {
                let suffix = "_" + String(counter)
                name = String(base.prefix(maxNameLength - suffix.count)) + suffix
                counter += 1
            }
            shares.append(QemuVirtFSShare(path: sharedFolder.path, tag: prefix + name, readOnly: vm.isSharedFolderReadOnly(sharedFolder), pciSlot: pinnedSlots?[shares.count]))
        }
        return shares
    }

    static func guestAgentSocketPath(forVMAt vmPath: String) -> String {
        socketPath("ga", vmPath)
    }

    static func hostSensorsSocketPath(forVMAt vmPath: String) -> String {
        socketPath("hs", vmPath)
    }

    static func isQemuCommandTrusted(_ vm: VirtualMachine) -> Bool {
        guard let command = vm.qemuCommand else { return true }
        // Trust is kept in the user defaults, out of the VM bundle: a VM made by someone else cannot mark its own command as trusted
        let trustedCommands = UserDefaults.standard.dictionary(forKey: MacMulatorConstants.PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS) as? [String: String]
        return trustedCommands?[vm.path] == qemuCommandDigest(command)
    }

    static func trustQemuCommand(of vm: VirtualMachine) {
        var trustedCommands = UserDefaults.standard.dictionary(forKey: MacMulatorConstants.PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS) as? [String: String] ?? [:]
        trustedCommands[vm.path] = vm.qemuCommand.map(qemuCommandDigest)
        UserDefaults.standard.set(trustedCommands, forKey: MacMulatorConstants.PREFERENCE_KEY_TRUSTED_QEMU_COMMANDS)
    }

    static func usbImageDeviceId(_ imagePath: String) -> String {
        let hash = Utils.stableHash(imagePath)
        return "usbimg-" + String(UInt32(truncatingIfNeeded: hash ^ (hash >> 32)), radix: 16)
    }

    static func removeDuplicateVideoAdapters(_ adapters: [String]) -> [String] {
        let aliases = [
            QemuConstants.VGA_VIRTIO_GPU_PCI: QemuConstants.VGA_VIRTIO_GPU,
            QemuConstants.VGA_VIRTIO_GPU_GL_PCI: QemuConstants.VGA_VIRTIO_GPU_GL,
            QemuConstants.VGA_QXL: QemuConstants.VGA_QXL_VGA,
        ]
        let normalized = adapters.map { aliases[$0] ?? $0 }
        let available = Set(normalized)

        var seen = Set<String>()
        return normalized.filter { adapter in
            if adapter.hasSuffix("-gl") || adapter.contains("-gl-") {
                let base = adapter.replacingOccurrences(of: "-gl", with: "")
                if available.contains(base) {
                    return false
                }
            }
            if adapter == QemuConstants.VGA_APPLE_GFX_PCI || adapter == QemuConstants.VGA_APPLE_GFX_MMIO {
                return false
            }
            return seen.insert(adapter).inserted
        }
    }

    static func getQemuVersion(qemuPath: String, uponCompletion callback: @escaping (String?) -> Void) {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: qemuPath + "/" + QemuConstants.QEMU_IMG) {
            callback(nil)
            return
        }

        let shell = Shell()
        let command = QemuImgCommandBuilder(qemuPath: qemuPath)
            .withCommand(QemuConstants.IMAGE_CMD_VERSION)
            .build()

        shell.runCommand(command, NSHomeDirectory(), uponCompletion: { terminationCode, _ in
            guard terminationCode == 0 else {
                callback(nil)
                return
            }

            let output = shell.readFromStandardOutput()

            let pattern = #"qemu-img version (\d+\.\d+(\.\d+)?)"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(output.startIndex ..< output.endIndex, in: output)
                if let match = regex.firstMatch(in: output, options: [], range: range),
                   let versionRange = Range(match.range(at: 1), in: output)
                {
                    let version = String(output[versionRange])
                    callback(version)
                    return
                }
            }

            callback(nil)
        })
    }

    static func populateOpenCoreConfig(virtualMachine: VirtualMachine, uponCompletion callback: @escaping (Error?) -> Void) {
        // Templates drop the OpenCore drive record along with its image, so register it again for QemuRunner.
        if !virtualMachine.containsVirtualDrive(virtualMachine.path + "/opencore-0.img") {
            let openCore = VirtualDrive(
                path: virtualMachine.path + "/" + QemuConstants.MEDIATYPE_OPENCORE + "-0." + MacMulatorConstants.IMG_EXTENSION,
                name: QemuConstants.MEDIATYPE_OPENCORE + "-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_OPENCORE,
                size: 0
            )
            virtualMachine.addVirtualDrive(openCore)
            virtualMachine.writeToPlist()
        }
        let vmPath = virtualMachine.path
        // OpenCore would show another resolution than the one of the VM, or Qemu would stop: see Utils.isResolutionSupported
        let allowedResolution = Utils.allowedResolution(for: virtualMachine)
        if allowedResolution != virtualMachine.displayResolution {
            virtualMachine.displayResolution = allowedResolution
            virtualMachine.writeToPlist()
        }
        let screenResolution = Utils.getResolutionOnly(virtualMachine.displayResolution)

        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                try writeOpenCoreImage(at: vmPath + "/opencore-0.img", screenResolution: screenResolution)
            } catch {
                print("ERROR while preparing OpenCore image: " + error.localizedDescription)
                try? FileManager.default.removeItem(atPath: vmPath + "/opencore-0.img")
                failure = error
            }
            DispatchQueue.main.async {
                callback(failure)
            }
        }
    }

    static func removeOpenCoreConfig(virtualMachine: VirtualMachine) {
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: virtualMachine.path + "/opencore-0.img"))
    }

    static func populateUEFIConfig(virtualMachine: VirtualMachine) {
        if !virtualMachine.containsVirtualDrive(virtualMachine.path + "/efi-0.fd") {
            let virtualEfi = VirtualDrive(
                path: virtualMachine.path + "/" + QemuConstants.MEDIATYPE_EFI + "-0." + MacMulatorConstants.EFI_EXTENSION,
                name: QemuConstants.MEDIATYPE_EFI + "-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_EFI,
                size: 0
            )
            virtualMachine.addVirtualDrive(virtualEfi)
            virtualMachine.writeToPlist()
        }
        if !FileManager.default.fileExists(atPath: virtualMachine.path + "/efi-0.fd") {
            if virtualMachine.architecture == QemuConstants.ARCH_X64 {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "EFI_x64.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-0.fd")
            } else if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "EFI_ARM.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-0.fd")
            }
        }
        if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
            if !virtualMachine.containsVirtualDrive(virtualMachine.path + "/efi-vars-0.fd") {
                let virtualEfi = VirtualDrive(
                    path: virtualMachine.path + "/" + QemuConstants.MEDIATYPE_EFI_VARS + "-0." + MacMulatorConstants.EFI_EXTENSION,
                    name: QemuConstants.MEDIATYPE_EFI_VARS + "-0",
                    format: QemuConstants.FORMAT_RAW,
                    mediaType: QemuConstants.MEDIATYPE_EFI_VARS,
                    size: 0
                )
                virtualMachine.addVirtualDrive(virtualEfi)
                virtualMachine.writeToPlist()
            }
            if !FileManager.default.fileExists(atPath: virtualMachine.path + "/efi-vars-0.fd") {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "EFI_VARS_ARM.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-vars-0.fd")
            }
        }
    }

    static func removeUEFIConfig(virtualMachine: VirtualMachine) {
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: virtualMachine.path + "/efi-0.fd"))
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: virtualMachine.path + "/efi-vars-0.fd"))
        virtualMachine.removeVirtualDrive(virtualMachine.path + "/efi-0.fd")
        virtualMachine.removeVirtualDrive(virtualMachine.path + "/efi-vars-0.fd")
        virtualMachine.writeToPlist()
    }

    static func populateUEFISecureConfig(virtualMachine: VirtualMachine) {
        if !virtualMachine.containsVirtualDrive(virtualMachine.path + "/efi-secure-0.fd") {
            let virtualEfi = VirtualDrive(
                path: virtualMachine.path + "/" + QemuConstants.MEDIATYPE_EFI_SECURE + "-0." + MacMulatorConstants.EFI_EXTENSION,
                name: QemuConstants.MEDIATYPE_EFI_SECURE + "-0",
                format: QemuConstants.FORMAT_RAW,
                mediaType: QemuConstants.MEDIATYPE_EFI_SECURE,
                size: 0
            )
            virtualMachine.addVirtualDrive(virtualEfi)
            virtualMachine.writeToPlist()
        }
        if !FileManager.default.fileExists(atPath: virtualMachine.path + "/efi-secure-0.fd") {
            if virtualMachine.architecture == QemuConstants.ARCH_X64 {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "SECURE_EFI_x64.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-secure-0.fd")
            } else if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "SECURE_EFI_ARM.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-secure-0.fd")
            }
        }
        if virtualMachine.architecture == QemuConstants.ARCH_ARM64 {
            if !virtualMachine.containsVirtualDrive(virtualMachine.path + "/efi-secure-vars-0.fd") {
                let virtualEfi = VirtualDrive(
                    path: virtualMachine.path + "/" + QemuConstants.MEDIATYPE_EFI_SECURE_VARS + "-0." + MacMulatorConstants.EFI_EXTENSION,
                    name: QemuConstants.MEDIATYPE_EFI_SECURE_VARS + "-0",
                    format: QemuConstants.FORMAT_RAW,
                    mediaType: QemuConstants.MEDIATYPE_EFI_SECURE_VARS,
                    size: 0
                )
                virtualMachine.addVirtualDrive(virtualEfi)
                virtualMachine.writeToPlist()
            }
            if !FileManager.default.fileExists(atPath: virtualMachine.path + "/efi-secure-vars-0.fd") {
                try? FileManager.default.copyItem(atPath: Bundle.main.path(forResource: "SECURE_EFI_VARS_ARM.fd", ofType: nil)!, toPath: virtualMachine.path + "/efi-secure-vars-0.fd")
            }
        }
    }

    static func removeUEFISecureConfig(virtualMachine: VirtualMachine) {
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: virtualMachine.path + "/efi-secure-0.fd"))
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: virtualMachine.path + "/efi-secure-vars-0.fd"))
        virtualMachine.removeVirtualDrive(virtualMachine.path + "/efi-secure-0.fd")
        virtualMachine.removeVirtualDrive(virtualMachine.path + "/efi-secure-vars-0.fd")
        virtualMachine.writeToPlist()
    }

    static func requiresOpenCore(_ vm: VirtualMachine) -> Bool {
        Utils.QEMU_MAC_GUESTS_SUPPORTED && vm.os == QemuConstants.OS_MAC && vm.architecture == QemuConstants.ARCH_X64 // || (vm.subtype == QemuConstants.SUB_WINDOWS_11 && vm.architecture == QemuConstants.ARCH_X64)
    }

    static func writeOpenCoreImage(at imagePath: String, screenResolution: String) throws {
        let fileManager = FileManager.default
        let folderPath = (imagePath as NSString).deletingLastPathComponent
        guard let zipPath = Bundle.main.path(forResource: QemuConstants.OPENCORE + ".zip", ofType: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        if fileManager.fileExists(atPath: imagePath) {
            try fileManager.removeItem(atPath: imagePath)
        }
        let unzippedPath = folderPath + "/" + QemuConstants.OPENCORE + ".img"
        try? fileManager.removeItem(atPath: unzippedPath)
        try fileManager.unzipItem(at: URL(fileURLWithPath: zipPath), to: URL(fileURLWithPath: folderPath), skipCRC32: true)

        // Rename unzipped image and clean up garbage empty folder
        try? fileManager.removeItem(at: URL(fileURLWithPath: folderPath + "/__MACOSX"))
        try fileManager.moveItem(atPath: unzippedPath, toPath: imagePath)

        let machineDetails = HostMachineDetails()
        // Patched in place: mounting the image with hdiutil is not allowed in the App Sandbox
        let image = try FatImage(path: imagePath)
        let configPath = "EFI/OC/config.plist"
        let config = try String(decoding: image.readFile(configPath), as: UTF8.self)
            .replacingOccurrences(of: "{screenResolution}", with: screenResolution)
            .replacingOccurrences(of: "{macProductName}", with: machineDetails.model ?? "MacPro7,1")
            .replacingOccurrences(of: "{serialNumber}", with: machineDetails.serialNumber ?? "ABCDEFG")
            .replacingOccurrences(of: "{hardwareUUID}", with: machineDetails.platformUUID ?? "000-000")
        try image.writeFile(configPath, Data(config.utf8))
    }

    private static func buildNumber(of version: String) -> Int? {
        guard let open = version.lastIndex(of: "("), let close = version.lastIndex(of: ")"), open < close else { return nil }
        return Int(version[version.index(after: open) ..< close])
    }

    private static func qemuCommandDigest(_ command: String) -> String {
        SHA256.hash(data: Data(command.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func socketPath(_ prefix: String, _ vmPath: String) -> String {
        temporaryPath(prefix, vmPath, "sock")
    }

    private static func temporaryPath(_ prefix: String, _ vmPath: String, _ pathExtension: String) -> String {
        // Socket paths are limited to 103 bytes: the VM folder can be longer, and the sandbox temporary folder already takes ~70
        let hash = Utils.stableHash(vmPath)
        return NSTemporaryDirectory() + prefix + "-" + String(UInt32(truncatingIfNeeded: hash ^ (hash >> 32)), radix: 16) + "." + pathExtension
    }
}
