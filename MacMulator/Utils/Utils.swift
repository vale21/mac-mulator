//
//  Utils.swift
//  MacMulator
//
//  Created by Vale on 03/02/21.
//

import Cocoa
import Foundation
import UniformTypeIdentifiers
import Virtualization

enum ValidationError: Error, CustomStringConvertible {
    case sudoNotAllowed
    case workingPathError(qemuPath: String, command: String)
    case executableError(allowed: String, command: String)
    case unsupportedCommandSyntax(command: String)
    case snapshotError(vmType: String)
    case genericError

    var description: String {
        switch self {
        case .sudoNotAllowed:
            NSLocalizedString("Utils.sudoNotAllowed", comment: "")
        case let .workingPathError(qemuPath, command):
            String(format: NSLocalizedString("Utils.workingPathError", comment: ""), qemuPath, Utils.truncateString(command, 25))
        case let .executableError(allowed, command):
            String(format: NSLocalizedString("Utils.executableError", comment: ""), allowed, Utils.truncateString(command, 50))
        case let .unsupportedCommandSyntax(command):
            String(format: NSLocalizedString("Utils.unsupportedCommandSyntax", comment: ""), Utils.truncateString(command, 50))
        case let .snapshotError(vmType):
            String(format: NSLocalizedString("Utils.snapshotError", comment: ""), vmType)
        case .genericError:
            NSLocalizedString("Utils.genericError", comment: "")
        }
    }
}

class Utils {
    static let ALERT_RESP_OK = 1000
    static let IMAGE_TYPES = ["img", "iso", "cdr", "toast", "vhd", "vhdx", "qcow2", "qvd", "dmg", "ipsw", "fd"].compactMap { UTType(filenameExtension: $0) } + [.applicationBundle]
    static let IMAGE_TYPES_USB = ["img", "iso", "cdr"].compactMap { UTType(filenameExtension: $0) }
    // Disk images that can be imported as a drive: cloud images are usually .img (often qcow2 inside) or .qcow2
    private static let assignedHostPortsLock = NSLock()
    private static var assignedHostPorts = Set<Int32>()
    private static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    private static let testWorkspaceFolderPath: String = {
        let path = NSTemporaryDirectory() + "MacMulator Test Workspace " + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }()

    static let IMPORT_DRIVE_TYPES = ["img", "raw", "qcow2", "qcow", "qvd", "asif", "vmdk", "vdi", "vhd", "vhdx"].compactMap { UTType(filenameExtension: $0) }

    /// ssh options that let old guests (e.g. old macOS versions, offering only ssh-rsa or ssh-dss host keys and SHA-1
    /// key exchanges) be reached. The legacy algorithms are appended ("+") to the defaults, so newer guests still
    /// negotiate modern ones; only those the ssh of the host still supports are listed, as an unknown one makes it fail.
    static let legacySSHOptions: [String] = {
        let legacyAlgorithms: [(option: String, query: String, algorithms: [String])] = [
            ("HostKeyAlgorithms", "key", ["ssh-rsa", "ssh-dss"]),
            ("PubkeyAcceptedAlgorithms", "key", ["ssh-rsa", "ssh-dss"]),
            ("KexAlgorithms", "kex", ["diffie-hellman-group14-sha1", "diffie-hellman-group-exchange-sha1", "diffie-hellman-group1-sha1"]),
            ("Ciphers", "cipher", ["aes128-cbc", "aes192-cbc", "aes256-cbc", "3des-cbc"]),
        ]

        var supportedByQuery: [String: Set<String>] = [:]
        var options: [String] = []
        for (option, query, algorithms) in legacyAlgorithms {
            if supportedByQuery[query] == nil {
                supportedByQuery[query] = supportedSSHAlgorithms(query)
            }
            let supported = algorithms.filter { supportedByQuery[query]!.contains($0) }
            if !supported.isEmpty {
                options += ["-o", option + "=+" + supported.joined(separator: ",")]
            }
        }
        return options
    }()

