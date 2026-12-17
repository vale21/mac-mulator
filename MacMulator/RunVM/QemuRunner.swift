//
//  QemuRunner.swift
//  MacMulator
//
//  Created by Vale on 03/02/21.
//

import Cocoa
import Virtualization

class QemuRunner: VirtualMachineRunner, LiveUSBImageAttaching, MacMulatorToolsVersionReporting {
    let shell = Shell()
    let qemuPath: String
    let managedVm: VirtualMachine

    private var bridgedForwarder: VmnetBridgedForwarder?
    private var tpmShell: Shell?
    private let startup = DispatchGroup()
    private var liveAttachedImagePaths = Set<String>()
    private var vmnetNetworkAcquired = false
    private var hostSensorsPublisher: HostSensorsPublisher?
    private weak var usbForwarder: AnyObject?

    private var spiceServerEnabled: Bool {
        QemuUtils.isSpiceSupported(managedVm)
    }

    private var nativeDisplayDisabled: Bool {
        spiceServerEnabled || Utils.isHeadless(managedVm)
    }

    func setUsbForwarder(_ forwarder: AnyObject?) {
        usbForwarder = forwarder
    }

    func getManagedVM() -> VirtualMachine {
        managedVm
    }

    func getQemuCommand() -> String {
        if let command = managedVm.qemuCommand {
            return command
        } else {
            var builder: QemuCommandBuilder = switch managedVm.architecture {
            case QemuConstants.ARCH_PPC:
                createBuilderForPPC()
            case QemuConstants.ARCH_PPC64:
                createBuilderForPPC64()
            case QemuConstants.ARCH_X86:
                createBuilderForI386()
            case QemuConstants.ARCH_X64:
                createBuilderForX86_64()
            case QemuConstants.ARCH_ARM:
                createBuilderForARM()
            case QemuConstants.ARCH_ARM64:
                createBuilderForARM64()
            case QemuConstants.ARCH_68K:
                createBuilderForM68k()
            default:
                createBuilderForX86_64()
            }

            var index = 1
            Utils.removeUnexistingDrives(managedVm)
            Utils.sortDrives(managedVm)

            for drive in managedVm.drives {
                var driveIndex = 0
                if !drive.isBootDrive {
                    driveIndex = index
                    index += 1
                }

                if drive.mediaType == QemuConstants.MEDIATYPE_EFI {
                    builder = builder.withEfi(file: drive.path)
                } else if drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE {
                    builder = builder.withEfiSecure(file: drive.path)
                } else if drive.mediaType == QemuConstants.MEDIATYPE_EFI_VARS || drive.mediaType == QemuConstants.MEDIATYPE_EFI_SECURE_VARS {
                    builder = builder.withEfiVars(file: drive.path, global: false)
                } else {
                    let mediaType = setupMediaType(managedVm.subtype, drive)
                    let path = setupPath(drive, managedVm)

                    builder = builder.withDrive(file: path, format: drive.format, index: driveIndex, media: mediaType)
                }
            }
            if Utils.isCloudInitSupported(managedVm), managedVm.provisioningInformation != nil {
                builder = builder.withCloudInitVolume(CloudInitVolume.path(for: managedVm))
            }
            if managedVm.os == QemuConstants.OS_LINUX {
                // Expose the serial console on a socket, so that a Terminal session can be opened on it
                builder = builder.withSerial("unix:" + Utils.shellQuote(QemuUtils.serialSocketPath(forVMAt: managedVm.path)) + ",server=on,wait=off")
            }
            builder = builder.withNetworkDisabled(!managedVm.isNetworkEnabled)
            builder = builder.withQmpSocket(QemuUtils.qmpSocketPath(forVMAt: managedVm.path))
            builder = builder.withRtcLocalTime(Utils.isRtcInLocalTime(managedVm))
            if Utils.isGuestAgentSupported(managedVm) {
                builder = builder.withGuestAgentSocket(QemuUtils.guestAgentSocketPath(forVMAt: managedVm.path))
            }
            if Utils.isHostSensorsSupported(managedVm) {
                builder = builder.withHostSensorsSocket(QemuUtils.hostSensorsSocketPath(forVMAt: managedVm.path))
            }
            if Utils.sharedFoldersBackend(managedVm) == .virtFS {
                builder = builder.withVirtFSShares(QemuUtils.virtFSShares(for: managedVm))
            }
            if Utils.isUsbPassthroughSupported(managedVm) {
                builder = builder.withUsbRedirection(channels: QemuConstants.USB_REDIR_CHANNELS)
            }
            return builder.build()
        }
    }

