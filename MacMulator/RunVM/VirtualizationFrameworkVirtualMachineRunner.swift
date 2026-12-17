//
//  VirtualizationFrameworkVirtualMachineRunner.swift
//  MacMulator
//
//  Created by Vale on 14/04/22.
//

import Foundation
import Virtualization

@available(macOS 12.0, *)
class VirtualizationFrameworkVirtualMachineRunner: NSObject, VirtualMachineRunner, VZVirtualMachineDelegate {
    let managedVm: VirtualMachine
    let saveFileURL: URL
    let screenshotFileURL: URL
    var vzVirtualMachine: VZVirtualMachine?
    var passthroughDevices: [UInt64: AnyObject] = [:]
    var pendingPassthroughIDs: Set<UInt64> = []
    var liveAttachedImages: [String: AnyObject] = [:]
    private lazy var hostSensorsPublisher = HostSensorsPublisher(
        socketDevice: { [weak self] in self?.vzVirtualMachine?.socketDevices.first as? VZVirtioSocketDevice },
        isRunning: { [weak self] in self?.isVMRunning() ?? false }
    )
    var vmView: VZVirtualMachineView?
    var vmViewController: VirtualMachineContainerViewController?
    weak var vmController: VirtualMachineViewController?
    var recoveryMode: Bool = false
    private(set) var serialConsole: VirtualizationFrameworkSerialConsole?

    func getManagedVM() -> VirtualMachine {
        managedVm
    }

    func setVmView(_ vmView: VZVirtualMachineView) {
        self.vmView = vmView
    }

    func setVmViewController(_ vmViewController: VirtualMachineContainerViewController) {
        self.vmViewController = vmViewController
    }

    func setVmController(_ vmController: VirtualMachineViewController) {
        self.vmController = vmController
    }

    private var alertWindow: NSWindow? {
        if let window = vmView?.window {
            return window
        }
        let mainWindow = (NSApp.delegate as? AppDelegate)?.rootController?.view.window
        mainWindow?.makeKeyAndOrderFront(nil)
        return mainWindow
    }

    func getConsoleOutput() -> String {
        ""
    }