    static func createDocumentPackage(_ path: String) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: nil)
        // Fails if the package already exists, so a failed creation never cleans up an existing VM
        try fileManager.createDirectory(atPath: path, withIntermediateDirectories: false, attributes: nil)
    }

    static func removeDocumentPackage(_ path: String) throws {
        let fileManager = FileManager.default
        try fileManager.removeItem(at: URL(fileURLWithPath: path))
    }

    static func showFileSelector(contentTypes: [UTType], uponSelection: (NSOpenPanel) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = contentTypes
        panel.allowsOtherFileTypes = false

        let wasOk = panel.runModal()
        if wasOk == NSApplication.ModalResponse.OK {
            if let url = panel.url {
                SandboxBookmarks.remember(url)
            }
            uponSelection(panel)
        }
    }

    static func showDirectorySelector(uponSelection: (NSOpenPanel) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        let wasOk = panel.runModal()
        if wasOk == NSApplication.ModalResponse.OK {
            if let url = panel.url {
                SandboxBookmarks.remember(url)
            }
            uponSelection(panel)
        }
    }

    static func showAlert(window: NSWindow?, style: NSAlert.Style, message: String, virtualMachine: VirtualMachine?) {
        let alert = NSAlert()

        if let virtualMachine {
            alert.icon = NSImage(named: NSImage.Name(Utils.getIconForSubType(virtualMachine.os, virtualMachine.subtype) + ".small"))
        }

        alert.alertStyle = style
        alert.messageText = message
        alert.addButton(withTitle: NSLocalizedString("Utils.ok", comment: ""))
        present(alert, window: window, completionHandler: nil)
    }

    static func showAlert(window: NSWindow?, style: NSAlert.Style, message: String, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil, virtualMachine: VirtualMachine?) {
        let alert = NSAlert()

        if let virtualMachine {
            alert.icon = NSImage(named: NSImage.Name(Utils.getIconForSubType(virtualMachine.os, virtualMachine.subtype) + ".small"))
        }

        alert.alertStyle = style
        alert.messageText = message
        alert.addButton(withTitle: NSLocalizedString("Utils.ok", comment: ""))
        present(alert, window: window, completionHandler: handler)
    }

    static func showPrompt(window: NSWindow?, style: NSAlert.Style, message: String, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil, virtualMachine: VirtualMachine?) {
        let alert = NSAlert()

        if let virtualMachine {
            alert.icon = NSImage(named: NSImage.Name(Utils.getIconForSubType(virtualMachine.os, virtualMachine.subtype) + ".small"))
        }

        alert.alertStyle = style
        alert.messageText = message
        alert.addButton(withTitle: NSLocalizedString("Utils.ok", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Utils.calcel", comment: ""))
        present(alert, window: window, completionHandler: handler)
    }

    private static func present(_ alert: NSAlert, window: NSWindow?, completionHandler handler: ((NSApplication.ModalResponse) -> Void)?) {
        if let window = window ?? NSApp.mainWindow ?? (NSApp.delegate as? AppDelegate)?.rootController?.view.window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler?(alert.runModal())
        }
    }

    static func showPrompt(window: NSWindow, style: NSAlert.Style, message: String, virtualMachine: VirtualMachine?) -> NSApplication.ModalResponse {
        let alert = NSAlert()

        if let virtualMachine {
            alert.icon = NSImage(named: NSImage.Name(Utils.getIconForSubType(virtualMachine.os, virtualMachine.subtype) + ".small"))
        }

        alert.alertStyle = style
        alert.messageText = message
        alert.addButton(withTitle: NSLocalizedString("Utils.ok", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Utils.calcel", comment: ""))

        // Present the alert as a sheet, but block until the user responds so that
        // synchronous callers can use the returned response directly.
        alert.beginSheetModal(for: window) { response in
            NSApp.stopModal(withCode: response)
        }
        return NSApp.runModal(for: alert.window)
    }

    static func escape(_ string: String) -> String {
        var replaced = string.replacingOccurrences(of: " ", with: "\\ ")
        replaced = replaced.replacingOccurrences(of: "(", with: "\\(")
        replaced = replaced.replacingOccurrences(of: ")", with: "\\)")
        return replaced
    }

    static func isHeadless(_ vm: VirtualMachine) -> Bool {
        vm.headless == true
    }

    static func guestUserName(_ vm: VirtualMachine) -> String? {
        let userName = vm.guestUserName ?? vm.provisioningInformation?.userName
        return userName?.isEmpty == false ? userName : nil
    }

    /// The arguments of an ssh command connecting to `destination` ([user@]host) for the VM. Host keys are kept in a
    /// file of the VM in the app's Application Support folder: ~/.ssh is out of reach of the App Store sandbox, and Qemu
    /// VMs are all reached on localhost, so they must not share one. A new guest key is trusted without asking; a key
    /// that changes afterwards is still rejected.
    static func sshArguments(for vm: VirtualMachine, destination: String, port: Int32? = nil) -> [String] {
        // Fail instead of leaving the terminal blank when the guest cannot be reached
        var args = legacySSHOptions + ["-o", "ConnectTimeout=10"]
        if let knownHostsFile = sshKnownHostsFile(for: vm) {
            // ssh splits option values on spaces, and the path contains "Application Support": quote it
            args += ["-o", "UserKnownHostsFile=\"" + knownHostsFile + "\"", "-o", "StrictHostKeyChecking=accept-new"]
        }
        #if APPSTORE
            // The sandbox keeps ssh away from the keys in ~/.ssh: trying them only prints errors. Use passwords
            args += ["-o", "PubkeyAuthentication=no"]
        #endif
        if let port {
            args += ["-p", String(port)]
        }
        return args + [destination]
    }

    /// FNV-1a hash of a string: stable across launches (unlike Hasher) and short, to name files after a VM path
    static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    static func shellQuote(_ string: String) -> String {
        "'" + string.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func unescape(_ string: String) -> String {
        var replaced = string.replacingOccurrences(of: "\\ ", with: " ")
        replaced = replaced.replacingOccurrences(of: "\\(", with: "(")
        replaced = replaced.replacingOccurrences(of: "\\)", with: ")")
        return replaced
    }

    static func cleanFolderPath(_ string: String) -> String {
        var ret = string
        if ret.hasSuffix("/") {
            ret = String(ret.dropLast())
        }
        return ret
    }

    static func computeSizeOfPhysicalDrive(_ path: String, qemuPath: String = QemuUtils.getQemuPath(), uponCompletion callback: @escaping (Int32, Int32) -> Void) {
        QemuDiskImageManager(qemuPath: qemuPath).getDiskImageInfo(path, NSHomeDirectory(), uponCompletion: {
            infoCode, output in
            if infoCode == 0 {
                let driveSize = Utils.extractDriveSize(output)
                if let driveSize {
                    callback(infoCode, driveSize)
                } else {
                    callback(infoCode, -1)
                }
            } else {
                callback(infoCode, -1)
            }
        })
    }

    static func extractDriveSize(_ driveInfo: String) -> Int32? {
        if let range: Range<String.Index> = driveInfo.range(of: "virtual size: ") {
            let index: Int = driveInfo.distance(from: driveInfo.startIndex, to: range.lowerBound) + "virtual size: ".count
            print("index: ", index)

            if let range: Range<String.Index> = driveInfo.range(of: " GiB") {
                let index2: Int = driveInfo.distance(from: driveInfo.startIndex, to: range.lowerBound)
                print("index2: ", index2)

                return Int32(driveInfo[String.Index(utf16Offset: index, in: driveInfo) ..< String.Index(utf16Offset: index2, in: driveInfo)])
            }
        }

        return nil
    }

    static func toDoubleWithAutoLocale(_ string: String) -> Double? {
        guard let decimal = Utils.toDecimalWithAutoLocale(string) else {
            return nil
        }

        return NSDecimalNumber(decimal: decimal).doubleValue
    }

    static func toInt32WithAutoLocale(_ string: String) -> Int32? {
        guard let decimal = Utils.toDecimalWithAutoLocale(string) else {
            return nil
        }

        return NSDecimalNumber(decimal: decimal).int32Value
    }

    static func formatMemory(_ value: Int32) -> String {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.numberStyle = .decimal

        if value < 1024 {
            return String(value) + " MB"
        } else {
            let number: NSNumber = Double(value) / 1024.0 as NSNumber
            let formatted: String = formatter.string(from: number) ?? "n/a"
            return formatted + " GB"
        }
    }

    static func formatDisk(_ value: Int32) -> String {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.numberStyle = .decimal

        if value == 0 {
            return "N/A"
        }

        if value < 1024 {
            return String(value) + " GB"
        } else {
            let number: NSNumber = Double(value) / 1024.0 as NSNumber
            let formatted: String = formatter.string(from: number) ?? "n/a"
            return formatted + " TB"
        }
    }

    static func findMainDrive(_ drives: [VirtualDrive]) -> VirtualDrive? {
        // purge non HDD drives
        var hdds: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME {
                hdds.append(drive)
            }
        }

        if hdds.count == 0 {
            return nil
        }
        if hdds.count == 1 {
            return hdds[0]
        }
        for drive: VirtualDrive in hdds {
            if drive.isBootDrive {
                return drive
            }
        }
        return hdds[0]
    }

    static func findIPSWInstallDrive(_ drives: [VirtualDrive]) -> VirtualDrive? {
        // purge non IPSW drives
        var ipsws: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_IPSW {
                ipsws.append(drive)
            }
        }

        if ipsws.count == 0 {
            return nil
        }
        return ipsws[0]
    }

    static func findUSBInstallDrive(_ drives: [VirtualDrive]) -> VirtualDrive? {
        // purge non USB drives
        var installers: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_USB {
                installers.append(drive)
            }
        }

        if installers.count == 0 {
            return nil
        }
        return installers[0]
    }

    static func findNvramDrive(_ drives: [VirtualDrive]) -> VirtualDrive? {
        // purge non NVRAM drives
        var nvrams: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_NVRAM {
                nvrams.append(drive)
            }
        }

        if nvrams.count == 0 {
            return nil
        }
        return nvrams[0]
    }

    static func findEfiDrive(_ drives: [VirtualDrive]) -> VirtualDrive? {
        // purge non EFI drives
        var nvrams: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_EFI {
                nvrams.append(drive)
            }
        }

        if nvrams.count == 0 {
            return nil
        }
        return nvrams[0]
    }

    static func findRawDrives(_ drives: [VirtualDrive]) -> [VirtualDrive] {
        var hdds: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME, drive.format == QemuConstants.FORMAT_RAW {
                hdds.append(drive)
            }
        }

        return hdds
    }

    static func findExternalDrives(_ drives: [VirtualDrive]) -> [VirtualDrive] {
        var hdds: [VirtualDrive] = []
        for drive: VirtualDrive in drives {
            if drive.mediaType == QemuConstants.MEDIATYPE_USB || drive.mediaType == QemuConstants.MEDIATYPE_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_USB_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_IPSW {
                hdds.append(drive)
            }
        }

        return hdds
    }

    /// Firmware drives that are re-created on VM start. EFI variable stores are excluded because they hold the guest's persisted boot entries.
    static func findFirmwareDrives(_ drives: [VirtualDrive]) -> [VirtualDrive] {
        let firmwareTypes = [QemuConstants.MEDIATYPE_EFI, QemuConstants.MEDIATYPE_EFI_SECURE, QemuConstants.MEDIATYPE_OPENCORE]
        return drives.filter { firmwareTypes.contains($0.mediaType) }
    }

    static func getParentDir(_ path: String) -> String {
        guard let lastSlash = path.lastIndex(where: { char in char == "/" }) else { return path }
        return String(path[..<lastSlash])
    }

    static func getDefaultVmFolderPath() -> String {
        NSHomeDirectory() + "/MacMulator"
    }

    /// The app state file lives in the VMs folder chosen in Preferences.
    static func getAppStateFilePath() -> String {
        if isHostingTests {
            // Tests change the global QEMU settings: the state of the user must never be loaded nor saved by the test host
            return testWorkspaceFolderPath + "/" + MacMulatorConstants.APP_STATE_FILE
        }
        let path = UserDefaults.standard.string(forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH) ?? getDefaultVmFolderPath()
        return Utils.unescape(path) + "/" + MacMulatorConstants.APP_STATE_FILE
    }

    static func getDefaultQemuFolderPath() -> String {
        var qemuPath = "/opt/local/bin"
        if !FileManager.default.fileExists(atPath: qemuPath + "/qemu-img") {
            qemuPath = "/usr/local/bin"
        }
        return qemuPath
    }

    static func hostArchitecture() -> String? {
        /// Returns a `String` representing the machine hardware name or nil if there was an error invoking `uname(_:)` or decoding the response.
        /// Return value is the equivalent to running `$ uname -m` in shell.
        var machineHardwareName: String? {
            var sysinfo = utsname()
            let result = uname(&sysinfo)
            guard result == EXIT_SUCCESS else { return nil }
            let data = Data(bytes: &sysinfo.machine, count: Int(_SYS_NAMELEN))
            guard let identifier = String(bytes: data, encoding: .ascii) else { return nil }
            return identifier.trimmingCharacters(in: .controlCharacters)
        }
        return machineHardwareName
    }

    static func isRunningInEmulation() -> Bool {
        var ret = Int32(0)
        var size = ret.bitWidth

        let result = sysctlbyname("sysctl.proc_translated", &ret, &size, nil, 0)
        if result == -1 {
            if errno == ENOENT {
                return false
            }
            return true
        }
        return false
    }

    static func getMachineArchitecture(_ qemuExecutable: String) -> String {
        switch qemuExecutable {
        case QemuConstants.ARCH_X86:
            QemuConstants.HOST_I386
        case QemuConstants.ARCH_X64:
            QemuConstants.HOST_X86_64
        case QemuConstants.ARCH_ARM:
            QemuConstants.HOST_ARM
        case QemuConstants.ARCH_ARM64:
            QemuConstants.HOST_ARM64
        case QemuConstants.ARCH_PPC:
            QemuConstants.HOST_PPC
        case QemuConstants.ARCH_PPC64:
            QemuConstants.HOST_PPC64
        case QemuConstants.ARCH_RISCV32:
            QemuConstants.HOST_RISCV32
        case QemuConstants.ARCH_RISCV64:
            QemuConstants.HOST_RISCV64
        case QemuConstants.ARCH_68K:
            QemuConstants.HOST_68K
        default:
            qemuExecutable
        }
    }

    static func describeArchitecture(_ architecture: String?) -> String {
        switch architecture {
        case QemuConstants.HOST_I386:
            QemuConstants.HOST_DESC_I386
        case QemuConstants.HOST_X86_64:
            QemuConstants.HOST_DESC_X86_64
        case QemuConstants.HOST_ARM:
            QemuConstants.HOST_DESC_ARM
        case QemuConstants.HOST_ARM64:
            QemuConstants.HOST_DESC_ARM64
        case QemuConstants.HOST_PPC:
            QemuConstants.HOST_DESC_PPC
        case QemuConstants.HOST_PPC64:
            QemuConstants.HOST_DESC_PPC64
        case QemuConstants.HOST_RISCV32:
            QemuConstants.HOST_DESC_RISCV32
        case QemuConstants.HOST_RISCV64:
            QemuConstants.HOST_DESC_RISCV64
        case QemuConstants.HOST_68K:
            QemuConstants.HOST_DESC_68K
        default:
            ""
        }
    }

    static func directoryExists(_ path: String) -> Bool {
        var isDir: ObjCBool = true
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
    }

    /// Whether the macOS guests that run in Qemu (Intel, PowerPC and 68K) are supported: the Intel ones need OpenCore and
    /// the key of the Apple SMC, which the App Store flavor does not have, and the others are left out for consistency.
    #if ENTHUSIAST
        static let QEMU_MAC_GUESTS_SUPPORTED = true
    #else
        static let QEMU_MAC_GUESTS_SUPPORTED = false
    #endif

    /// The guest systems that can be chosen for a VM, while `VmDefaults.guestOSProfiles` also describes the ones of existing VMs
    static func getOfferedProfiles(qemuMacGuests: Bool = QEMU_MAC_GUESTS_SUPPORTED, hostArchitecture: String? = Utils.hostArchitecture()) -> [GuestOSProfile] {
        VmDefaults.guestOSProfiles.filter { profile in
            profile.os != QemuConstants.OS_MAC || qemuMacGuests ||
                (hostArchitecture == QemuConstants.HOST_ARM64 && isMacVersionWithVirtualizationFramework(os: profile.os, subtype: profile.subtype))
        }
    }

    /// The operating systems that can be chosen for a new VM or, when given, for an existing one
    static func getOfferedVMTypes(for vm: VirtualMachine? = nil, qemuMacGuests: Bool = QEMU_MAC_GUESTS_SUPPORTED, hostArchitecture: String? = Utils.hostArchitecture()) -> [String] {
        let offered = Set(getOfferedProfiles(qemuMacGuests: qemuMacGuests, hostArchitecture: hostArchitecture).map(\.os))
        return [QemuConstants.OS_MAC, QemuConstants.OS_WIN, QemuConstants.OS_LINUX, QemuConstants.OS_OTHER].filter { os in
            if os == QemuConstants.OS_MAC, !qemuMacGuests, let vm, isQemuVirtualMachine(vm) {
                return false
            }
            return offered.contains(os)
        }
    }

    /// Whether the VM is a macOS guest that needs Qemu, in a flavor that does not support it
    static func isUnsupportedMacGuest(_ vm: VirtualMachine, qemuMacGuests: Bool = QEMU_MAC_GUESTS_SUPPORTED) -> Bool {
        !qemuMacGuests && vm.os == QemuConstants.OS_MAC && isQemuVirtualMachine(vm)
    }

    static func countSubTypes(_ os: String?) -> Int {
        if os == nil {
            return 1
        }

        return getOfferedProfiles().filter { $0.os == os }.count
    }

    static func getSubType(_ os: String?, _ index: Int?) -> String {
        guard let os, let index else {
            return QemuConstants.SUB_OTHER_GENERIC
        }

        let profiles = getOfferedProfiles().filter { $0.os == os }
        return profiles.indices.contains(index) ? profiles[index].subtype : QemuConstants.SUB_OTHER_GENERIC
    }

    static func getMacOSSubType(_ os: String?) -> String {
        switch os {
        case QemuConstants.DESC_MAC_GOLDEN_GATE:
            QemuConstants.SUB_MAC_GOLDEN_GATE
        case QemuConstants.DESC_MAC_TAHOE:
            QemuConstants.SUB_MAC_TAHOE
        case QemuConstants.DESC_MAC_SEQUOIA:
            QemuConstants.SUB_MAC_SEQUOIA
        case QemuConstants.DESC_MAC_SONOMA:
            QemuConstants.SUB_MAC_SONOMA
        case QemuConstants.DESC_MAC_VENTURA:
            QemuConstants.SUB_MAC_VENTURA
        case QemuConstants.DESC_MAC_MONTEREY:
            QemuConstants.SUB_MAC_MONTEREY
        case QemuConstants.DESC_MAC_BIG_SUR:
            QemuConstants.SUB_MAC_BIG_SUR
        case QemuConstants.DESC_MAC_CATALINA:
            QemuConstants.SUB_MAC_CATALINA
        case QemuConstants.DESC_MAC_MOJAVE:
            QemuConstants.SUB_MAC_MOJAVE
        case QemuConstants.DESC_MAC_HIGH_SIERRA:
            QemuConstants.SUB_MAC_HIGH_SIERRA
        default:
            QemuConstants.SUB_MAC_GENERIC
        }
    }

    static func getIconForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.icon ?? QemuConstants.OTHER
    }

    static func getIconWithOverlay(_ backgroundName: String, _ overlayName: String) -> NSImage? {
        guard let background = NSImage(named: NSImage.Name(backgroundName)),
              let overlay = NSImage(named: NSImage.Name(overlayName))
        else {
            return nil
        }

        let newImage = NSImage(size: background.size)
        newImage.lockFocus()
        var newImageRect: CGRect = .zero
        newImageRect.size = newImage.size
        background.draw(in: newImageRect)
        overlay.draw(in: newImageRect)
        newImage.unlockFocus()

        return newImage
    }

    static func getArchitectureForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.architecture ?? QemuConstants.ARCH_X64
    }

    static func getCpusForSubType(_ os: String, _ subtype: String?) -> Int {
        min(getProfile(os, subtype)?.cpus ?? 1, getHostCpus())
    }

    static func getMinCpusForSubType(_ os: String, _ subtype: String?) -> Int {
        getProfile(os, subtype)?.minCpus ?? 1
    }

    static func getMinMemoryForSubType(_ os: String, _ subtype: String?) -> Int {
        getProfile(os, subtype)?.minMemory ?? 16
    }

    static func getDefaultMemoryForSubType(_ os: String, _ subtype: String?) -> Int {
        let minMemory = getMinMemoryForSubType(os, subtype)
        let defaultMemory = getProfile(os, subtype)?.memory ?? 1024
        return max(minMemory, min(defaultMemory, getSafeMemoryLimit(getHostMemory())))
    }

    static func getMinDiskSizeForSubType(_ os: String, _ subtype: String?) -> Int {
        getProfile(os, subtype)?.minDiskSize ?? 1
    }

    static func getDefaultDiskSizeForSubType(_ os: String, _ subtype: String?) -> Int {
        getProfile(os, subtype)?.diskSize ?? 64
    }

    static func getMachineTypeForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.machineType ?? QemuConstants.MACHINE_TYPE_Q35
    }

    static func getCpuTypeForSubType(_ os: String, _ subtype: String?, _ isNative: Bool) -> String {
        let definedCpu = getProfile(os, subtype)?.cpuType
        if let cpu = definedCpu {
            return cpu
        } else {
            return isNative ? getHostCPU() : QemuConstants.CPU_QEMU64
        }
    }

    static func getAccelForSubType(_ os: String, _ subtype: String?) -> Bool {
        getProfile(os, subtype)?.hvf ?? true
    }

    static func getNetworkForSubType(_ os: String, _ subtype: String, _ type: String) -> String {
        if type == MacMulatorConstants.QEMU_VM {
            getProfile(os, subtype)?.network ?? QemuConstants.NETWORK_VIRTIO_NET_PCI
        } else {
            QemuConstants.ATTACHMENT_NAT
        }
    }

    static func getVideoForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.videoDevice ?? QemuConstants.VGA_VIRTIO_GPU
    }

    static func getSoundForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.sound ?? QemuConstants.SOUND_HDA
    }

    static func getIUrlForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.downloadURL ?? QemuConstants.URL_APPLE_COM
    }

    static func getMediaTypeForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.mediaType ?? QemuConstants.MEDIATYPE_DISK
    }

    static func getTPMForSubType(_ os: String, _ subtype: String?) -> Bool {
        getProfile(os, subtype)?.tpm ?? false
    }

    static func getBootModeForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.bootMode ?? QemuConstants.BOOT_BIOS
    }

    static func getDisplayForSubType(_ os: String, _ subtype: String?) -> String {
        getProfile(os, subtype)?.display ?? QemuConstants.DISPLAY_DEFAULT
    }

    static func getHostCpus() -> Int {
        ProcessInfo.processInfo.processorCount
    }

    static func getHostMemory() -> Int {
        Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024))
    }

    static func getSafeMemoryLimit(_ hostMemory: Int) -> Int {
        // Leave at least 4 GB, or half of the memory on small hosts, to macOS and the other apps
        max(hostMemory - 4096, hostMemory / 2)
    }

    static func getMinCpus(_ vm: VirtualMachine) -> Int {
        let minCpus = getMinCpusForSubType(vm.os, vm.subtype)
        return isQemuVirtualMachine(vm) ? minCpus : max(minCpus, VZVirtualMachineConfiguration.minimumAllowedCPUCount)
    }

    static func getMaxCpus(_ vm: VirtualMachine) -> Int {
        var maxCpus = getHostCpus()
        if isQemuVirtualMachine(vm) {
            maxCpus = min(maxCpus, VmDefaults.MAX_CPUS[vm.architecture] ?? maxCpus)
        } else {
            maxCpus = min(maxCpus, VZVirtualMachineConfiguration.maximumAllowedCPUCount)
        }
        return max(maxCpus, 1)
    }

    static func getMinMemory(_ vm: VirtualMachine) -> Int {
        let minMemory = getMinMemoryForSubType(vm.os, vm.subtype)
        return isQemuVirtualMachine(vm) ? minMemory : max(minMemory, Int(VZVirtualMachineConfiguration.minimumAllowedMemorySize / (1024 * 1024)))
    }

    static func getMaxMemory(_ vm: VirtualMachine) -> Int {
        var limits = [
            getHostMemory(),
            VmDefaults.MAX_MEMORY_BY_ARCHITECTURE[vm.architecture],
            VmDefaults.MAX_MEMORY_BY_SUBTYPE[vm.subtype],
        ].compactMap(\.self)
        if isQemuVirtualMachine(vm) {
            limits.append(VmDefaults.MAX_MEMORY_BY_MACHINE_TYPE[getMachineTypeForSubType(vm.os, vm.subtype)] ?? Int.max)
        } else {
            limits.append(Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize / (1024 * 1024)))
        }
        return limits.min() ?? getHostMemory()
    }

    static func isMemoryAboveSafeLimit(_ vm: VirtualMachine) -> Bool {
        Int(vm.memory) > getSafeMemoryLimit(getHostMemory())
    }

    static func getMaxDiskSize(_ vm: VirtualMachine) -> Int {
        let volumeCapacity = getVolumeCapacity(vm.path).total
        return min(volumeCapacity, VmDefaults.MAX_DISK_SIZE_BY_SUBTYPE[vm.subtype] ?? volumeCapacity)
    }

    static func getVolumeCapacity(_ path: String) -> (total: Int, available: Int) {
        let gigabyte = 1024 * 1024 * 1024
        var url = URL(fileURLWithPath: path)
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
        }
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) else {
            return (Int(Int32.max), Int(Int32.max))
        }
        let total = values.volumeTotalCapacity.map { $0 / gigabyte } ?? Int(Int32.max)
        let available = values.volumeAvailableCapacityForImportantUsage.map { Int($0) / gigabyte } ?? Int(Int32.max)
        return (total, available)
    }

    static func getCaptureMouseForSubType(_: String, _ subtype: String?) -> Bool {
        subtype == QemuConstants.SUB_MAC_LEOPARD ||
            subtype == QemuConstants.SUB_MAC_TIGER ||
            subtype == QemuConstants.SUB_MAC_PANTHER ||
            subtype == QemuConstants.SUB_MAC_PUMA ||
            subtype == QemuConstants.SUB_MAC_CHEETAH ||
            subtype == QemuConstants.SUB_MAC_OS_9 ||
            subtype == QemuConstants.SUB_MAC_OS_8
    }

    static func computeDrivesTableSize(_ virtualMachine: VirtualMachine?) -> Int {
        var size = 0
        if let vm = virtualMachine {
            for drive in vm.drives {
                if drive.mediaType != QemuConstants.MEDIATYPE_EFI,
                   drive.mediaType != QemuConstants.MEDIATYPE_EFI_SECURE,
                   drive.mediaType != QemuConstants.MEDIATYPE_EFI_VARS,
                   drive.mediaType != QemuConstants.MEDIATYPE_EFI_SECURE_VARS,
                   drive.mediaType != QemuConstants.MEDIATYPE_OPENCORE,
                   drive.mediaType != QemuConstants.MEDIATYPE_NVRAM
                {
                    size += 1
                }
            }
        }
        return size
    }

    static func computeDrivesTableIndex(_ virtualMachine: VirtualMachine?, _ row: Int) -> Int {
        var counter = 0
        var iterationIndex = 0

        if let vm = virtualMachine {
            for drive in vm.drives {
                if iterationIndex > (row + counter) {
                    // end loop and return
                    return row + counter
                }
                if drive.mediaType == QemuConstants.MEDIATYPE_EFI || drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE || drive.mediaType == QemuConstants.MEDIATYPE_EFI_VARS || drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE_VARS || drive.mediaType == QemuConstants.MEDIATYPE_OPENCORE || drive.mediaType == QemuConstants.MEDIATYPE_NVRAM {
                    counter += 1
                }
                iterationIndex += 1
            }
        }
        return row + counter
    }

    static func computeNextDriveIndex(_ virtualMachine: VirtualMachine?, _ mediaType: String) -> Int {
        var index = 0
        if let vm = virtualMachine {
            for drive in vm.drives {
                // The index is after the last "-": media types like usb-cdrom contain one too
                if drive.mediaType == mediaType, let driveIndex = drive.name.split(separator: "-").last.flatMap({ Int($0) }) {
                    if driveIndex >= index {
                        index = driveIndex + 1
                    }
                }
            }
        }
        return index
    }

    static func getResolutionOnly(_ resolutionWithDepth: String) -> String {
        resolutionWithDepth.replacingOccurrences(of: "x32", with: "")
    }

    /// The resolutions that the UEFI firmware of Qemu VMs offers to OpenCore: with another one OpenCore, and so the guest,
    /// gets 1280x800. Tried with virtio-vga and apple-gfx-pci
    private static let FIRMWARE_RESOLUTIONS: Set<String> = [
        "640x480", "800x600", "1024x600", "1024x768", "1280x720", "1280x768", "1280x800", "1280x1024", "1440x900",
        "1600x1200", "1680x1050", "1920x1080", "1920x1200", "2560x1440",
    ]

    /// Whether an Intel macOS guest in Qemu, that only has the resolution that OpenCore gives it, can have this one. The
    /// firmware only has some (FIRMWARE_RESOLUTIONS). Without paravirtualization the guest draws in an emulated VGA,
    /// with a framebuffer of 8 MiB, and Qemu 11 with HVF on Intel aborts when it ends within a page of 4 KiB
    /// ("do_hv_vm_protect: assertion failed: (!(size & ~page_mask))"): width x height x 4 bytes must fill whole pages.
    /// Every resolution is supported by the other VMs.
    static func isResolutionSupported(_ resolution: String, by vm: VirtualMachine) -> Bool {
        guard QemuUtils.requiresOpenCore(vm), isQemuVirtualMachine(vm) else { return true }
        guard let dims = parseDimensions(resolution), FIRMWARE_RESOLUTIONS.contains("\(dims.width)x\(dims.height)") else { return false }
        if vm.enable3DAcceleration ?? true {
            return true
        }
        let bytes = dims.width * dims.height * 4
        return bytes <= 8 * 1024 * 1024 && bytes % 4096 == 0
    }

    /// Whether the resolution fits in the main screen of the Mac, which no VM may exceed
    static func fitsMainScreen(_ resolution: String) -> Bool {
        guard let dims = parseDimensions(resolution), let screen = parseDimensions(getMainScreenSize()) else { return false }
        return dims.width <= screen.width && dims.height <= screen.height
    }

    /// Whether the VM may have the resolution: it fits in the main screen, and the VM supports it
    static func isResolutionAllowed(_ resolution: String, by vm: VirtualMachine) -> Bool {
        fitsMainScreen(resolution) && isResolutionSupported(resolution, by: vm)
    }

    /// The resolution of the VM if it is allowed, or else the largest allowed one that fits in it (the largest allowed
    /// one at all if none fits)
    static func allowedResolution(for vm: VirtualMachine) -> String {
        if isResolutionAllowed(vm.displayResolution, by: vm) {
            return vm.displayResolution
        }
        let current = parseDimensions(vm.displayResolution) ?? (width: Int.max, height: Int.max)
        let allowed = QemuConstants.ALL_RESOLUTIONS.filter { isResolutionAllowed($0, by: vm) }.compactMap { resolution in
            parseDimensions(resolution).map { (resolution: resolution, width: $0.width, height: $0.height) }
        }
        let largest: ([(resolution: String, width: Int, height: Int)]) -> String? = { candidates in
            candidates.max { $0.width * $0.height < $1.width * $1.height }?.resolution
        }
        return largest(allowed.filter { $0.width <= current.width && $0.height <= current.height }) ?? largest(allowed) ?? vm.displayResolution
    }

    static func getResolutionElements(_ resolutionWithDepth: String) -> [Int] {
        let stringElements: [Substring] = resolutionWithDepth.split(separator: "x")
        var ret: [Int] = []
        ret.append(Int(stringElements[0])!)
        ret.append(Int(stringElements[1])!)

        return ret
    }

    static func getOriginElements(_ origin: String) -> [String] {
        let stringElements: [Substring] = origin.split(separator: ";")
        var ret: [String] = []
        ret.append(String(stringElements[0]))
        ret.append(String(stringElements[1]))

        return ret
    }

    static func isIpswInstallMediaProvided(_ installMedia: String) -> Bool {
        installMedia != "" && installMedia.hasSuffix(".ipsw")
    }

    static func isVirtualizationFrameworkPreferred(_ vm: VirtualMachine) -> Bool {
        Utils.isVirtualizationFrameworkPreferred(os: vm.os, subtype: vm.subtype, architecture: vm.architecture)
    }

    static func isVirtualizationFrameworkPreferred(os: String, subtype: String, architecture: String) -> Bool {
        if #available(macOS 13.0, *) {
            return (os == QemuConstants.OS_LINUX && Utils.hostArchitecture() == Utils.getMachineArchitecture(architecture)) || isMacVMWithOSVirtualizationFramework(os: os, subtype: subtype)
        }
        return isMacVMWithOSVirtualizationFramework(os: os, subtype: subtype)
    }

    static func isMacVMWithOSVirtualizationFramework(os: String, subtype: String) -> Bool {
        Utils.hostArchitecture() == QemuConstants.HOST_ARM64 && Utils.isMacVersionWithVirtualizationFramework(os: os, subtype: subtype)
    }

    static func isPauseSupported(_ vm: VirtualMachine) -> Bool {
        if #available(macOS 14.0, *) {
            return vm.type == MacMulatorConstants.APPLE_VM && vm.pauseSupported == true
        }
        return false
    }

    static func isMacVMSupportingParavirtualizedGraphics(_ vm: VirtualMachine) -> Bool {
        Utils.isVMAvailable(vm) && Utils.isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_BIG_SUR)
    }

    static func isTrackpadSupported(_ vm: VirtualMachine) -> Bool {
        vm.os == QemuConstants.OS_MAC && isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_VENTURA)
    }

    static func isMacKeyboardSupported(_ vm: VirtualMachine) -> Bool {
        vm.os == QemuConstants.OS_MAC && isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_SONOMA)
    }

    static func isAsifSupported(_ vm: VirtualMachine) -> Bool {
        if #available(macOS 26.0, *) {
            vm.type == MacMulatorConstants.APPLE_VM || vm.type == MacMulatorConstants.APPLE_TEMPLATE_VM
        } else {
            false
        }
    }

    static func areLiveSnapshotsSupported(_ vm: VirtualMachine) -> Bool {
        isPauseSupported(vm)
    }

    static func isVMTemplate(_ vm: VirtualMachine) -> Bool {
        vm.type == MacMulatorConstants.APPLE_TEMPLATE_VM || vm.type == MacMulatorConstants.QEMU_TEMPLATE_VM
    }

    static func isQemuVirtualMachine(_ vm: VirtualMachine) -> Bool {
        vm.type == nil || vm.type == MacMulatorConstants.QEMU_VM
    }

    /// Whether the linked drives of the VM can be merged with the template ones: QEMU relies on qemu-img,
    /// while Apple VMs need to attach ASIF images, which is only possible outside of the App Store sandbox.
    static func isFullCloneConversionSupported(_ vm: VirtualMachine) -> Bool {
        if vm.type == MacMulatorConstants.QEMU_VM {
            return true
        }
        #if !APPSTORE && arch(arm64)
            if #available(macOS 27.0, *) {
                return vm.type == MacMulatorConstants.APPLE_VM
            }
        #endif
        return false
    }

    /// Apple VMs can only be converted to templates starting from macOS 27.
    static func isTemplateConversionSupported(_ vm: VirtualMachine) -> Bool {
        if vm.type == MacMulatorConstants.QEMU_VM {
            return true
        }
        if vm.type == MacMulatorConstants.APPLE_VM, #available(macOS 27.0, *) {
            return true
        }
        return false
    }

    /// Layers a drive depends on, base first, ending with the drive itself. A linked clone converted to a template can
    /// be the backing drive of other linked clones, so the chain is followed through the VM bundles of the layers.
    static func backingChain(endingAt drivePath: String) -> [String] {
        let folder = (drivePath as NSString).deletingLastPathComponent
        if let data = FileManager.default.contents(atPath: folder + "/" + MacMulatorConstants.INFO_PLIST),
           let vm = try? PropertyListDecoder().decode(VirtualMachine.self, from: data)
        {
            VirtualMachine.setupPaths(vm, folder)
            if let parentPath = vm.drives.first(where: { $0.path == drivePath })?.backingPath, parentPath != drivePath {
                return backingChain(endingAt: parentPath) + [drivePath]
            }
        }
        return [drivePath]
    }

    static func isVMProvisioningSupported(_ vm: VirtualMachine) -> Bool {
        if #available(macOS 27.0, *) {
            return vm.type == MacMulatorConstants.APPLE_VM && isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_GOLDEN_GATE)
        }
        return false
    }

    static func isQemuForwardedNetworkSupported(_ vm: VirtualMachine) -> Bool {
        // Bridged and vmnet networks reach Qemu through a "-netdev dgram" card, which the ARM (versatilepb) and m68k (q800) VMs don't get
        ![QemuConstants.ARCH_ARM, QemuConstants.ARCH_68K].contains(vm.architecture)
    }

    static func isVmnetSupported(_: VirtualMachine) -> Bool {
        isVmnetSupportedOnHost()
    }

    static func isVmnetSupportedOnHost() -> Bool {
        if #available(macOS 26.0, *) {
            true
        } else {
            false
        }
    }

    static func isQemuImgSupported(_ vm: VirtualMachine) -> Bool {
        isQemuImgSupported(atPath: QemuUtils.getQemuPath(for: vm))
    }

    static func isQemuImgSupported(atPath qemuPath: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: qemuPath + "/" + QemuConstants.QEMU_IMG)
    }

    /// The formats a VM can use directly are imported without qemu-img (a copy, or diskutil from RAW to ASIF); the others are converted by qemu-img
    static func getDirectlyImportableDiskFormats(_ vm: VirtualMachine) -> [String] {
        guard vm.type == MacMulatorConstants.APPLE_VM else {
            return [QemuConstants.FORMAT_RAW, QemuConstants.FORMAT_QCOW2]
        }
        return isAsifSupported(vm) ? [QemuConstants.FORMAT_RAW, QemuConstants.FORMAT_ASIF] : [QemuConstants.FORMAT_RAW]
    }

    static func isDiskImageImportSupported(_ details: DiskImageDetails, _ vm: VirtualMachine) -> Bool {
        if getDirectlyImportableDiskFormats(vm).contains(details.format), !details.hasBackingFile {
            return true
        }
        // qemu-img does not convert ASIF images
        return details.format != QemuConstants.FORMAT_ASIF && isQemuImgSupported(vm)
    }

    static func isCaptureMouseHotPlugNeeded(_ vm: VirtualMachine) -> Bool {
        // The arm64 virt machine has only the USB tablet, which takes no relative motion; the PC and Mac machines have a PS/2 or ADB mouse
        isQemuVirtualMachine(vm) && vm.qemuCommand == nil && vm.architecture == QemuConstants.ARCH_ARM64
    }

    static func isUSBImageAttachSupported(_ vm: VirtualMachine) -> Bool {
        if vm.type == MacMulatorConstants.APPLE_VM {
            if #available(macOS 15.0, *) {
                return true
            }
            return false
        }
        // Images go on the USB controller, which only these Qemu VMs get; a custom command line has no MacMulator drives
        let architectures = [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64]
        return vm.type == MacMulatorConstants.QEMU_VM && vm.qemuCommand == nil && architectures.contains(vm.architecture)
    }

    static func isVirtFSSupported(_ vm: VirtualMachine) -> Bool {
        // Windows and macOS have no 9p driver, and the 9p device needs a PCI bus, which the ARM (versatilepb) and m68k (q800) VMs lack
        vm.qemuCommand == nil && vm.os != QemuConstants.OS_WIN && vm.os != QemuConstants.OS_MAC && isGuestAgentSupported(vm)
    }

    static func isRtcInLocalTime(_ vm: VirtualMachine) -> Bool {
        // Windows and the PowerPC and 68k Mac systems keep the hardware clock in local time, Linux and the others in UTC
        vm.os == QemuConstants.OS_WIN || vm.os == QemuConstants.OS_MAC && [QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64, QemuConstants.ARCH_68K].contains(vm.architecture)
    }

    static func virtFSSharesLimit(_ vm: VirtualMachine) -> Int? {
        [QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64].contains(vm.architecture) ? nil : QemuUtils.virtFSPinnedSlots.count
    }

    static func sharedFoldersLimit(_ vm: VirtualMachine) -> Int? {
        sharedFoldersBackend(vm) == .virtFS ? virtFSSharesLimit(vm) : nil
    }

    static func isSharedFoldersLimitReached(_ vm: VirtualMachine, window: NSWindow?) -> Bool {
        guard let limit = sharedFoldersLimit(vm), (vm.sharedFolders?.count ?? 0) >= limit else { return false }
        showAlert(window: window, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerSharedFolders.limitReached", comment: ""), limit), virtualMachine: vm)
        return true
    }

    static func isGuestAgentSupported(_ vm: VirtualMachine) -> Bool {
        // The guest agent channel needs a virtio serial controller on a PCI bus, which the ARM (versatilepb) and m68k (q800) VMs lack
        isQemuVirtualMachine(vm) && [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64, QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64].contains(vm.architecture)
    }

    /// Qemu VMs get the sensors of the Mac on a virtio serial port, which the MacMulator Tools of Linux, Windows and macOS read
    static func isHostSensorsSupported(_ vm: VirtualMachine) -> Bool {
        vm.qemuCommand == nil && ([QemuConstants.OS_LINUX, QemuConstants.OS_WIN].contains(vm.os) || isIntelMacGuestWithTools(vm)) && isGuestAgentSupported(vm) && HostSensorsPublisher.isEnabled
    }

    static func isMacMulatorToolsSupported(_ vm: VirtualMachine) -> Bool {
        if vm.type == MacMulatorConstants.APPLE_VM {
            // Every macOS of Apple VMs (Monterey and later) gets the battery and the sensors; the clipboard needs macOS 15
            return [QemuConstants.OS_LINUX, QemuConstants.OS_MAC].contains(vm.os) && isUSBImageAttachSupported(vm)
        }
        if vm.os == QemuConstants.OS_WIN, !isWindowsSupportedByMacMulatorTools(vm) {
            return false
        }
        // In Intel macOS guests of Qemu the tools only bring the sensors of the Mac
        return ([QemuConstants.OS_WIN, QemuConstants.OS_LINUX].contains(vm.os) || isIntelMacGuestWithTools(vm)) && isQemuVirtualMachine(vm) && isUSBImageAttachSupported(vm)
    }

    /// Windows versions whose drivers are not in MacMulator Tools: its installer stops before Windows XP, and finds
    /// no drivers for Vista (see guest-tools/windows/macmulator-tools.nsis)
    private static let WINDOWS_WITHOUT_MACMULATOR_TOOLS = [
        QemuConstants.SUB_WINDOWS_1, QemuConstants.SUB_WINDOWS_2, QemuConstants.SUB_WINDOWS_3,
        QemuConstants.SUB_WINDOWS_95, QemuConstants.SUB_WINDOWS_98, QemuConstants.SUB_WINDOWS_ME,
        QemuConstants.SUB_WINDOWS_NT, QemuConstants.SUB_WINDOWS_2000, QemuConstants.SUB_WINDOWS_VISTA,
    ]

    private static func isWindowsSupportedByMacMulatorTools(_ vm: VirtualMachine) -> Bool {
        if WINDOWS_WITHOUT_MACMULATOR_TOOLS.contains(vm.subtype) {
            return false
        }
        // The installer refuses the 64 bit edition of Windows XP
        return !(vm.subtype == QemuConstants.SUB_WINDOWS_XP && vm.architecture == QemuConstants.ARCH_X64)
    }

    static func isCloudInitSupported(_ vm: VirtualMachine) -> Bool {
        vm.os == QemuConstants.OS_LINUX &&
            [QemuConstants.ARCH_X64, QemuConstants.ARCH_X86, QemuConstants.ARCH_ARM64].contains(vm.architecture)
    }

    static func isSharedFoldersSupported(_ vm: VirtualMachine) -> Bool {
        if vm.type == MacMulatorConstants.APPLE_VM {
            // macOS 12 hosts run only Monterey guests, which can't mount VirtioFS shares, and no Linux guests
            if #available(macOS 13.0, *) {
                return true
            }
            return false
        }
        return vm.type == MacMulatorConstants.QEMU_VM
    }

    static func isVirtioFSSupported(_ vm: VirtualMachine) -> Bool {
        // macOS guests mount VirtioFS shares from macOS 13
        isSharedFoldersSupported(vm) && vm.type == MacMulatorConstants.APPLE_VM && (vm.os != QemuConstants.OS_MAC || isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_VENTURA))
    }

    static func isRosettaSupported(_ vm: VirtualMachine) -> Bool {
        guard [MacMulatorConstants.APPLE_VM, MacMulatorConstants.APPLE_TEMPLATE_VM].contains(vm.type), vm.os == QemuConstants.OS_LINUX else {
            return false
        }
        // On macOS 13 Rosetta does not handle the preserve-argv[0] binfmt flag that MacMulator Tools registers it with
        #if arch(arm64)
            if #available(macOS 14.0, *) {
                return VZLinuxRosettaDirectoryShare.availability != .notSupported
            }
        #endif
        return false
    }

    /// From macOS 27 the x86_64 translation for Linux VMs is part of the system, so it needs no Rosetta installation
    static func isRosettaEnabledByDefault() -> Bool {
        if #available(macOS 27.0, *) {
            true
        } else {
            false
        }
    }

    static func isSharedFoldersLiveEditSupported(_ vm: VirtualMachine) -> Bool {
        [.spice, .virtioFS].contains(sharedFoldersBackend(vm))
    }

    static func sharedFoldersBackend(_ vm: VirtualMachine) -> SharedFoldersBackend {
        if vm.type == MacMulatorConstants.APPLE_VM {
            return isVirtioFSSupported(vm) ? .virtioFS : .none
        }
        // The SPICE WebDAV server runs in the MacMulator viewer, and macOS guests have no SPICE WebDAV daemon
        if QemuUtils.isSpiceDisplayEnabled(vm), !isHeadless(vm), vm.os != QemuConstants.OS_MAC {
            return .spice
        }
        if isVirtFSSupported(vm) {
            return .virtFS
        }
        return .none
    }

    static func getUnavailabilityMessage(_ vm: VirtualMachine) -> String {
        if isUnsupportedMacGuest(vm) {
            return NSLocalizedString("Utils.qemuMacGuestsNotSupported", comment: "")
        } else if Utils.findMainDrive(vm.drives)?.format == QemuConstants.FORMAT_ASIF, !isAsifSupported(vm) {
            return NSLocalizedString("Utils.asifNotSupported", comment: "")
        } else if #available(macOS 13.0, *) {
            let hostArchitecture = Utils.hostArchitecture()
            let vmArchitecture = Utils.getMachineArchitecture(vm.architecture)
            if hostArchitecture != vmArchitecture {
                return String(format: NSLocalizedString("Utils.hostArchitectureNotGood", comment: ""), Utils.describeArchitecture(vmArchitecture), Utils.describeArchitecture(hostArchitecture))
            } else if Utils.hostArchitecture() != QemuConstants.HOST_ARM64, isMacVersionWithVirtualizationFramework(os: vm.os, subtype: vm.subtype) {
                return NSLocalizedString("Utils.appleSiliconOnly", comment: "")
            } else {
                return NSLocalizedString("Utils.virtualizationNotSupported", comment: "")
            }
        } else {
            if vm.os == QemuConstants.OS_LINUX {
                return NSLocalizedString("Utils.linuxMonterey", comment: "")
            } else if Utils.hostArchitecture() != QemuConstants.HOST_ARM64, isMacVersionWithVirtualizationFramework(os: vm.os, subtype: vm.subtype) {
                return NSLocalizedString("Utils.appleSiliconOnly", comment: "")
            } else {
                return NSLocalizedString("Utils.virtualizationNotSupported", comment: "")
            }
        }
    }

    static func getHostMacOSVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        switch (version.majorVersion, version.minorVersion) {
        case (27, _):
            return QemuConstants.DESC_MAC_GOLDEN_GATE
        case (26, _):
            return QemuConstants.DESC_MAC_TAHOE
        case (15, _):
            return QemuConstants.DESC_MAC_SEQUOIA
        case (14, _):
            return QemuConstants.DESC_MAC_SONOMA
        case (13, _):
            return QemuConstants.DESC_MAC_VENTURA
        case (12, _):
            return QemuConstants.DESC_MAC_MONTEREY
        case (11, _):
            return QemuConstants.DESC_MAC_BIG_SUR
        case (10, 15):
            return QemuConstants.DESC_MAC_CATALINA
        case (10, 14):
            return QemuConstants.DESC_MAC_MOJAVE
        case (10, 13):
            return QemuConstants.DESC_MAC_HIGH_SIERRA
        default:
            return "N/A"
        }
    }

    static func getPreferredArchitecture() -> String {
        #if arch(arm64)
            return QemuConstants.ARCH_ARM64
        #else
            return QemuConstants.ARCH_X64
        #endif
    }

    static func getHostCPU() -> String {
        #if arch(arm64)
            return QemuConstants.CPU_HOST
        #else
            return QemuConstants.CPU_HOST_PDPE_1GB
        #endif
    }

    static func getPreferredMachineType() -> String {
        #if arch(arm64)
            return QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM
        #else
            return QemuConstants.MACHINE_TYPE_Q35
        #endif
    }

    static func getWindows11CPU() -> String {
        #if arch(arm64)
            return QemuConstants.CPU_HOST
        #else
            return QemuConstants.CPU_SKYLAKE_CLIENT
        #endif
    }

    static func getPreferredNetworkCard() -> String {
        #if arch(arm64)
            return QemuConstants.NETWORK_VIRTIO_NET_PCI
        #else
            return QemuConstants.NETWORK_E1000
        #endif
    }

    static func getPreferredVideoCard() -> String {
        #if arch(arm64)
            return QemuConstants.VGA_RAMFB
        #else
            return QemuConstants.VGA_VIRTIO_GPU
        #endif
    }

    static func setControlsEnabled(_ enabled: Bool, in view: NSView) {
        for subview in view.subviews {
            if let control = subview as? NSControl {
                control.isEnabled = enabled
            }
            setControlsEnabled(enabled, in: subview)
        }
    }

    static func workspaceVirtualMachines() -> [VirtualMachine] {
        guard Thread.isMainThread else {
            return DispatchQueue.main.sync { workspaceVirtualMachines() }
        }
        return (NSApp.delegate as? AppDelegate)?.rootController?.virtualMachines ?? []
    }

    static func freeHostPort(preferred: [Int32], fallbackStart: Int32, excluding excludedPorts: Set<Int32> = []) -> Int32? {
        let mappedPorts = Set(workspaceVirtualMachines().flatMap { $0.portMappings ?? [] }.map(\.hostPort))

        // Taken after reading the workspace, which may wait for the main thread
        assignedHostPortsLock.lock()
        defer { assignedHostPortsLock.unlock() }

        // Ports handed out earlier in this session count as taken: clones are registered asynchronously,
        // so the VMs that received them may not be in the workspace list yet
        let takenPorts = mappedPorts.union(assignedHostPorts).union(excludedPorts)
        let ports = MacMulatorConstants.ASSIGNABLE_HOST_PORTS
        let isFree = { (port: Int32) in ports.contains(port) && !takenPorts.contains(port) && !isHostPortInUse(port) }

        // From the start port up to the last one, then from the first one: ports below 1024 need root to be bound
        let start = min(max(fallbackStart, ports.lowerBound), ports.upperBound)
        guard let port = preferred.first(where: isFree) ?? (start ... ports.upperBound).first(where: isFree) ?? (ports.lowerBound ..< start).first(where: isFree) else {
            return nil
        }
        assignedHostPorts.insert(port)
        return port
    }

    static func freeHostPort(forVMPort vmPort: Int32, currentHostPort: Int32? = nil, excluding excludedPorts: Set<Int32> = []) -> Int32? {
        switch vmPort {
        case 22:
            freeHostPort(preferred: (2 ... 9).map { Int32($0) * 1100 + 22 }, fallbackStart: 2223, excluding: excludedPorts)
        case 3389:
            freeHostPort(preferred: (1 ... 6).map { Int32($0) * 10000 + 3389 }, fallbackStart: 3390, excluding: excludedPorts)
        default:
            freeHostPort(preferred: [], fallbackStart: (currentHostPort ?? 10000) + 1, excluding: excludedPorts)
        }
    }

    static func defaultPortMappings(os: String) -> [PortMapping] {
        switch os {
        case QemuConstants.OS_MAC, QemuConstants.OS_LINUX:
            freeHostPort(forVMPort: 22).map { [PortMapping(name: NSLocalizedString("VirtualMachine.sshPortMapping", comment: ""), vmPort: 22, hostPort: $0)] } ?? []
        case QemuConstants.OS_WIN:
            freeHostPort(forVMPort: 3389).map { [PortMapping(name: NSLocalizedString("VirtualMachine.rdpPortMapping", comment: ""), vmPort: 3389, hostPort: $0)] } ?? []
        default:
            []
        }
    }

    static func pendingPortMappingChangeMessage(_ vm: VirtualMachine) -> String? {
        if #available(macOS 26.0, *), vm.usesVmnetNetwork {
            guard let network = VmnetNetwork.effectiveNetwork(withId: vm.vmnetNetworkId), network.supportsPortForwarding else { return nil }

            // vmnet takes the forwarding rules when the network is created, and keeps them while any VM uses it
            let runningIds = VmnetNetworkManager.shared.runningVirtualMachineIds(on: network)
            let runningNames = workspaceVirtualMachines().filter { runningIds.contains($0.id) }.map(\.displayName)
            guard !runningNames.isEmpty else { return nil }
            return String(format: NSLocalizedString("Utils.portMappingsNetworkRunning", comment: ""), network.name, runningNames.joined(separator: ", "), vm.displayName)
        }
        // Qemu takes the user mode port mappings on its command line
        if isQemuVirtualMachine(vm), vm.isNetworkEnabled, (vm.networkMode ?? QemuConstants.NETWORK_MODE_USER) == QemuConstants.NETWORK_MODE_USER,
           (NSApp.delegate as? AppDelegate)?.rootController?.isVMRunning(vm) == true
        {
            return String(format: NSLocalizedString("Utils.portMappingsVMRunning", comment: ""), vm.displayName)
        }
        return nil
    }

    static func reassignConflictingHostPorts(_ vm: VirtualMachine) {
        var takenPorts = Set(workspaceVirtualMachines().filter { $0.id != vm.id }.flatMap { $0.portMappings ?? [] }.map(\.hostPort))
        for mapping in vm.portMappings ?? [] {
            if takenPorts.contains(mapping.hostPort), let freePort = freeHostPort(forVMPort: mapping.vmPort, currentHostPort: mapping.hostPort, excluding: takenPorts) {
                mapping.hostPort = freePort
            }
            takenPorts.insert(mapping.hostPort)
        }
    }

    static func hostAddressForGuest(_ vm: VirtualMachine) -> String? {
        guard vm.isNetworkEnabled else { return nil }
        switch vm.networkMode ?? QemuConstants.NETWORK_MODE_USER {
        case QemuConstants.NETWORK_MODE_BRIDGED:
            // On a bridged network the VM reaches the Mac at the Mac's own address on the bridged interface
            let interfaces = VZBridgedNetworkInterface.networkInterfaces
            guard let interface = (interfaces.first { $0.identifier == vm.physicalBridgeNetworkDevice } ?? interfaces.first)?.identifier else { return nil }
            return hostIPv4Address(ofInterface: interface)
        case QemuConstants.NETWORK_MODE_VMNET:
            // vmnet gives the Mac the first address of the subnet; an isolated network doesn't reach the Mac
            guard let network = VmnetNetwork.effectiveNetwork(withId: vm.vmnetNetworkId), network.mode != .isolated, let (subnetAddress, _) = VmnetNetwork.parseSubnet(network.subnet) else { return nil }
            return String(cString: inet_ntoa(in_addr(s_addr: (subnetAddress + 1).bigEndian)))
        default:
            return QemuConstants.USER_NETWORK_HOST_ADDRESS
        }
    }

    static func hostIPv4Address(ofInterface interfaceName: String) -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        for pointer in sequence(first: firstInterface, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard String(cString: entry.ifa_name) == interfaceName, let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) }
        }
        return nil
    }

    static func hostInterfaceSubnets(excludingAddresses excludedAddresses: Set<UInt32> = []) -> [(interface: String, subnet: String)] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }

        var subnets: [(interface: String, subnet: String)] = []
        for pointer in sequence(first: firstInterface, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let name = String(cString: entry.ifa_name)
            guard let address = entry.ifa_addr, let netmask = entry.ifa_netmask, address.pointee.sa_family == sa_family_t(AF_INET), !name.hasPrefix("lo") else { continue }

            let ipAddress = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            guard mask != 0, ipAddress >> 16 != 0xA9FE, !excludedAddresses.contains(ipAddress) else { continue }

            let networkAddress = String(cString: inet_ntoa(in_addr(s_addr: (ipAddress & mask).bigEndian)))
            subnets.append((name, networkAddress + "/" + String(mask.nonzeroBitCount)))
        }
        return subnets
    }

    static func isHostPortInUse(_ port: Int32) -> Bool {
        let socketDescriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard socketDescriptor >= 0 else { return false }
        defer { close(socketDescriptor) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(truncatingIfNeeded: port)).bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socketDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        // Only a port already bound counts: other failures (e.g. the sandbox) don't tell whether it's free
        return result != 0 && errno == EADDRINUSE
    }

    static func random(digits: Int32) -> Int32 {
        var number = String()
        for _ in 1 ... digits {
            number += "\(Int.random(in: 1 ... 9))"
        }
        return Int32(number) ?? 0
    }

    static func random(digits: Int, suffix: Int32) -> Int32 {
        var number = String()
        for _ in 1 ... digits {
            number += "\(Int.random(in: 1 ... 9))"
        }
        number += String(suffix)
        return Int32(number) ?? 0
    }

    static func computeTimeRemaining(startTime: Int64, progress: Double) -> String {
        if progress > 0 {
            let currentTime = Int64(Date().timeIntervalSince1970)

            let timeDelta = Double(currentTime - startTime)
            let factor = timeDelta / progress
            let totalTime = 100.0 * factor
            let remainingTime = totalTime - timeDelta

            return formatTime(remainingTime)
        } else {
            return formatTime(0)
        }
    }

    static func formatTime(_ secs: Double) -> String {
        if Int(secs) == 1 {
            return String(Int(secs)) + " " + NSLocalizedString("Utils.second", comment: "")
        } else if secs < 40 {
            return String(Int(secs)) + " " + NSLocalizedString("Utils.seconds", comment: "")
        } else if secs < 60 {
            return NSLocalizedString("Utils.lessThanAMinute", comment: "")
        } else if secs == 60 {
            let minutes = Int(secs / 60)
            return String(Int(minutes)) + " " + NSLocalizedString("Utils.minute", comment: "")
        } else if secs < (60 * 3) {
            let minutes = Int(secs / 60)
            let seconds = Int(secs.truncatingRemainder(dividingBy: 60) / 10) * 10

            if seconds > 0, minutes > 1 {
                return String(minutes) + " " + NSLocalizedString("Utils.minutes", comment: "") + ", " + String(seconds) + " " + NSLocalizedString("Utils.seconds", comment: "")
            } else if seconds > 0, minutes == 1 {
                return String(minutes) + " " + NSLocalizedString("Utils.minute", comment: "") + ", " + String(seconds) + " " + NSLocalizedString("Utils.seconds", comment: "")
            } else if seconds == 1, minutes == 1 {
                return String(minutes) + " " + NSLocalizedString("Utils.minute", comment: "") + ", " + String(seconds) + " " + NSLocalizedString("Utils.second", comment: "")
            } else if minutes > 1 {
                return String(minutes) + " " + NSLocalizedString("Utils.minutes", comment: "")
            } else {
                return String(minutes) + " " + NSLocalizedString("Utils.minute", comment: "")
            }
        } else if secs < 3600 {
            let minutes = Int(secs / 60)
            return String(minutes) + " " + NSLocalizedString("Utils.minutes", comment: "")
        } else {
            let hours = Int(secs / 3600)
            let minutes = Int(secs.truncatingRemainder(dividingBy: 3600) / 60)
            let hoursText = String(hours) + " " + (hours == 1 ? NSLocalizedString("Utils.hour", comment: "") : NSLocalizedString("Utils.hours", comment: ""))

            if minutes > 0 {
                return hoursText + ", " + String(minutes) + " " + (minutes == 1 ? NSLocalizedString("Utils.minute", comment: "") : NSLocalizedString("Utils.minutes", comment: ""))
            }
            return hoursText
        }
    }

    static func isVMAvailable(_ vm: VirtualMachine) -> Bool {
        // iPod touch guests are no longer supported, but VMs created by older versions may still exist
        if vm.os == QemuConstants.OS_IOS || isUnsupportedMacGuest(vm) {
            return false
        }
        return if vm.type == nil || vm.type == MacMulatorConstants.QEMU_VM {
            if vm.subtype == QemuConstants.SUB_WINDOWS_11 {
                QemuUtils.isBinaryAvailable(vm.architecture, QemuUtils.getQemuPath(for: vm)) && QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath(for: vm))?.hasSwtpmBinary == true
            } else {
                QemuUtils.isBinaryAvailable(vm.architecture, QemuUtils.getQemuPath(for: vm))
            }
        } else {
            if isVirtualizationFrameworkPreferred(vm) {
                Utils.findMainDrive(vm.drives)?.format != QemuConstants.FORMAT_ASIF || isAsifSupported(vm)
            } else {
                false
            }
        }
    }

    static func computeVMPath(vmName: String) -> String {
        let path = getParentDir(WorkspaceState.shared.filePath)
        return path + "/" + vmName + "." + MacMulatorConstants.VM_EXTENSION
    }

    static func truncateString(_ string: String, _ length: Int) -> String {
        if string.count <= length {
            string
        } else {
            string.prefix(length) + "..."
        }
    }

    static func isVMBundle(_ path: String) -> Bool {
        guard path.hasSuffix("." + MacMulatorConstants.VM_EXTENSION) else {
            return false
        }
        do {
            return try FileManager.default.contentsOfDirectory(atPath: path).contains(MacMulatorConstants.INFO_PLIST)
        } catch {
            print(String(format: NSLocalizedString("AppDelegate.errorReading", comment: ""), path, error.localizedDescription))
            return false
        }
    }

    static func isVHDXImage(_ path: String) -> Bool {
        // Case insensitive check for vhdx extension
        path.uppercased().hasSuffix("." + QemuConstants.FORMAT_VHDX.uppercased())
    }

    static func isFullFeaturedMacOSVM(_ vm: VirtualMachine) -> Bool {
        if #available(macOS 13.0, *) {
            Utils.isVMAvailable(vm) && Utils.isMacVMWithOSVirtualizationFramework(os: vm.os, subtype: vm.subtype)
        } else {
            false
        }
    }

    static func isParallelsExportSupported(_ vm: VirtualMachine) -> Bool {
        #if arch(arm64)
            // Only Apple VMs are exported as a macvm: templates and Intel macOS guests of QEMU are not
            if vm.type == MacMulatorConstants.APPLE_VM, isFullFeaturedMacOSVM(vm) {
                return true
            }
        #endif
        // The disks are converted by qemu-img
        guard !vm.hasLinkedDrives, isQemuImgSupported(vm) else {
            return false
        }
        // Parallels runs guests of the same architecture as the Mac, and macOS only on Intel: the disk goes without OpenCore.
        // Windows on ARM hangs at boot on the Parallels video adapter (issue #236)
        if isQemuVirtualMachine(vm) {
            let isWindowsOnARM = vm.os == QemuConstants.OS_WIN && vm.architecture == QemuConstants.ARCH_ARM64
            return (vm.os != QemuConstants.OS_MAC || vm.architecture == QemuConstants.ARCH_X64) && !isWindowsOnARM && vm.architecture == getPreferredArchitecture()
        }
        return vm.type == MacMulatorConstants.APPLE_VM && vm.os == QemuConstants.OS_LINUX
    }

    static func isUTMExportSupported(_ vm: VirtualMachine) -> Bool {
        guard !vm.hasLinkedDrives else {
            return false
        }
        if vm.type == MacMulatorConstants.QEMU_VM {
            return UTMQemuConfiguration.ARCHITECTURES.contains { $0.macMulator == vm.architecture }
        }
        guard vm.type == MacMulatorConstants.APPLE_VM else {
            return false
        }
        return isFullFeaturedMacOSVM(vm) || (vm.os == QemuConstants.OS_LINUX && isVMAvailable(vm))
    }

    static func removeUnexistingDrives(_ virtualMachine: VirtualMachine) {
        if let window = NSApp.mainWindow {
            for drive in virtualMachine.drives {
                if !Utils.driveExists(drive) {
                    Utils.showPrompt(window: window, style: NSAlert.Style.warning, message: String(format: NSLocalizedString("Utils.unexistingDrive", comment: ""), drive.path), completionHandler: {
                        response in if response.rawValue == Utils.ALERT_RESP_OK {
                            // Several drives can have the same name (e.g. usb-0)
                            if let index = virtualMachine.drives.firstIndex(where: { $0 === drive }) {
                                virtualMachine.drives.remove(at: index)
                                virtualMachine.writeToPlist()
                            }
                        }
                    }, virtualMachine: virtualMachine)
                }
            }
        }
    }

    static func sortDrives(_ virtualMachine: VirtualMachine) {
        let order = [QemuConstants.MEDIATYPE_EFI, QemuConstants.MEDIATYPE_EFI_SECURE, QemuConstants.MEDIATYPE_EFI_VARS, QemuConstants.MEDIATYPE_EFI_SECURE_VARS, QemuConstants.MEDIATYPE_OPENCORE, QemuConstants.MEDIATYPE_DISK, QemuConstants.MEDIATYPE_NVME, QemuConstants.MEDIATYPE_CDROM]

        let sortedDrives = virtualMachine.drives.sorted {
            let firstIndex = order.firstIndex(of: $0.mediaType) ?? Int.max
            let secondIndex = order.firstIndex(of: $1.mediaType) ?? Int.max
            return firstIndex < secondIndex
        }

        virtualMachine.drives = sortedDrives
    }

    static func getMainScreenSize() -> String {
        if #available(macOS 12, *) {
            let topInset = NSScreen.main!.safeAreaInsets.top > 0 ? NSApplication.shared.mainMenu!.menuBarHeight : 0
            return String(format: "%dx%d", Int32(NSScreen.main!.frame.size.width), Int32(NSScreen.main!.frame.size.height - topInset))
        } else {
            return String(format: "%dx%d", Int32(NSScreen.main!.frame.size.width), Int32(NSScreen.main!.frame.size.height))
        }
    }

    static func getMainScreenSizeDesc() -> String {
        if #available(macOS 12, *) {
            let topInset = NSScreen.main!.safeAreaInsets.top > 0 ? NSApplication.shared.mainMenu!.menuBarHeight : 0
            return String(format: NSLocalizedString("Utils.macMainScreen", comment: ""), Int32(NSScreen.main!.frame.size.width), Int32(NSScreen.main!.frame.size.height - topInset))
        } else {
            return String(format: NSLocalizedString("Utils.macMainScreen", comment: ""), Int32(NSScreen.main!.frame.size.width), Int32(NSScreen.main!.frame.size.height))
        }
    }

    static func getCustomScreenSizeDesc(width: Int, heigh: Int) -> String {
        String(format: NSLocalizedString("Utils.lastUsed", comment: ""), width, heigh)
    }

    static func convertDeviceToGLVariant(_ videoDevice: String) -> String {
        if videoDevice == QemuConstants.VGA_VIRTIO_GPU {
            QemuConstants.VGA_VIRTIO_GPU_GL
        } else if videoDevice == QemuConstants.VGA_VIRTIO_GPU_DEVICE {
            QemuConstants.VGA_VIRTIO_GPU_GL_DEVICE
        } else if videoDevice == QemuConstants.VGA_VIRTIO {
            QemuConstants.VGA_VIRTIO_GL
        } else {
            videoDevice
        }
    }

    static func getAvailableResolutions() -> [String] {
        let mainScreen = getMainScreenSize()

        guard let mainDims = parseDimensions(mainScreen) else {
            return [mainScreen] + QemuConstants.ALL_RESOLUTIONS
        }

        let filtered = QemuConstants.ALL_RESOLUTIONS.filter { res in
            guard let dims = parseDimensions(res) else { return false }
            return dims.width <= mainDims.width && dims.height <= mainDims.height
        }

        return filtered
    }

    /// The resolutions offered for the VM: the ones that fit in the main screen and that it supports
    static func getAvailableResolutions(for vm: VirtualMachine) -> [String] {
        getAvailableResolutions().filter { isResolutionAllowed($0, by: vm) }
    }

    static func getAvailableResolutionsDesc() -> [String: String] {
        let mainScreen = Utils.getMainScreenSize()

        guard let mainDims = parseDimensions(mainScreen) else {
            return QemuConstants.ALL_RESOLUTIONS_DESC
        }

        return QemuConstants.ALL_RESOLUTIONS_DESC.filter { key, _ in
            guard let dims = parseDimensions(key) else { return false }
            return dims.width <= mainDims.width && dims.height <= mainDims.height
        }
    }

    static func buildParavirtualizedVgaString(displayResolution: String) -> String {
        func toDisplayMode(_ res: String) -> String {
            guard let dims = parseDimensions(res) else { return res }
            return "\(dims.width)x\(dims.height)@60"
        }

        var modes: [String] = []
        var seen = Set<String>()

        let first = toDisplayMode(displayResolution)
        modes.append(first)
        seen.insert(first)

        for res in getAvailableResolutions() {
            let mode = toDisplayMode(res)
            if !seen.contains(mode) {
                modes.append(mode)
                seen.insert(mode)
            }
        }

        let modesJSON = modes.map { "\"\($0)\"" }.joined(separator: ",")
        let json = "{\"driver\":\"apple-gfx-pci\",\"display-modes\":[\(modesJSON)]}"
        return "'\(json)' -vga none"
    }

    static func createDummyRunnerForStoppedVM(_ vm: VirtualMachine) -> VirtualMachineRunner {
        VirtualMachineRunnerFactory().create(vm: vm)
    }

    private static func sshKnownHostsFile(for vm: VirtualMachine) -> String? {
        guard let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let directory = applicationSupport.appendingPathComponent("MacMulator/known_hosts", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return directory.appendingPathComponent(String(stableHash(vm.path), radix: 16)).path
    }

    private static func supportedSSHAlgorithms(_ query: String) -> Set<String> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = ["-Q", query]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return []
        }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        return Set(output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
    }

    private static func toDecimalWithAutoLocale(_ string: String) -> Decimal? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale.current

        if let number = formatter.number(from: string) {
            return number.decimalValue
        }

        return nil
    }

    static func parseDimensions(_ res: String) -> (width: Int, height: Int)? {
        let parts = res
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }

        guard parts.count >= 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func driveExists(_ drive: VirtualDrive) -> Bool {
        if drive.mediaType == QemuConstants.MEDIATYPE_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_USB || drive.mediaType == QemuConstants.MEDIATYPE_IPSW {
            let filemanager = FileManager.default
            return filemanager.fileExists(atPath: drive.path)
        }
        return true
    }

    private static func getProfile(_ os: String, _ subtype: String?) -> GuestOSProfile? {
        VmDefaults.guestOSProfiles.first { $0.os == os && $0.subtype == subtype }
    }

    /// VirtualSMC, in the OpenCore image, gives the sensors of the Mac to the apps of the guest. It turns itself off when it finds the SMC of Qemu,
    /// so these guests must not have that one. It needs macOS Big Sur: older guests keep the SMC of Qemu.
    static func isVirtualSMCUsed(os: String, subtype: String) -> Bool {
        os == QemuConstants.OS_MAC && isMacVersionGreaterOrEqualThan(subtype: subtype, target: QemuConstants.SUB_MAC_BIG_SUR)
    }

    /// The tools of macOS are built for Monterey: older Intel guests cannot run them
    private static func isIntelMacGuestWithTools(_ vm: VirtualMachine) -> Bool {
        vm.os == QemuConstants.OS_MAC && vm.architecture == QemuConstants.ARCH_X64
            && isMacVersionGreaterOrEqualThan(subtype: vm.subtype, target: QemuConstants.SUB_MAC_MONTEREY)
    }

    private static func isMacVersionWithVirtualizationFramework(os: String, subtype: String) -> Bool {
        os == QemuConstants.OS_MAC && isMacVersionGreaterOrEqualThan(subtype: subtype, target: QemuConstants.SUB_MAC_MONTEREY)
    }

    private static func isMacVersionGreaterOrEqualThan(subtype: String, target: String) -> Bool {
        let version = QemuConstants.ALL_MAC_VERSIONS.firstIndex(of: subtype)
        let targetVersion = QemuConstants.ALL_MAC_VERSIONS.firstIndex(of: target)

        if let version, let targetVersion {
            return version >= targetVersion
        } else {
            return false
        }
    }
}