    func getStandardOutput() -> String {
        shell.readFromStandardOutput()
    }

    func getConsoleOutput() -> String {
        shell.readFromConsole()
    }

    init(virtualMachine: VirtualMachine) {
        qemuPath = QemuUtils.getQemuPath()
        managedVm = virtualMachine
    }

    func runVM(recoveryMode _: Bool, uponCompletion callback: @escaping (VMExecutionResult, VirtualMachine) -> Void) throws {
        if Utils.isCloudInitSupported(managedVm) {
            // Built on every start, so that it always reflects the current provisioning information (or is removed without it)
            do {
                try CloudInitVolume.update(for: managedVm)
            } catch {
                callback(VMExecutionResult(exitCode: -1, error: String(format: NSLocalizedString("CloudInitVolume.creationFailed", comment: ""), error.localizedDescription)), managedVm)
                return
            }
        }
        // Left once everything started for the VM is released: stopping waits for it
        startup.enter()
        do {
            try startNetwork()
        } catch {
            startup.leave()
            callback(VMExecutionResult(exitCode: -1, error: error.localizedDescription), managedVm)
            return
        }
        let command = getQemuCommand()
        do {
            try QemuRunner.validateQemuCommand(command: command, globalQemuPath: qemuPath, configuredQemuPath: QemuUtils.getQemuPath(for: managedVm)) {
                validationResult, error in
                if validationResult {
                    // Called back once qemu-img exits, so the wait for orphans to exit is off the main thread
                    if !self.shell.isKillRequested {
                        QemuRunner.terminateOrphanedProcesses(forVMAt: self.managedVm.path)
                        self.startTpm()
                    }
                    // A stop that came meanwhile keeps Qemu from starting: the completion still releases everything
                    self.shell.pidFilePath = QemuUtils.qemuPidFilePath(forVMAt: self.managedVm.path)
                    // Before the command, so that its end always finds it: it waits until Qemu runs and has the socket
                    self.startHostSensorsPublisher()
                    self.shell.runCommand(command, self.managedVm.path, uponCompletion: { result, message in
                        self.hostSensorsPublisher?.stop()
                        self.hostSensorsPublisher = nil
                        self.stopTpm()
                        self.stopNetwork()
                        self.startup.leave()
                        // Stopping it is not a failure, even when it had to be killed
                        if self.shell.isKillRequested {
                            callback(VMExecutionResult(exitCode: 0), self.managedVm)
                        } else if let message {
                            callback(VMExecutionResult(exitCode: result, error: message), self.managedVm)
                        } else {
                            callback(VMExecutionResult(exitCode: result), self.managedVm)
                        }
                    })
                } else {
                    self.stopNetwork()
                    self.startup.leave()
                    callback(VMExecutionResult(exitCode: -1, error: error!.description), self.managedVm)
                }
            }
        } catch {
            stopNetwork()
            startup.leave()
            throw error
        }
    }

    func createVMSnapshot(_ underlyingHandler: ((VirtualMachineSnapshot?) -> Void)? = nil) throws {
        if isVMRunning() {
            throw ValidationError.snapshotError(vmType: "QEMU")
        }

        let snapshot = try copyVMSnapshotFiles(running: false, managedVm: managedVm)
        if let underlyingHandler {
            underlyingHandler(snapshot)
        }
    }

    func deleteVMSnapshot(snapshot: VirtualMachineSnapshot) throws {
        managedVm.removeSnapshot(snapshot.timestamp)
        try deleteVMSnapshotFiles(snapshot: snapshot, managedVm: managedVm)
    }

    func restoreVMSnapshot(snapshot: VirtualMachineSnapshot, _ underlyingHandler: ((VirtualMachineSnapshot?) -> Void)? = nil) throws {
        if isVMRunning() {
            throw ValidationError.snapshotError(vmType: "QEMU")
        }

        try restoreVMSnapshotFiles(snapshot: snapshot, managedVm: managedVm)
        if let underlyingHandler {
            underlyingHandler(snapshot)
        }
    }

    static func terminateOrphanedProcesses(forVMAt vmPath: String) {
        Shell.terminateOrphanedProcess(pidFilePath: QemuUtils.qemuPidFilePath(forVMAt: vmPath), namePrefix: "qemu-system")
        Shell.terminateOrphanedProcess(pidFilePath: QemuUtils.tpmPidFilePath(forVMAt: vmPath), namePrefix: QemuConstants.SWTPM)
    }