    init(virtualMachine: VirtualMachine) {
        managedVm = virtualMachine
        saveFileURL = URL(fileURLWithPath: managedVm.path).appendingPathComponent(MacMulatorConstants.SAVE_FILE_NAME)
        screenshotFileURL = URL(fileURLWithPath: managedVm.path).appendingPathComponent(MacMulatorConstants.SCREENSHOT_FILE_NAME)
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(sharedFoldersChanged(_:)), name: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: managedVm)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        print("Stopped")
        stopVM(guestStopped: true)
        releaseVirtualMachine(virtualMachine)
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: any Error) {
        print("Stopped with error: \(error)")
        stopVM(guestStopped: true)
        releaseVirtualMachine(virtualMachine)
    }

    func attachView(_ view: VZVirtualMachineView, _ viewController: VirtualMachineContainerViewController) {
        vmView = view
        vmViewController = viewController
        configureVmView()
    }

    func detachView() {
        vmView?.virtualMachine = nil
        vmView = nil
        vmViewController = nil
    }

    func runVM(recoveryMode: Bool, uponCompletion _: @escaping (VMExecutionResult, VirtualMachine) -> Void) {
        self.recoveryMode = recoveryMode

        if managedVm.macAddress == nil {
            // Keep the same MAC address across runs: the IP address of the guest is looked up through it (see GuestNetworkLookup)
            managedVm.macAddress = VZMACAddress.randomLocallyAdministered().string
            managedVm.writeToPlist()
        }

        if managedVm.isNetworkEnabled, managedVm.networkDevice == QemuConstants.ATTACHMENT_VMNET, #available(macOS 26.0, *), let blocking = VmnetNetworkManager.shared.virtualMachinesBlockingPortMappings(of: managedVm) {
            let message = String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.portMappingsInactive", comment: ""), managedVm.displayName, blocking.networkName, blocking.runningVirtualMachines.joined(separator: ", "))
            // Asynchronous: runVM is called while the VM window is being shown, where a modal session is not allowed
            Utils.showPrompt(window: alertWindow, style: NSAlert.Style.warning, message: message, completionHandler: { response in
                if response.rawValue == Utils.ALERT_RESP_OK {
                    self.prepareAndStartVM()
                } else {
                    self.stopVM(guestStopped: true)
                }
            }, virtualMachine: managedVm)
            return
        }
        prepareAndStartVM()
    }

    func instllationComplete(_ result: Result<Void, Error>) {
        if case let .failure(error) = result {
            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: "Installation failed with error: " + error.localizedDescription, virtualMachine: managedVm)
        } else {
            Utils.findMainDrive(managedVm.drives)?.setBlank(blank: false)
            managedVm.writeToPlist()
            startVM()
        }
    }

    func isVMRunning() -> Bool {
        vzVirtualMachine != nil && vzVirtualMachine!.state == VZVirtualMachine.State.running
    }

    func startVM() {
        if let vzVirtualMachine {
            vzVirtualMachine.delegate = self
            configureVmView()
            hostSensorsPublisher.start()
            if #available(macOS 13.0, *), Utils.isMacVMWithOSVirtualizationFramework(os: managedVm.os, subtype: managedVm.subtype) {
                #if arch(arm64)
                    let options = VZMacOSVirtualMachineStartOptions()
                    options.startUpFromMacOSRecovery = self.recoveryMode
                    if #available(macOS 27.0, *), let provisioningInfo = managedVm.provisioningInformation {
                        let guestProvisioning = VZMacGuestProvisioningOptions()
                        guestProvisioning.fullName = provisioningInfo.userFullName
                        guestProvisioning.username = provisioningInfo.userName
                        guestProvisioning.password = provisioningInfo.userPassword
                        guestProvisioning.enablesRemoteLogin = provisioningInfo.enableSSh
                        guestProvisioning.logsInAutomatically = provisioningInfo.automaticLogin
                        do {
                            try options.setGuestProvisioning(guestProvisioning)
                        } catch {
                            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.provisioningFailed", comment: ""), error.localizedDescription), virtualMachine: managedVm)
                            return
                        }
                    }
                    vzVirtualMachine.start(options: options, completionHandler: { result in self.handleVMStartWithOptions(error: result) })
                #endif
            } else {
                vzVirtualMachine.start(completionHandler: { result in self.handleVMStart(result: result) })
            }
        }
    }

    func createVMSnapshot(_ underlyingHandler: ((VirtualMachineSnapshot?) -> Void)? = nil) throws {
        if #available(macOS 14.0, *), isVMRunning(), Utils.isPauseSupported(managedVm) {
            #if arch(arm64)
                vmViewController?.takeScreenshot()
                vmViewController?.showSnapshottingView()
                pauseAndSaveVirtualMachine(completionHandler: { error in
                    if let error {
                        self.saveFailed(error)
                        underlyingHandler?(nil)
                        return
                    }
                    let snapshot = try? self.copyVMSnapshotFiles(running: true, managedVm: self.managedVm)
                    self.resumeVM()
                    if let underlyingHandler {
                        underlyingHandler(snapshot)
                    }
                })
            #endif
        } else {
            if isVMRunning() {
                throw ValidationError.snapshotError(vmType: "Intel")
            }

            let snapshot = try? copyVMSnapshotFiles(running: false, managedVm: managedVm)
            if let underlyingHandler {
                underlyingHandler(snapshot)
            }
        }
    }

    func deleteVMSnapshot(snapshot: VirtualMachineSnapshot) throws {
        managedVm.removeSnapshot(snapshot.timestamp)
        try deleteVMSnapshotFiles(snapshot: snapshot, managedVm: managedVm)
    }

    func restoreVMSnapshot(snapshot: VirtualMachineSnapshot, _ underlyingHandler: ((VirtualMachineSnapshot?) -> Void)? = nil) throws {
        if #available(macOS 14.0, *), isVMRunning(), Utils.isPauseSupported(managedVm) {
            #if arch(arm64)
                vmViewController?.showRestoringView()
                stopVM(guestStopped: false, keepingVirtualMachine: true, uponCompletion: { _ in
                    do {
                        try self.restoreVMSnapshotFiles(snapshot: snapshot, managedVm: self.managedVm)
                    } catch {
                        // The files of the VM are untouched, but its running state is gone: it boots again from its disks
                        Utils.showAlert(window: self.alertWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("EditVMViewControllerSnapshots.couldNotRestoreSnapshot", comment: ""), error.localizedDescription), virtualMachine: self.managedVm)
                        self.startVM()
                        underlyingHandler?(nil)
                        return
                    }
                    self.vzVirtualMachine?.restoreMachineStateFrom(url: self.saveFileURL, completionHandler: { error in
                        let fileManager = FileManager.default
                        try? fileManager.removeItem(at: self.saveFileURL)

                        if error == nil {
                            self.resumeVM()
                        } else {
                            self.startVM()
                        }
                    })
                    if let underlyingHandler {
                        underlyingHandler(snapshot)
                    }
                })
            #endif
        } else {
            if isVMRunning() {
                throw ValidationError.snapshotError(vmType: "Intel")
            }

            try restoreVMSnapshotFiles(snapshot: snapshot, managedVm: managedVm)
            if let underlyingHandler {
                underlyingHandler(snapshot)
            }
        }
    }

    @available(macOS 14.0, *)
    func resumeVM() {
        if let vzVirtualMachine {
            vzVirtualMachine.delegate = self
            configureVmView()
            hostSensorsPublisher.start()
            vzVirtualMachine.resume(completionHandler: { result in
                if case let .failure(error) = result {
                    Utils.showAlert(window: self.alertWindow, style: NSAlert.Style.critical, message: self.startFailureMessage(error, resuming: true), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: self.managedVm)
                } else {
                    // Passthrough devices are not part of the saved machine state: plug back the ones saved for this VM
                    self.attachUSBPassthroughDevices()
                }
                NSLog(String(vzVirtualMachine.state.rawValue))
            })
        }
    }

    func stopVM(guestStopped: Bool, uponCompletion: (((any Error)?) -> Void)?) {
        stopVM(guestStopped: guestStopped, keepingVirtualMachine: false, uponCompletion: uponCompletion)
    }

    func stopVMGracefully() {
        do {
            try vzVirtualMachine?.requestStop()
        } catch {
            stopVM(guestStopped: false)
        }
        vmViewController?.stopVM(false)
    }

    func pauseVM() {
        if #available(macOS 14.0, *) {
            if let vzVirtualMachine = self.vzVirtualMachine {
                if vzVirtualMachine.state == .running {
                    if let vmViewController {
                        vmViewController.takeScreenshot()
                        vmViewController.showPausingView()
                    } else {
                        // Headless: show the progress on the main window, until the paused VM is released
                        vmController?.showBusyView(BusyViewInformation(operation: "Pausing", dismissalCriteria: { [weak self] in self?.vzVirtualMachine == nil }, alertMessage: nil), for: self)
                    }
                    #if arch(arm64)
                        if #available(macOS 27.0, *) {
                            detachPassthroughDevicesBeforeSaving {
                                self.pauseAndSaveVirtualMachine(completionHandler: { error in
                                    self.pauseCompleted(error)
                                })
                            }
                        } else {
                            self.pauseAndSaveVirtualMachine(completionHandler: { error in
                                self.pauseCompleted(error)
                            })
                        }
                    #endif
                }
            }
        }
    }

    func abort() {
        vmViewController?.view.window?.close()
    }

    #if arch(arm64)
        @available(macOS 14.0, *)
        func saveVirtualMachine(completionHandler: @escaping ((any Error)?) -> Void) {
            vzVirtualMachine?.saveMachineStateTo(url: saveFileURL, completionHandler: { error in
                if error != nil {
                    // A partial state must not be restored at the next start
                    try? FileManager.default.removeItem(at: self.saveFileURL)
                }
                completionHandler(error)
            })
        }

        @available(macOS 14.0, *)
        func pauseAndSaveVirtualMachine(completionHandler: @escaping ((any Error)?) -> Void) {
            vzVirtualMachine?.pause(completionHandler: { result in
                if case let .failure(error) = result {
                    completionHandler(error)
                    return
                }

                self.saveVirtualMachine(completionHandler: completionHandler)
            })
        }
    #endif

    @available(macOS 15.0, *)
    func attachUSBImageToVM(virtualDrive: VirtualDrive) {
        let diskURL = URL(fileURLWithPath: virtualDrive.path)
        do {
            let diskAttachment = try VZDiskImageStorageDeviceAttachment(url: diskURL, readOnly: false)
            let usbMassStorageDeviceConfiguration = VZUSBMassStorageDeviceConfiguration(attachment: diskAttachment)
            let usbMassStorageDevice = VZUSBMassStorageDevice(configuration: usbMassStorageDeviceConfiguration)

            if let usbControllers = vzVirtualMachine?.usbControllers, usbControllers.count > 0 {
                vzVirtualMachine?.usbControllers[0].attach(device: usbMassStorageDevice, completionHandler: { _ in
                    print("Image at path " + virtualDrive.path + " attached.")
                })
            }
            virtualDrive.vzDeviceUUID = usbMassStorageDevice.uuid.uuidString
            managedVm.writeToPlist()
        } catch {
            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: error.localizedDescription, virtualMachine: managedVm)
        }
    }

    @available(macOS 15.0, *)
    func detachUSBImageFromVM(virtualDrive: VirtualDrive) {
        if let usbControllers = vzVirtualMachine?.usbControllers, usbControllers.count > 0 {
            for device in usbControllers[0].usbDevices {
                if device.uuid.uuidString == virtualDrive.vzDeviceUUID {
                    usbControllers[0].detach(device: device, completionHandler: { _ in
                        print("Image at path " + virtualDrive.path + " detached.")
                    })
                }
            }
        }
    }

    func installedMacMulatorToolsVersion(uponCompletion: @escaping (String?) -> Void) {
        guard let device = vzVirtualMachine?.socketDevices.first as? VZVirtioSocketDevice else {
            uponCompletion(nil)
            return
        }
        // The tools answer with their version and close the connection; without them the guest refuses it
        device.connect(toPort: MacMulatorConstants.MACMULATOR_TOOLS_VSOCK_PORT) { result in
            guard case let .success(connection) = result else {
                uponCompletion(nil)
                return
            }
            DispatchQueue.global(qos: .utility).async {
                let version = VirtualizationFrameworkVirtualMachineRunner.readVersion(from: connection.fileDescriptor)
                connection.close()
                DispatchQueue.main.async {
                    uponCompletion(version)
                }
            }
        }
    }

    func isUSBImageAttachedLive(_ path: String) -> Bool {
        liveAttachedImages[path] != nil
    }

    @available(macOS 15.0, *)
    func attachUSBImageToVM(virtualDrive: VirtualDrive, uponCompletion: @escaping (Error?) -> Void) {
        do {
            guard let controller = vzVirtualMachine?.usbControllers.first else { throw VZError(.usbControllerNotFound) }
            let readOnly = virtualDrive.mediaType == QemuConstants.MEDIATYPE_USB_CDROM
            let attachment = try VZDiskImageStorageDeviceAttachment(url: URL(fileURLWithPath: virtualDrive.path), readOnly: readOnly)
            let device = VZUSBMassStorageDevice(configuration: VZUSBMassStorageDeviceConfiguration(attachment: attachment))
            controller.attach(device: device) { error in
                if error == nil {
                    self.liveAttachedImages[virtualDrive.path] = device
                }
                uponCompletion(error)
            }
        } catch {
            uponCompletion(error)
        }
    }

    @available(macOS 15.0, *)
    func detachUSBImageFromVM(virtualDrive: VirtualDrive, uponCompletion: @escaping (Error?) -> Void) {
        guard let device = liveAttachedImages[virtualDrive.path] as? VZUSBMassStorageDevice, let controller = vzVirtualMachine?.usbControllers.first else {
            uponCompletion(nil)
            return
        }
        controller.detach(device: device) { error in
            // Still attached when the detach failed: kept, so that it is not attached a second time
            if error == nil {
                self.liveAttachedImages.removeValue(forKey: virtualDrive.path)
            }
            uponCompletion(error)
        }
    }

    @available(macOS 27.0, *)
    func passthroughAccessoryRemoved(registryID: UInt64) {
        #if arch(arm64)
            guard let device = passthroughDevices.removeValue(forKey: registryID) as? VZUSBPassthroughDevice else { return }
            vzVirtualMachine?.usbControllers.first?.detach(device: device) { _ in
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
                }
            }
        #endif
    }

    @available(macOS 27.0, *)
    func releasePassthroughDevices() {
        #if arch(arm64)
            let registryIDs = Array(passthroughDevices.keys)
            passthroughDevices.removeAll()
            for registryID in registryIDs {
                guard let accessory = UsbPassthroughManager.shared.accessory(withRegistryID: registryID) else { continue }
                accessory.close { error in
                    if let error {
                        NSLog("USB passthrough release failed: %@", String(describing: error))
                    }
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
                    }
                }
            }
        #endif
    }

    @available(macOS 27.0, *)
    func detachPassthroughDevicesBeforeSaving(completionHandler: @escaping () -> Void) {
        #if arch(arm64)
            guard let usbController = vzVirtualMachine?.usbControllers.first else {
                completionHandler()
                return
            }
            let group = DispatchGroup()
            for device in passthroughDevices.values.compactMap({ $0 as? VZUSBPassthroughDevice }) {
                group.enter()
                usbController.detach(device: device) { error in
                    if let error {
                        NSLog("USB passthrough detach before saving failed: %@", String(describing: error))
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main, execute: completionHandler)
        #endif
    }

    @available(macOS 27.0, *)
    func reattachSavedPassthroughDevices() {
        #if arch(arm64)
            guard let saved = managedVm.usbPassthroughDevices, !saved.isEmpty else { return }
            NSLog("USB passthrough: restoring saved devices %@", saved.joined(separator: ","))
            UsbPassthroughManager.shared.start(retryAfterFailure: true) {
                DispatchQueue.main.async {
                    self.restoreSavedPassthroughDevices()
                }
            }
        #endif
    }

    @available(macOS 27.0, *)
    func restoreSavedPassthroughDevices() {
        #if arch(arm64)
            guard isVMRunning(), let saved = managedVm.usbPassthroughDevices, !saved.isEmpty else { return }
            let candidates = UsbPassthroughManager.shared.candidates()
            var remaining = candidates.filter { !isPassthroughAttached(registryID: $0.registryID) && !pendingPassthroughIDs.contains($0.registryID) }
            var missing = saved
            for candidate in candidates where isPassthroughAttached(registryID: candidate.registryID) || pendingPassthroughIDs.contains(candidate.registryID) {
                if let index = missing.firstIndex(of: candidate.key) {
                    missing.remove(at: index)
                }
            }
            for key in missing {
                guard let index = remaining.firstIndex(where: { $0.key == key }) else { continue }
                let candidate = remaining.remove(at: index)
                attachPassthroughDevice(registryID: candidate.registryID, silent: true)
            }
        #endif
    }

    @available(macOS 27.0, *)
    func isPassthroughAttached(registryID: UInt64) -> Bool {
        #if arch(arm64)
            guard let device = passthroughDevices[registryID] as? VZUSBPassthroughDevice else { return false }
            let stillAttached = vzVirtualMachine?.usbControllers.first?.usbDevices.contains { $0.uuid == device.uuid } ?? false
            if !stillAttached {
                passthroughDevices.removeValue(forKey: registryID)
            }
            return stillAttached
        #else
            return false
        #endif
    }

    @available(macOS 27.0, *)
    func attachPassthroughDevice(registryID: UInt64, silent: Bool = false) {
        #if arch(arm64)
            guard passthroughDevices[registryID] == nil, !pendingPassthroughIDs.contains(registryID),
                  let accessory = UsbPassthroughManager.shared.accessory(withRegistryID: registryID),
                  let usbController = vzVirtualMachine?.usbControllers.first else { return }
            do {
                let device = try VZUSBPassthroughDevice(configuration: VZUSBPassthroughDeviceConfiguration(device: accessory))
                pendingPassthroughIDs.insert(registryID)
                usbController.attach(device: device) { error in
                    DispatchQueue.main.async {
                        self.pendingPassthroughIDs.remove(registryID)
                        if let error {
                            NSLog("USB passthrough attach failed: %@", String(describing: error))
                            if !silent {
                                Utils.showAlert(window: self.alertWindow, style: NSAlert.Style.critical, message: error.localizedDescription, virtualMachine: nil)
                            }
                        } else {
                            self.passthroughDevices[registryID] = device
                            NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
                        }
                    }
                }
            } catch {
                Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: error.localizedDescription, virtualMachine: nil)
            }
        #endif
    }

    @available(macOS 27.0, *)
    func detachPassthroughDevice(registryID: UInt64) {
        #if arch(arm64)
            guard let device = passthroughDevices[registryID] as? VZUSBPassthroughDevice, let usbController = vzVirtualMachine?.usbControllers.first else { return }
            usbController.detach(device: device) { _ in
                DispatchQueue.main.async {
                    self.passthroughDevices.removeValue(forKey: registryID)
                    NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
                }
            }
        #endif
    }

    @objc private func sharedFoldersChanged(_: Notification) {
        // The VM runs on the main queue, where its devices must be changed
        DispatchQueue.main.async {
            guard let device = self.vzVirtualMachine?.directorySharingDevices.compactMap({ $0 as? VZVirtioFileSystemDevice }).first(where: { $0.tag != VirtualizationFrameworkSupport.ROSETTA_TAG }) else { return }
            device.share = VirtualizationFrameworkSupport.createDirectoryShare(vm: self.managedVm)
        }
    }

    private static func readVersion(from fileDescriptor: Int32) -> String? {
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fileDescriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 256)
        while data.count < 4096 {
            let count = read(fileDescriptor, &buffer, buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0 ..< count])
        }
        let version = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? nil : version
    }

    private func stopVM(guestStopped: Bool, keepingVirtualMachine: Bool, uponCompletion: (((any Error)?) -> Void)?) {
        if #available(macOS 27.0, *) {
            releasePassthroughDevices()
        }
        if let stoppingVirtualMachine = vzVirtualMachine {
            stoppingVirtualMachine.stop(completionHandler: { error in
                // Restoring a snapshot goes on with the stopped VM and its network: everything else is released
                if !keepingVirtualMachine {
                    self.releaseVirtualMachine(stoppingVirtualMachine)
                }
                uponCompletion?(error)
            })
        } else {
            // Setup failed before the VM was created: the network acquired for it is released here
            if !keepingVirtualMachine {
                releaseNetworking()
            }
            uponCompletion?(nil)
        }
        if let vmViewController {
            vmViewController.stopVM(guestStopped)
        } else {
            // Headless: there is no VM window to clean up after the VM
            DispatchQueue.main.async {
                self.vmController?.cleanupStoppedVM(self.managedVm)
            }
        }
    }

    private func prepareAndStartVM() {
        installRosettaIfNeeded(uponCompletion: {
            guard self.acquireNetwork() else { return }
            self.decodeAndStartVM()
        })
    }

    private func installRosettaIfNeeded(uponCompletion: @escaping () -> Void) {
        guard VirtualizationFrameworkSupport.isRosettaInstallationNeeded(vm: managedVm) else {
            uponCompletion()
            return
        }
        // Without Rosetta the VM starts anyway, only without x86_64 support
        let message = String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.rosettaNotInstalled", comment: ""), managedVm.displayName)
        VirtualizationFrameworkSupport.installRosetta(window: alertWindow, vm: managedVm, message: message, uponCompletion: { _ in uponCompletion() })
    }

    private func acquireNetwork() -> Bool {
        guard managedVm.isNetworkEnabled, managedVm.networkDevice == QemuConstants.ATTACHMENT_VMNET else {
            return true
        }
        if #available(macOS 26.0, *) {
            do {
                try VmnetNetworkManager.shared.acquireNetwork(for: managedVm)
                return true
            } catch {
                Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: error.localizedDescription, completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
                return false
            }
        }
        Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.vmnetUnsupported", comment: ""), managedVm.displayName), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
        return false
    }

    private func decodeAndStartVM() {
        if Utils.isMacVMWithOSVirtualizationFramework(os: managedVm.os, subtype: managedVm.subtype) {
            #if arch(arm64)

                do {
                    vzVirtualMachine = try VirtualizationFrameworkMacOSSupport.decodeMacOSVirtualMachine(vm: managedVm)
                } catch {
                    decodeFailed(error)
                    return
                }

                if Utils.findMainDrive(managedVm.drives)?.isBlank() == true {
                    installAndStartVM()
                } else {
                    startOrResumeVM()
                }

            #endif
        } else if #available(macOS 13.0, *) {
            let installMedia = Utils.findUSBInstallDrive(managedVm.drives)
            var installPath: String? = nil
            if let installMedia {
                installPath = installMedia.path
            } else {
                installPath = ""
            }
            if Utils.isCloudInitSupported(managedVm) {
                // Built on every start, so that it always reflects the current provisioning information (or is removed without it)
                do {
                    try CloudInitVolume.update(for: managedVm)
                } catch {
                    Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("CloudInitVolume.creationFailed", comment: ""), error.localizedDescription), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
                    return
                }
            }
            let console = VirtualizationFrameworkSerialConsole()
            serialConsole = console
            do {
                vzVirtualMachine = try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: managedVm, installMedia: installPath ?? "", serialPort: console.makePortConfiguration())
            } catch {
                decodeFailed(error)
                return
            }
            startOrResumeVM()
        }
    }

    private func decodeFailed(_ error: any Error) {
        Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: startFailureMessage(error, resuming: false), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
    }

    #if arch(arm64)
        @available(macOS 14.0, *)
        private func pauseCompleted(_ error: (any Error)?) {
            if let error {
                saveFailed(error)
            } else {
                stopVM(guestStopped: true)
            }
        }

        @available(macOS 14.0, *)
        private func saveFailed(_ error: any Error) {
            let presenters: [NSViewController?] = [vmViewController, vmController]
            for presenter in presenters.compactMap(\.self) {
                for busyView in presenter.presentedViewControllers?.compactMap({ $0 as? VirtualizationFrameworkPauseResumeVMViewController }) ?? [] {
                    busyView.dismissInProgress = true
                    presenter.dismiss(busyView)
                }
            }
            if vzVirtualMachine?.state == .paused {
                resumeVM()
            }
            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.saveFailed", comment: ""), managedVm.displayName, error.localizedDescription), virtualMachine: managedVm)
        }
    #endif

    private func configureVmView() {
        vmView?.virtualMachine = vzVirtualMachine
        if #available(macOS 14.0, *) {
            vmView?.automaticallyReconfiguresDisplay = true
        }
        vmView?.capturesSystemKeys = true
    }

    private func handleVMStartWithOptions(error: (any Error)?) {
        if let error {
            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: startFailureMessage(error, resuming: false), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
        } else {
            if let provisioningInformation = managedVm.provisioningInformation {
                managedVm.guestUserName = provisioningInformation.userName
                provisioningInformation.cleanup()
                managedVm.provisioningInformation = nil
                managedVm.writeToPlist()
            }
            attachUSBDrives()
        }
    }

    private func handleVMStart(result: Result<Void, any Error>) {
        switch result {
        case let .failure(error):
            Utils.showAlert(window: alertWindow, style: NSAlert.Style.critical, message: startFailureMessage(error, resuming: false), completionHandler: { _ in self.stopVM(guestStopped: true) }, virtualMachine: managedVm)
        default:
            attachUSBDrives()
        }
    }

    private func startFailureMessage(_ error: any Error, resuming: Bool) -> String {
        if let error = error as? VZError, error.code == .virtualMachineLimitExceeded, managedVm.os == QemuConstants.OS_MAC {
            let runningMacVMs = ((NSApp.delegate as? AppDelegate)?.rootController?.runningVMs.keys.map(\.self) ?? [])
                .filter { $0.id != managedVm.id && $0.os == QemuConstants.OS_MAC && $0.type == MacMulatorConstants.APPLE_VM }
                .map(\.displayName)
            if runningMacVMs.isEmpty {
                return String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.macOSLimitReachedElsewhere", comment: ""), managedVm.displayName)
            }
            return String(format: NSLocalizedString("VirtualizationFrameworkVirtualMachineRunner.macOSLimitReached", comment: ""), managedVm.displayName, runningMacVMs.joined(separator: ", "))
        }
        let key = resuming ? "VirtualizationFrameworkVirtualMachineRunner.resumeFailed" : "VirtualizationFrameworkVirtualMachineRunner.startFailed"
        return String(format: NSLocalizedString(key, comment: ""), managedVm.displayName, error.localizedDescription)
    }

    private func attachUSBDrives() {
        attachUSBPassthroughDevices()
        if #available(macOS 15.0, *) {
            for drive in self.managedVm.drives {
                if drive.mediaType == QemuConstants.MEDIATYPE_USB {
                    self.attachUSBImageToVM(virtualDrive: drive)
                }
            }
        }
    }

    private func attachUSBPassthroughDevices() {
        if #available(macOS 27.0, *) {
            #if arch(arm64)
                for controller in vzVirtualMachine?.usbControllers ?? [] {
                    controller.delegate = self
                }
                reattachSavedPassthroughDevices()
            #endif
        }
    }

    /// Drops every reference to the stopped VZVirtualMachine, so that its configuration is deallocated.
    /// Linked clones attach disks through DiskImage objects opened in this process, whose file descriptors
    /// are shared with the Virtualization service: the service's lock on the overlay stays held until these
    /// objects are released, which would make the next start fail with "Cannot acquire exclusive lock".
    private func releaseVirtualMachine(_ stoppedVirtualMachine: VZVirtualMachine?) {
        guard let stoppedVirtualMachine, stoppedVirtualMachine === vzVirtualMachine else { return }
        if vmView?.virtualMachine === stoppedVirtualMachine {
            vmView?.virtualMachine = nil
        }
        stoppedVirtualMachine.delegate = nil
        hostSensorsPublisher.stop()
        vzVirtualMachine = nil
        liveAttachedImages.removeAll()
        releaseNetworking()
    }

    private func releaseNetworking() {
        if #available(macOS 26.0, *) {
            VmnetNetworkManager.shared.releaseNetwork(for: managedVm)
        }
    }

    private func startOrResumeVM() {
        if #available(macOS 14.0, *) {
            #if arch(arm64)
                let fileManager = FileManager.default
                if fileManager.fileExists(atPath: saveFileURL.path) {
                    restoreVirtualMachine()
                } else {
                    startVM()
                }
            #else
                startVM()
            #endif
        } else {
            startVM()
        }
    }

    private func installAndStartVM() {
        vmViewController?.performSegue(withIdentifier: MacMulatorConstants.SHOW_INSTALLING_OS_SEGUE, sender: self)
    }

    #if arch(arm64)
        @available(macOS 14.0, *)
        private func restoreVirtualMachine() {
            if let vmViewController {
                vmViewController.showResumingView()
            } else {
                vmController?.showBusyView(BusyViewInformation(operation: "Resuming", dismissalCriteria: { [weak self] in self?.isVMRunning() ?? true }, alertMessage: nil), for: self)
            }
            vzVirtualMachine?.restoreMachineStateFrom(url: saveFileURL, completionHandler: { error in
                let fileManager = FileManager.default
                try? fileManager.removeItem(at: self.saveFileURL)
                try? fileManager.removeItem(at: URL(fileURLWithPath: self.managedVm.path + "/" + MacMulatorConstants.SCREENSHOT_FILE_NAME))

                if error == nil {
                    self.resumeVM()
                } else {
                    self.startVM()
                }

                (self.vmViewController?.vmController ?? self.vmController)?.setRunningStatus(self.managedVm, true)
            })
        }
    #endif
}

@available(macOS 15.0, *)
extension VirtualizationFrameworkVirtualMachineRunner: LiveUSBImageAttaching {}

extension VirtualizationFrameworkVirtualMachineRunner: MacMulatorToolsVersionReporting {}

@available(macOS 27.0, *)
extension VirtualizationFrameworkVirtualMachineRunner: UsbPassthroughAttaching {}

#if arch(arm64)
    @available(macOS 27.0, *)
    extension VirtualizationFrameworkVirtualMachineRunner: VZUSBController.Delegate {
        func usbController(_: VZUSBController, usbPassthroughDeviceDidDisconnect device: VZUSBPassthroughDevice) {
            DispatchQueue.main.async {
                for (registryID, attached) in self.passthroughDevices {
                    if let attached = attached as? VZUSBPassthroughDevice, attached.uuid == device.uuid {
                        self.passthroughDevices.removeValue(forKey: registryID)
                    }
                }
                NotificationCenter.default.post(name: UsbPassthroughManager.didChangeNotification, object: nil)
            }
        }
    }
#endif