    static func validateQemuCommand(command: String, globalQemuPath: String, configuredQemuPath: String?, uponCompletion callback: @escaping (Bool, ValidationError?) -> Void) throws {
        if command.starts(with: "sudo") {
            throw ValidationError.sudoNotAllowed
        }

        // A custom command may come from the plist of a VM made by someone else: it must be a plain Qemu invocation
        guard let arguments = Shell.splitArguments(command), let executable = arguments.first else {
            throw ValidationError.unsupportedCommandSyntax(command: command)
        }

        // Preferences stores the folder escaped: both the executable check and the version lookup need the real path
        let qemuPath = Utils.unescape(configuredQemuPath ?? globalQemuPath)
        if !executable.starts(with: qemuPath + "/") {
            throw ValidationError.workingPathError(qemuPath: qemuPath, command: command)
        }

        let allowedExecutables: [String] = [
            QemuConstants.ARCH_PPC,
            QemuConstants.ARCH_PPC64,
            QemuConstants.ARCH_X86,
            QemuConstants.ARCH_X64,
            QemuConstants.ARCH_ARM,
            QemuConstants.ARCH_ARM64,
            QemuConstants.ARCH_68K,
            QemuConstants.ARCH_RISCV32,
            QemuConstants.ARCH_RISCV64,
        ].map { qemuPath + "/" + $0 }

        if !allowedExecutables.contains(executable) {
            throw ValidationError.executableError(allowed: allowedExecutables.joined(separator: ",\n"), command: command)
        }

        QemuUtils.getQemuVersion(qemuPath: qemuPath, uponCompletion: {
            version in
            if let version {
                let versionRegexp = try! NSRegularExpression(pattern: "\\d+\\.\\d+\\.\\d+")
                let range = NSRange(location: 0, length: version.utf16.count)
                if versionRegexp.firstMatch(in: version, range: range) != nil {
                    callback(true, nil)
                } else {
                    callback(false, ValidationError.genericError)
                    print("Received version: " + version)
                }
            } else {
                callback(false, ValidationError.genericError)
                print("Received no version.")
            }
        })
    }

    func waitForCompletion() {
        shell.waitForCommand()
    }

    func isVMRunning() -> Bool {
        shell.isRunning()
    }

    func stopVM(guestStopped _: Bool, uponCompletion: (((any Error)?) -> Void)?) {
        shell.kill()
        if let uponCompletion {
            DispatchQueue.global(qos: .userInitiated).async {
                self.startup.wait()
                uponCompletion(nil)
            }
        }
    }

    func stopVMGracefully() {
        stopVM(guestStopped: false)
    }

    func pauseVM() {}

    func abort() {}

    func guestIPv4Address() -> String? {
        guard Utils.isGuestAgentSupported(managedVm), let macAddress = managedVm.macAddress else { return nil }
        return try? QemuGuestAgent(socketPath: QemuUtils.guestAgentSocketPath(forVMAt: managedVm.path)).ipv4Addresses(forMACAddress: macAddress).first
    }

    func installedMacMulatorToolsVersion(uponCompletion: @escaping (String?) -> Void) {
        // macOS comes with its own Qemu guest agent (AppleQEMUGuestAgent)
        guard Utils.isGuestAgentSupported(managedVm), Utils.isMacMulatorToolsSupported(managedVm) else {
            uponCompletion(nil)
            return
        }
        let socketPath = QemuUtils.guestAgentSocketPath(forVMAt: managedVm.path)
        let os = managedVm.os
        // Without the tools there is no guest agent, and the agent gives up only after its timeout
        DispatchQueue.global(qos: .utility).async {
            let version = try? QemuGuestAgent(socketPath: socketPath).installedMacMulatorToolsVersion(os: os)
            DispatchQueue.main.async {
                uponCompletion(version)
            }
        }
    }

    func isUSBImageAttachedLive(_ path: String) -> Bool {
        liveAttachedImagePaths.contains(path)
    }

    func attachUSBImageToVM(virtualDrive: VirtualDrive, uponCompletion: @escaping (Error?) -> Void) {
        let deviceId = QemuUtils.usbImageDeviceId(virtualDrive.path)
        let driveId = deviceId + "-drive"
        let isCdrom = virtualDrive.mediaType == QemuConstants.MEDIATYPE_USB_CDROM
        let readOnly = isCdrom || virtualDrive.mediaType == QemuConstants.MEDIATYPE_USB_READONLY
        let path = virtualDrive.path

        runMonitorCommands({ monitor in
            // MacMulator opens the image and hands it over: a sandboxed Qemu cannot open files picked after it started
            // The access mode of the descriptor has to be the one Qemu opens the image with, or it finds none that matches
            let fileDescriptor = open(path, readOnly ? O_RDONLY : O_RDWR)
            guard fileDescriptor >= 0 else { throw QemuMonitorError(message: String(cString: strerror(errno))) }
            defer { close(fileDescriptor) }
            let fdsetId = try monitor.addFileDescriptor(fileDescriptor)

            // Only the legacy drive syntax has media=cdrom, which makes the USB stick a CD-ROM drive for the guest
            var options = "if=none,id=" + driveId + ",format=raw,file.filename=/dev/fdset/" + String(fdsetId) + ",file.locking=off"
            if isCdrom {
                options += ",media=cdrom,readonly=on"
            } else {
                options += readOnly ? ",media=disk,readonly=on" : ",media=disk,cache=writethrough"
            }
            try monitor.executeHumanMonitorCommand("drive_add 0 " + QemuRunner.quotedHumanMonitorArgument(options))
            do {
                try monitor.execute("device_add", arguments: ["driver": "usb-storage", "id": deviceId, "drive": driveId, "removable": readOnly])
            } catch {
                try? monitor.executeHumanMonitorCommand("drive_del " + driveId)
                throw error
            }
        }, uponCompletion: { error in
            if error == nil {
                self.liveAttachedImagePaths.insert(path)
            }
            uponCompletion(error)
        })
    }

    func detachUSBImageFromVM(virtualDrive: VirtualDrive, uponCompletion: @escaping (Error?) -> Void) {
        // Qemu deletes the drive of a device added with the legacy drive syntax when the device goes away
        runMonitorCommands({ monitor in
            try monitor.execute("device_del", arguments: ["id": QemuUtils.usbImageDeviceId(virtualDrive.path)])
        }, uponCompletion: { error in
            if error == nil {
                self.liveAttachedImagePaths.remove(virtualDrive.path)
            }
            uponCompletion(error)
        })
    }

    private static func quotedHumanMonitorArgument(_ argument: String) -> String {
        "\"" + argument.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func runMonitorCommands(_ commands: @escaping (QemuMonitor) throws -> Void, uponCompletion: @escaping (Error?) -> Void) {
        let socketPath = QemuUtils.qmpSocketPath(forVMAt: managedVm.path)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                try commands(QemuMonitor(socketPath: socketPath))
            } catch {
                failure = error
            }
            DispatchQueue.main.async {
                uponCompletion(failure)
            }
        }
    }

    private func setupMediaType(_ subtype: String, _ drive: VirtualDrive) -> String {
        var mediaType = drive.mediaType
        if mediaType == QemuConstants.MEDIATYPE_OPENCORE {
            mediaType = subtype == QemuConstants.SUB_WINDOWS_11 ? QemuConstants.MEDIATYPE_NVME : QemuConstants.MEDIATYPE_DISK
        }
        return mediaType
    }

    private func setupPath(_ drive: VirtualDrive, _ vm: VirtualMachine) -> String {
        var path = drive.path
        // if User selected Install xxx.app, we add the sffix to reach BasSystem.dmg
        if path.hasSuffix(".app"), vm.os == QemuConstants.OS_MAC {
            path = extendPathForMacOSInstaller(path, vm.subtype)
        }
        return path
    }

    private func createBuilderForPPC() -> QemuCommandBuilder {
        let networkDevice = getNetworkDevice()

        return QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withBios(QemuConstants.PC_BIOS)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : nil)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(sanitizeMachineTypeForPPC(), [])
            .withUsb(true)
            .withMemory(managedVm.memory)
            .withGraphics(managedVm.displayResolution)
            .withAutoBoot(true)
            .withVgaEnabled(true)
            .withPortMappings(managedVm.portMappings)
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
    }

    private func createBuilderForPPC64() -> QemuCommandBuilder {
        let networkDevice = getNetworkDevice()

        return QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : nil)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(QemuConstants.MACHINE_TYPE_PSERIES, [])
            .withMemory(managedVm.memory)
            .withGraphics(managedVm.displayResolution)
            .withAutoBoot(true)
            .withVgaEnabled(true)
            .withPortMappings(managedVm.portMappings)
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
    }

    private func createBuilderForI386() -> QemuCommandBuilder {
        let networkDevice = getNetworkDevice()

        return QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withBios(QemuConstants.PC_BIOS)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : managedVm.qemuDisplay)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(QemuConstants.MACHINE_TYPE_PC, [])
            .withMemory(managedVm.memory)
            .withVga(QemuConstants.VGA_VIRTIO)
            .withSound(QemuConstants.SOUND_AC97)
            .withUsb(true)
            .withPortMappings(managedVm.portMappings)
            .withDevice(QemuConstants.USB_KEYBOARD)
            .withDevice(QemuConstants.USB_TABLET)
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
    }

    private func createBuilderForX86_64() -> QemuCommandBuilder {
        let isNative = Utils.hostArchitecture() == QemuConstants.HOST_X86_64 && !Utils.isRunningInEmulation()
        let hvfConfigured = managedVm.hvf != nil ? managedVm.hvf! : Utils.getAccelForSubType(managedVm.os, managedVm.subtype)
        let networkDevice = getNetworkDevice()
        var videoDevice = managedVm.videoDevice != nil ? managedVm.videoDevice! : Utils.getVideoForSubType(managedVm.os, managedVm.subtype)
        if managedVm.enable3DAcceleration ?? false {
            videoDevice = Utils.convertDeviceToGLVariant(videoDevice)
        }

        if managedVm.os == QemuConstants.OS_MAC {
            return createBuilderForMacGuestX86_64(isNative, hvfConfigured, networkDevice)
        }

        var builder = QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withBios(QemuConstants.PC_BIOS)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : managedVm.qemuDisplay)
            .withEnable3D(managedVm.enable3DAcceleration ?? true)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withShowCursor(false)
            .withMachine(QemuConstants.MACHINE_TYPE_Q35, [])
            .withMemory(managedVm.memory)
            .withVga(videoDevice)
            .withAccel(isNative && hvfConfigured ? QemuConstants.ACCEL_HVF : nil)
            .withCpu(sanitizeCPUTypeForIntel(isNative && hvfConfigured))
            .withUsb(true)
            .withPortMappings(managedVm.portMappings)
            .withDevice(QemuConstants.USB_KEYBOARD)
            .withDevice(QemuConstants.USB_TABLET)
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
            .withTpm(Utils.getTPMForSubType(managedVm.os, managedVm.subtype) ? managedVm.path : nil, QemuConstants.TPM_TIS)
        let sound = Utils.getSoundForSubType(managedVm.os, managedVm.subtype)
        if sound == QemuConstants.SOUND_HDA {
            builder = builder.withSound(QemuConstants.SOUND_HDA).withSound(QemuConstants.SOUND_HDA_DUPLEX)
        } else {
            builder = builder.withSound(sound)
        }
        return builder
    }

    /// Without paravirtualized graphics, macOS guests always get virtio-vga, whatever the VM has saved (older VMs have
    /// virtio-gpu, which the Edit window does not let change for them). macOS has no driver for virtio-gpu, so Qemu adds
    /// its standard VGA next to it: the UEFI firmware draws in it at 800x600, and Qemu 11 with HVF aborts there
    /// ("do_hv_vm_protect: assertion failed: (!(size & ~page_mask))"). virtio-vga takes the place of that VGA.
    private func createBuilderForMacGuestX86_64(_ isNative: Bool, _ hvfConfigured: Bool, _ networkDevice: String) -> QemuCommandBuilder {
        QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withBios(QemuConstants.PC_BIOS)
            .withCpu(Utils.getCpuTypeForSubType(managedVm.os, managedVm.subtype, isNative && hvfConfigured))
            .withCpus(managedVm.cpus)
            .withBootArg(QemuConstants.ARG_BOOTLOADER)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : managedVm.qemuDisplay)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(QemuConstants.MACHINE_TYPE_Q35, [])
            .withMemory(managedVm.memory)
            .withVga((managedVm.enable3DAcceleration ?? true) ? Utils.buildParavirtualizedVgaString(displayResolution: managedVm.displayResolution) : QemuConstants.VGA_VIRTIO)
            .withAccel(isNative && hvfConfigured ? QemuConstants.ACCEL_HVF : QemuConstants.ACCEL_TCG)
            .withSound(QemuConstants.SOUND_HDA)
            .withSound(QemuConstants.SOUND_HDA_DUPLEX)
            .withUsb(true)
            .withPortMappings(managedVm.portMappings)
            .withDevice(QemuConstants.USB_KEYBOARD)
            .withDevice(QemuConstants.USB_TABLET)
        #if ENTHUSIAST
            .withDevice(Utils.isVirtualSMCUsed(os: managedVm.os, subtype: managedVm.subtype) ? nil : QemuConstants.APPLE_SMC)
        #endif
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
    }

    private func createBuilderForARM() -> QemuCommandBuilder {
        QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withSerial(QemuConstants.SERIAL_STDIO)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : nil)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(QemuConstants.MACHINE_TYPE_VERSATILEPB, [])
            .withCpu(sanitizeCPUTypeForARM())
            .withMemory(managedVm.memory)
    }

    private func createBuilderForARM64() -> QemuCommandBuilder {
        let isNative = Utils.hostArchitecture() == QemuConstants.HOST_ARM64 && !Utils.isRunningInEmulation()
        let hvfConfigured = managedVm.hvf != nil ? managedVm.hvf! : Utils.getAccelForSubType(managedVm.os, managedVm.subtype)
        let networkDevice = getNetworkDevice()
        var videoDevice = managedVm.videoDevice != nil ? managedVm.videoDevice! : Utils.getVideoForSubType(managedVm.os, managedVm.subtype)
        if managedVm.enable3DAcceleration ?? false {
            videoDevice = Utils.convertDeviceToGLVariant(videoDevice)
        }

        return QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withCpus(managedVm.cpus)
            .withMachine(QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM, [])
            .withCpu(sanitizeCPUTypeForARM64(isNative))
            .withMemory(managedVm.memory)
            .withAccel(isNative && hvfConfigured ? QemuConstants.ACCEL_HVF : nil)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : managedVm.qemuDisplay)
            .withEnable3D(managedVm.enable3DAcceleration ?? false)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withSound(QemuConstants.SOUND_HDA)
            .withSound(QemuConstants.SOUND_HDA_DUPLEX)
            .withDevice(QemuConstants.NEC_USB_XHCI)
            .withDevice(QemuConstants.USB_KEYBOARD)
            .withDevice(QemuConstants.USB_TABLET)
            .withVga(videoDevice)
            .withPortMappings(managedVm.portMappings)
            .withNetwork(name: "network-0", device: networkDevice, macAddress: managedVm.macAddress, backend: networkBackend())
            .withTpm(Utils.getTPMForSubType(managedVm.os, managedVm.subtype) ? managedVm.path : nil, QemuConstants.TPM_TIS_DEVICE)
    }

    private func createBuilderForM68k() -> QemuCommandBuilder {
        QemuCommandBuilder(qemuPath: QemuUtils.getQemuPath(for: managedVm), architecture: managedVm.architecture)
            .withCpus(managedVm.cpus)
            .withBootArg(computeBootArg(managedVm))
            .withShowCursor(managedVm.os == QemuConstants.OS_LINUX ? true : false)
            .withDisplay(nativeDisplayDisabled ? QemuConstants.DISPLAY_NONE : nil)
            .withEnableSpice(spiceServerEnabled, basePath: managedVm.path)
            .withMachine(QemuConstants.MACHINE_TYPE_Q800, [])
            .withMemory(managedVm.memory)
    }

    private func computeBootArg(_ vm: VirtualMachine) -> String {
        for drive in vm.drives {
            if drive.isBootDrive {
                if drive.mediaType == QemuConstants.MEDIATYPE_DISK {
                    return QemuConstants.ARG_HD
                }
                if drive.mediaType == QemuConstants.MEDIATYPE_CDROM {
                    return QemuConstants.ARG_CD
                }
            }
        }

        return QemuConstants.ARG_NET
    }

    private func searchForDrive(_ vm: VirtualMachine, _ mediaType: String) -> Bool {
        for virtualDrive in vm.drives {
            if virtualDrive.mediaType == mediaType {
                return true
            }
        }
        return false
    }

    private func isBridgedNetwork() -> Bool {
        managedVm.isNetworkEnabled && managedVm.networkMode == QemuConstants.NETWORK_MODE_BRIDGED
    }

    private func bridgedInterfaceName() -> String? {
        let interfaces = VZBridgedNetworkInterface.networkInterfaces
        return (interfaces.first { $0.identifier == managedVm.physicalBridgeNetworkDevice } ?? interfaces.first)?.identifier
    }

    private func networkBackend() -> String? {
        guard isBridgedNetwork() || managedVm.usesVmnetNetwork else { return nil }

        let socketPaths = QemuUtils.networkSocketPaths(forVMAt: managedVm.path)

        // vmnet runs in MacMulator, which has the com.apple.vm.networking entitlement: Qemu only exchanges frames with it
        return "dgram,local.type=unix,local.path=" + Utils.shellQuote(socketPaths.qemu) + ",remote.type=unix,remote.path=" + Utils.shellQuote(socketPaths.macMulator)
    }

    private func startNetwork() throws {
        guard isBridgedNetwork() || managedVm.usesVmnetNetwork else { return }
        guard Utils.isQemuForwardedNetworkSupported(managedVm) else {
            // Falling back to Qemu's default user mode card would give the VM more access than configured
            throw QemuNetworkModeUnsupportedError(virtualMachineName: managedVm.displayName)
        }

        if managedVm.macAddress == nil {
            // Keep the same MAC address across runs: DHCP leases and reservations, and port forwarding, rely on it
            managedVm.macAddress = VZMACAddress.randomLocallyAdministered().string
            managedVm.writeToPlist()
        }

        if isBridgedNetwork() {
            guard let interfaceName = bridgedInterfaceName() else {
                throw VmnetBridgeError(interfaceName: managedVm.physicalBridgeNetworkDevice ?? "", reason: NSLocalizedString("QemuRunner.noBridgeInterface", comment: ""))
            }
            bridgedForwarder = try VmnetBridgedForwarder(interfaceName: interfaceName, macAddress: managedVm.macAddress ?? "", socketPaths: QemuUtils.networkSocketPaths(forVMAt: managedVm.path))
        } else if #available(macOS 26.0, *) {
            try VmnetNetworkManager.shared.acquireNetwork(for: managedVm)
            vmnetNetworkAcquired = true
        } else {
            // Without its vmnet network the VM doesn't start: falling back to NAT would give it more access than configured
            throw VmnetUnsupportedError(virtualMachineName: managedVm.displayName)
        }
    }

    /// The publisher connects to the socket of the sensors port as soon as Qemu has created it
    private func startHostSensorsPublisher() {
        guard Utils.isHostSensorsSupported(managedVm), !shell.isKillRequested else { return }
        let publisher = HostSensorsPublisher(unixSocketPath: QemuUtils.hostSensorsSocketPath(forVMAt: managedVm.path), isRunning: { [weak self] in self?.isVMRunning() ?? false })
        hostSensorsPublisher = publisher
        publisher.start()
    }

    private func startTpm() {
        guard managedVm.subtype == QemuConstants.SUB_WINDOWS_11 else { return }
        let socketPath = QemuUtils.tpmSocketPath(forVMAt: managedVm.path)
        try? FileManager.default.removeItem(atPath: socketPath)

        let tpmShell = Shell()
        tpmShell.pidFilePath = QemuUtils.tpmPidFilePath(forVMAt: managedVm.path)
        tpmShell.runCommand(Utils.shellQuote(Utils.unescape(QemuUtils.getQemuPath(for: managedVm)) + "/" + QemuConstants.SWTPM) + " socket --tpmstate dir=" + Utils.shellQuote(managedVm.path + "/tpm") + " --ctrl type=unixio,path=" + Utils.shellQuote(socketPath) + " --log level=20 --tpm2", managedVm.path, uponCompletion: { _, _ in
            print("swtpm done")
        })
        self.tpmShell = tpmShell

        // Qemu fails to start if the TPM socket is not there yet
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: socketPath), !shell.isKillRequested, Date() < deadline {
            usleep(50000)
        }
    }

    private func stopTpm() {
        // Until swtpm exits, it holds the lock on the TPM state: the VM can be restarted only after
        tpmShell?.kill()
        tpmShell?.waitUntilFinished()
    }

    private func stopNetwork() {
        bridgedForwarder?.stop()
        bridgedForwarder = nil

        guard vmnetNetworkAcquired else { return }
        vmnetNetworkAcquired = false
        if #available(macOS 26.0, *) {
            let virtualMachine = managedVm
            // VmnetNetworkManager is only used from the main thread
            DispatchQueue.main.async {
                VmnetNetworkManager.shared.releaseNetwork(for: virtualMachine)
            }
        }
    }

    private func getNetworkDevice() -> String {
        let appleAttachments = [QemuConstants.ATTACHMENT_NAT, QemuConstants.ATTACHMENT_BRIDGED, QemuConstants.ATTACHMENT_VMNET]
        if let networkDevice = managedVm.networkDevice, !appleAttachments.contains(networkDevice) {
            return networkDevice
        }
        return Utils.getNetworkForSubType(managedVm.os, managedVm.subtype, MacMulatorConstants.QEMU_VM)
    }

    private func sanitizeMachineTypeForPPC() -> String {
        var machineType = Utils.getMachineTypeForSubType(managedVm.os, managedVm.subtype)
        if machineType != QemuConstants.MACHINE_TYPE_MAC99, machineType != QemuConstants.MACHINE_TYPE_MAC99_PMU {
            machineType = QemuConstants.MACHINE_TYPE_MAC99_PMU
        }
        return machineType
    }

    private func sanitizeCPUTypeForIntel(_ isNative: Bool) -> String {
        var cpuType = Utils.getCpuTypeForSubType(managedVm.os, managedVm.subtype, isNative)
        if cpuType != QemuConstants.CPU_HOST_PDPE_1GB,
           cpuType != QemuConstants.CPU_PENRYN,
           cpuType != QemuConstants.CPU_PENRYN_SSE,
           cpuType != QemuConstants.CPU_SANDY_BRIDGE,
           cpuType != QemuConstants.CPU_IVY_BRIDGE,
           cpuType != QemuConstants.CPU_SKYLAKE_CLIENT,
           cpuType != QemuConstants.CPU_ICELAKE_SERVER,
           cpuType != QemuConstants.CPU_QEMU64,
           cpuType != QemuConstants.CPU_MAX_PDPE_1GB
        {
            cpuType = QemuConstants.CPU_MAX_PDPE_1GB
        }
        return cpuType
    }

    private func sanitizeCPUTypeForARM() -> String {
        var cpuType = Utils.getCpuTypeForSubType(managedVm.os, managedVm.subtype, false)
        if cpuType != QemuConstants.CPU_ARM1176,
           cpuType != QemuConstants.CPU_MAX
        {
            cpuType = QemuConstants.CPU_ARM1176
        }
        return cpuType
    }

    private func sanitizeCPUTypeForARM64(_ isNative: Bool) -> String {
        var cpuType = Utils.getCpuTypeForSubType(managedVm.os, managedVm.subtype, isNative)
        if cpuType != QemuConstants.CPU_HOST,
           cpuType != QemuConstants.CPU_CORTEX_A72,
           cpuType != QemuConstants.CPU_MAX
        {
            cpuType = QemuConstants.CPU_MAX
        }
        return cpuType
    }

    private func extendPathForMacOSInstaller(_ path: String, _ subtype: String?) -> String {
        var installDMGFile = ""
        if subtype == QemuConstants.SUB_MAC_LION ||
            subtype == QemuConstants.SUB_MAC_MOUNTAIN_LION ||
            subtype == QemuConstants.SUB_MAC_MAVERICKS ||
            subtype == QemuConstants.SUB_MAC_YOSEMITE ||
            subtype == QemuConstants.SUB_MAC_EL_CAPITAN ||
            subtype == QemuConstants.SUB_MAC_SIERRA
        {
            installDMGFile = "/Contents/SharedSupport/InstallESD.dmg"
        } else if subtype == QemuConstants.SUB_MAC_HIGH_SIERRA ||
            subtype == QemuConstants.SUB_MAC_MOJAVE ||
            subtype == QemuConstants.SUB_MAC_CATALINA
        {
            installDMGFile = "/Contents/SharedSupport/BaseSystem.dmg"
        } else {
            installDMGFile = "/Contents/SharedSupport/SharedSupport.dmg"
        }
        return path + installDMGFile
    }
}

@available(macOS 27.0, *)
extension QemuRunner: UsbPassthroughAttaching {
    private var forwarder: UsbPassthroughAttaching? {
        usbForwarder as? UsbPassthroughAttaching
    }

    func isPassthroughAttached(registryID: UInt64) -> Bool {
        forwarder?.isPassthroughAttached(registryID: registryID) ?? false
    }

    func attachPassthroughDevice(registryID: UInt64, silent: Bool) {
        forwarder?.attachPassthroughDevice(registryID: registryID, silent: silent)
    }

    func detachPassthroughDevice(registryID: UInt64) {
        forwarder?.detachPassthroughDevice(registryID: registryID)
    }

    func restoreSavedPassthroughDevices() {
        forwarder?.restoreSavedPassthroughDevices()
    }

    func passthroughAccessoryRemoved(registryID: UInt64) {
        forwarder?.passthroughAccessoryRemoved(registryID: registryID)
    }
}
