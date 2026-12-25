//
//  AppDelegate.swift
//  MacMulator
//
//  Created by Vale on 26/01/21.
//

import Cocoa
import UniformTypeIdentifiers

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    @IBOutlet var preferencesMenuItem: NSMenuItem!
    @IBOutlet var preferencesSeparator: NSMenuItem!
    @IBOutlet var vmMenu: NSMenu!
    @IBOutlet var importFromParallelsMenuItem: NSMenuItem!
    @IBOutlet var importFromUTMMenuItem: NSMenuItem!
    @IBOutlet var startVMMenuItem: NSMenuItem!
    @IBOutlet var startVMInRecoveryMenuItem: NSMenuItem!
    @IBOutlet var stopVMMenuItem: NSMenuItem!
    @IBOutlet var pauseVMMenuItem: NSMenuItem!
    @IBOutlet var settingsMenuItem: NSMenuItem!
    @IBOutlet var cloneVMMemuItem: NSMenuItem!
    @IBOutlet var showVMInFinderMenuItem: NSMenuItem!
    @IBOutlet var exportMenuItem: NSMenuItem!
    @IBOutlet var exportToParallelsMenuItem: NSMenuItem!
    @IBOutlet var exportToUTMMenuItem: NSMenuItem!
    @IBOutlet var convertToQemuMenuItem: NSMenuItem!
    @IBOutlet var convertToAppleMenuItem: NSMenuItem!
    @IBOutlet var convertToTemplateMenuItem: NSMenuItem!
    @IBOutlet var convertToFullCloneMenuItem: NSMenuItem!
    @IBOutlet var usbDevicesMenuItem: NSMenuItem!
    @IBOutlet var usbAttachImageMenuItem: NSMenuItem!
    @IBOutlet var usbConfigureMenuItem: NSMenuItem!
    @IBOutlet var usbDetachImageMenuItem: NSMenuItem!
    @IBOutlet var snapshotsMenuItem: NSMenuItem!
    @IBOutlet var snapshotCreateMenuItem: NSMenuItem!
    @IBOutlet var snapshotsViewRestoreMenuItem: NSMenuItem!
    @IBOutlet var showConsoleOutputmenuItem: NSMenuItem!
    @IBOutlet var openScreenSessionMenuItem: NSMenuItem!
    @IBOutlet var openSSHSessionMenuItem: NSMenuItem!
    @IBOutlet var openTerminalSessionMenuItem: NSMenuItem!
    @IBOutlet var deleteVMMenuItem: NSMenuItem!
    @IBOutlet var installToolsMenuItem: NSMenuItem!
    @IBOutlet var installToolsSeparator: NSMenuItem!
    @IBOutlet var sharedFoldersMenuItem: NSMenuItem!
    @IBOutlet var addSharedFolderMenuItem: NSMenuItem!
    @IBOutlet var deleteSharedFolderMenuItem: NSMenuItem!
    @IBOutlet var configureSharedFoldersMenuItem: NSMenuItem!
    @IBOutlet var toolbarMenuItem: NSMenuItem!
    @IBOutlet var dockedToolbarMenuItem: NSMenuItem!
    @IBOutlet var floatingToolbarMenuItem: NSMenuItem!
    @IBOutlet var hideToolbarMenuItem: NSMenuItem!
    @IBOutlet var takeScreenshotMenuItem: NSMenuItem!

    private var savedVMs: [String]? = []
    private var toolsInstallsInProgress = Set<String>()
    private var toolsStatuses: [String: MacMulatorToolsStatus] = [:]
    private var toolsStatusRequests = Set<String>()
    private(set) var rootController: RootViewController?
    private var fileName: String?
    private(set) var initialized = false
    private var importExportOperation: ImportExportOperation?
    private var quitsAfterImportExport = false

    private static let usbPassthroughMenuTag = 2701
    private static let sharedFolderMenuTag = 2702

    @IBAction func preferencesMenuBarClicked(_: Any) {
        showPreferences(nil)
    }

    @IBAction func newVMMenuBarClicked(_: Any) {
        NSApp.mainWindow?.windowController?.performSegue(withIdentifier: MacMulatorConstants.NEW_VM_SEGUE, sender: self)
    }

    @IBAction func openVMMenuBarClicked(_: Any) {
        Utils.showFileSelector(contentTypes: [MacMulatorConstants.VM_CONTENT_TYPE], uponSelection: { panel in
            _ = self.application(NSApp, openFile: String(panel.url!.path))
        })
    }

    @IBAction func attachUSBImageMenuBarClicked(_: Any) {
        Utils.showFileSelector(contentTypes: Utils.IMAGE_TYPES_USB, uponSelection: { panel in
            if let path = panel.url?.path, let virtualMachine = rootController?.currentVm {
                attachUSBImage(path, to: virtualMachine)
            }
        })
    }

    @IBAction func createImageFromFolderMenuBarClicked(_: Any) {
        Utils.showDirectorySelector(uponSelection: { panel in
            guard let folderPath = panel.url?.path, let virtualMachine = rootController?.currentVm, let window = NSApp.mainWindow else { return }

            // The user picks where the image goes; in the App Store flavor this also grants the sandbox access to it
            let defaultPath = FolderImageCreator.defaultImagePath(for: folderPath)
            let savePanel = NSSavePanel()
            savePanel.directoryURL = URL(fileURLWithPath: (defaultPath as NSString).deletingLastPathComponent)
            savePanel.nameFieldStringValue = (defaultPath as NSString).lastPathComponent
            savePanel.allowedContentTypes = [UTType(filenameExtension: "iso") ?? .diskImage]
            savePanel.message = String(format: NSLocalizedString("AppDelegate.createImageFromFolderSaveMessage", comment: ""), virtualMachine.displayName)
            savePanel.beginSheetModal(for: window, completionHandler: { response in
                guard response == .OK, let imageURL = savePanel.url else { return }
                // The save panel already asked whether to replace an existing file
                try? FileManager.default.removeItem(at: imageURL)
                self.createImage(FolderImageCreator(folderPath: folderPath, imagePath: imageURL.path), for: virtualMachine, in: window)
            })
        })
    }

    @IBAction func detachUSBImageMenuBarClicked(_ sender: NSMenuItem) {
        let path = sender.title

        if let virtualMachine = rootController?.currentVm {
            let driveToRemove = virtualMachine.drives.first(where: { drive in drive.path == path })
            if driveToRemove != nil {
                virtualMachine.drives.remove(at: virtualMachine.drives.firstIndex(of: driveToRemove!)!)
                virtualMachine.writeToPlist()

                if rootController?.isVMRunning(virtualMachine) == true {
                    let runner = rootController?.getRunnerForRunningVM(virtualMachine)
                    if let runner = runner as? QemuRunner {
                        runner.detachUSBImageFromVM(virtualDrive: driveToRemove!) { error in
                            if let error {
                                Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.couldNotDetachImage", comment: ""), path, error.localizedDescription), virtualMachine: virtualMachine)
                            }
                        }
                    } else if #available(macOS 15.0, *), let runner = runner as? VirtualizationFrameworkVirtualMachineRunner {
                        runner.detachUSBImageFromVM(virtualDrive: driveToRemove!)
                    }
                }
                refreshVMMenus()
            }
        }
    }

    @available(macOS 27.0, *)
    @IBAction func toggleUSBPassthroughMenuBarClicked(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String: Any],
              let key = info["key"] as? String,
              let virtualMachine = rootController?.currentVm else { return }
        let registryID = (info["id"] as? NSNumber)?.uint64Value

        var saved = virtualMachine.usbPassthroughDevices ?? []
        var names = virtualMachine.usbPassthroughDeviceNames ?? [:]
        let runner = rootController?.isVMRunning(virtualMachine) == true ? rootController?.getRunnerForRunningVM(virtualMachine) as? VirtualizationFrameworkVirtualMachineRunner : nil
        if sender.state == .on {
            if let index = saved.firstIndex(of: key) {
                saved.remove(at: index)
            }
            if let registryID, runner?.isPassthroughAttached(registryID: registryID) == true {
                runner?.detachPassthroughDevice(registryID: registryID)
            }
        } else {
            saved.append(key)
            if let name = info["name"] as? String {
                names[key] = name
            }
            if let registryID, let runner, otherVMUsingPassthroughDevice(registryID, excluding: virtualMachine) == nil {
                runner.attachPassthroughDevice(registryID: registryID)
            }
        }
        names = names.filter { saved.contains($0.key) }
        virtualMachine.usbPassthroughDevices = saved
        virtualMachine.usbPassthroughDeviceNames = names
        virtualMachine.writeToPlist()
        refreshUSBPassthroughMenu()
    }

    @IBAction func installToolsMenuBarClicked(_: Any) {
        guard let virtualMachine = rootController?.currentVm, let runner = liveUSBImageRunner(for: virtualMachine),
              !toolsInstallsInProgress.contains(virtualMachine.id)
        else { return }
        let toolsName = MacMulatorConstants.MACMULATOR_TOOLS
        guard Bundle.main.path(forResource: QemuUtils.macMulatorToolsArchive(for: virtualMachine), ofType: nil) != nil else {
            Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.toolsNotFound", comment: ""), toolsName), virtualMachine: virtualMachine)
            return
        }
        let imagePath = QemuUtils.macMulatorToolsImagePath(for: virtualMachine)
        let attachedMessage = switch (virtualMachine.os, virtualMachine.type) {
        case (QemuConstants.OS_LINUX, MacMulatorConstants.APPLE_VM):
            "AppDelegate.toolsAttachedLinuxUSB"
        case (QemuConstants.OS_LINUX, _):
            "AppDelegate.toolsAttachedLinux"
        case (QemuConstants.OS_MAC, _):
            "AppDelegate.toolsAttachedMacOS"
        default:
            "AppDelegate.toolsAttached"
        }
        let showFailure = { (error: Error) in
            self.toolsInstallsInProgress.remove(virtualMachine.id)
            Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.couldNotAttachTools", comment: ""), toolsName, error.localizedDescription), virtualMachine: virtualMachine)
        }

        // Not added to the drives of the VM: the image is only needed until the tools are installed
        let toolsMediaType = QemuUtils.macMulatorToolsMediaType(for: virtualMachine)
        let toolsDrive = VirtualDrive(path: imagePath, name: toolsMediaType + "-tools", format: QemuConstants.FORMAT_RAW, mediaType: toolsMediaType, size: 0)
        let attach = {
            QemuUtils.macMulatorToolsQueue.async {
                do {
                    try QemuUtils.extractMacMulatorTools(for: virtualMachine)
                } catch {
                    DispatchQueue.main.async { showFailure(error) }
                    return
                }
                DispatchQueue.main.async {
                    runner.attachUSBImageToVM(virtualDrive: toolsDrive) { error in
                        if let error {
                            showFailure(error)
                        } else {
                            self.toolsInstallsInProgress.remove(virtualMachine.id)
                            Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.informational, message: String(format: NSLocalizedString(attachedMessage, comment: ""), toolsName), virtualMachine: virtualMachine)
                        }
                    }
                }
            }
        }
        toolsInstallsInProgress.insert(virtualMachine.id)
        if runner.isUSBImageAttachedLive(imagePath) {
            // The guest may have ejected the disc: insert it again
            runner.detachUSBImageFromVM(virtualDrive: toolsDrive) { error in
                if let error {
                    showFailure(error)
                } else {
                    attach()
                }
            }
        } else {
            attach()
        }
    }

    @IBAction func showSharedFolderInFinderMenuBarClicked(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
        }
    }

    @IBAction func addSharedFolderMenuBarClicked(_: Any) {
        Utils.showDirectorySelector(uponSelection: { panel in
            if let path = panel.url?.path, let virtualMachine = rootController?.currentVm {
                if Utils.isSharedFoldersLimitReached(virtualMachine, window: NSApp.mainWindow) {
                    return
                }
                if virtualMachine.containsSharedFolder(path) {
                    Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerSharedFolders.folderAlreadyShared", comment: ""), path), virtualMachine: virtualMachine)
                    return
                }
                virtualMachine.addSharedFolder(SharedFolder(path: path, readOnly: false))
                virtualMachine.writeToPlist()
            }
        })
    }

    @IBAction func deleteSharedFolderMenuBarClicked(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String, let virtualMachine = rootController?.currentVm {
            virtualMachine.removeSharedFolder(path)
            virtualMachine.writeToPlist()
        }
    }

    @IBAction func createNewSnapshotMenuBarClicked(_: Any) {
        rootController?.createVMSnapshot(sender: self)
    }

    @IBAction func viewRestoreSnapshotMenuBarClicked(_: Any) {}

    @IBAction func exportVMToParallelsMenuBarClicked(_: Any) {
        if #available(macOS 11.0, *) {
            Utils.showDirectorySelector(uponSelection: { panel in
                guard let vm = rootController?.currentVm, let destinationPath = panel.url?.path, closeSettingsWindows(of: vm) else { return }
                if VMImportExportHelper.losesTPMState(exportedToParallels: vm), !confirmImportExport(NSLocalizedString("AppDelegate.tpmStateNotKept", comment: ""), virtualMachine: vm) {
                    return
                }
                runImportExport(String(format: NSLocalizedString("AppDelegate.exportingToParallels", comment: ""), vm.displayName), failureKey: "AppDelegate.exportFailed", virtualMachine: vm, { operation, progress in
                    try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: destinationPath, operation: operation, progress: progress)
                }, uponSuccess: { _ in
                    if !self.quitsAfterImportExport {
                        Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.informational, message: NSLocalizedString("AppDelegate.exportToParallelsComplete", comment: ""), virtualMachine: vm)
                    }
                })
            })
        }
    }

    @IBAction func importVMFromParallelsMenuBarClicked(_: Any) {
        if #available(macOS 11.0, *) {
            Utils.showFileSelector(contentTypes: [VMImportExportHelper.PARALLELS_CONTENT_TYPE, VMImportExportHelper.PARALLELS_VM_CONTENT_TYPE], uponSelection: { panel in
                guard let sourcePath = panel.url?.path else { return }
                let check = VMImportExportHelper.checkParallelsImport(sourcePath: sourcePath)
                if !check.externalDisks.isEmpty, !confirmImportExport(String(format: NSLocalizedString("AppDelegate.importExternalDisks", comment: ""), check.externalDisks.map { "- " + $0 }.joined(separator: "\n")), virtualMachine: nil) {
                    return
                }
                if check.losesTPMState, !confirmImportExport(NSLocalizedString("AppDelegate.tpmStateNotKept", comment: ""), virtualMachine: nil) {
                    return
                }
                let name = ((sourcePath as NSString).lastPathComponent as NSString).deletingPathExtension
                // The disks of a Parallels VM are converted by qemu-img, which takes a while
                runImportExport(String(format: NSLocalizedString("AppDelegate.importingFromParallels", comment: ""), name), failureKey: "AppDelegate.importFailed", virtualMachine: nil, { operation, progress in
                    try VMImportExportHelper.importVmFromParallels(sourcePath: sourcePath, allowedExternalDisks: check.externalDisks, operation: operation, progress: progress)
                }, uponSuccess: { vm in
                    self.rootController?.addVirtualMachine(vm)
                })
            })
        }
    }

    @IBAction func exportVMToUTMMenuBarClicked(_: Any) {
        if #available(macOS 11.0, *) {
            Utils.showDirectorySelector(uponSelection: { panel in
                if let vm = rootController?.currentVm {
                    do {
                        try VMImportExportHelper.exportVmToUTM(vm: vm, destinationPath: panel.url!.path)
                        Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.informational, message: NSLocalizedString("AppDelegate.exportToUTMComplete", comment: ""), virtualMachine: vm)
                    } catch {
                        Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.exportFailed", comment: ""), error.localizedDescription), virtualMachine: vm)
                    }
                }
            })
        }
    }

    @IBAction func importVMFromUTMMenuBarClicked(_: Any) {
        if #available(macOS 11.0, *) {
            Utils.showFileSelector(contentTypes: [VMImportExportHelper.UTM_CONTENT_TYPE], uponSelection: { panel in
                do {
                    let vm = try VMImportExportHelper.importVmFromUTM(sourcePath: panel.url!.path)
                    rootController?.addVirtualMachine(vm)
                } catch {
                    Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.importFailed", comment: ""), error.localizedDescription), virtualMachine: nil)
                }
            })
        }
    }

    @IBAction func convertToQemuMenuBarClicked(_: Any) {
        if #available(macOS 13.0, *) {
            rootController?.convertToQemuMenuBarClicked(MacMulatorConstants.mainMenuSender)
            refreshVMMenus()
        }
    }

    @IBAction func convertToAppleMenuBarClicked(_: Any) {
        if #available(macOS 13.0, *) {
            rootController?.convertToAppleMenuBarClicked(MacMulatorConstants.mainMenuSender)
            refreshVMMenus()
        }
    }

    @IBAction func convertToTemplateMenuBarClicked(_: Any) {
        if #available(macOS 13.0, *) {
            rootController?.convertToTemplateMenuBarClicked(MacMulatorConstants.mainMenuSender)
            refreshVMMenus()
        }
    }

    @IBAction func convertToFullCloneMenuBarClicked(_: Any) {
        rootController?.convertToFullCloneMenuBarClicked(MacMulatorConstants.mainMenuSender)
        refreshVMMenus()
    }

    @IBAction func startVMMenuBarClicked(_: Any) {
        rootController?.startVMMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func startVMInRecoveryMenuBarClicked(_: Any) {
        rootController?.startVMInRecoveryMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func stopVMMenubarClicked(_: Any) {
        rootController?.stopVMMenubarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func editVMmenuBarClicked(_ sender: Any) {
        var tabIdentifier = "general"
        if sender as? NSMenuItem == usbConfigureMenuItem {
            tabIdentifier = "hardware"
        } else if sender as? NSMenuItem == snapshotsViewRestoreMenuItem {
            tabIdentifier = "snapshots"
        } else if sender as? NSMenuItem == configureSharedFoldersMenuItem {
            tabIdentifier = "sharedFolders"
        }

        rootController?.editVMmenuBarClicked(tabIdentifier) // The sender here determines which tab to show
    }

    @IBAction func showConsolemenuBarClicked(_: Any) {
        rootController?.showConsoleMenubarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func openScreenSessionMenuBarClicked(_: Any) {
        rootController?.openScreenSessionMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func openSSHSessionMenuBarClicked(_: Any) {
        rootController?.openSSHSessionMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func openTerminalSessionMenuBarClicked(_: Any) {
        rootController?.openTerminalSessionMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func deleteVMMenuBarClicked(_: Any) {
        rootController?.deleteVMMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func pauseVMMenuBarClicked(_: Any) {
        rootController?.pauseVMMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func cloneVMMenuBarClicked(_: Any) {
        rootController?.cloneVMMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func showVMInFinderMenuBarClicked(_: Any) {
        rootController?.showVMInFinderMenuBarClicked(MacMulatorConstants.mainMenuSender)
    }

    @IBAction func takeScreenshotMenuBarClicked(_: Any) {
        guard let vm = rootController?.currentVm else { return }
        displayController(for: vm)?.saveScreenshot()
    }

    @IBAction func dockToolbarMenuBarClicked(_: Any) {
        VMToolbarPreferences.mode = .docked
        VMToolbarPreferences.isHidden = false
    }

    @IBAction func floatToolbarMenuBarClicked(_: Any) {
        VMToolbarPreferences.mode = .floating
        VMToolbarPreferences.isHidden = false
    }

    @IBAction func toggleToolbarMenuBarClicked(_: Any) {
        VMToolbarPreferences.isHidden.toggle()
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        // Opened from the Finder or an open panel: keep the access to it across launches.
        SandboxBookmarks.remember(URL(fileURLWithPath: filename))
        if Utils.isVMBundle(filename) {
            if initialized {
                rootController?.addVirtualMachineFromFile(filename)
            } else {
                fileName = filename
            }
            return true
        } else {
            Utils.showAlert(window: sender.mainWindow, style: NSAlert.Style.warning, message: String(format: NSLocalizedString("AppDelegate.cannotOpenFile", comment: ""), filename), virtualMachine: nil)
            return false
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        updateAboutMenuItemTitle()
        vmMenu.delegate = self
        toolbarMenuItem.submenu?.delegate = self

        if #available(macOS 27.0, *) {
            #if arch(arm64)
                NotificationCenter.default.addObserver(forName: UsbPassthroughManager.didConnectNotification, object: nil, queue: .main) { [weak self] _ in
                    for runner in self?.rootController?.runningVMs.values ?? [:].values {
                        (runner as? VirtualizationFrameworkVirtualMachineRunner)?.restoreSavedPassthroughDevices()
                    }
                }
                NotificationCenter.default.addObserver(forName: UsbPassthroughManager.didRemoveNotification, object: nil, queue: .main) { [weak self] notification in
                    if let registryID = (notification.userInfo?["registryID"] as? NSNumber)?.uint64Value {
                        for runner in self?.rootController?.runningVMs.values ?? [:].values {
                            (runner as? VirtualizationFrameworkVirtualMachineRunner)?.passthroughAccessoryRemoved(registryID: registryID)
                        }
                    }
                }
                NotificationCenter.default.addObserver(forName: UsbPassthroughManager.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.refreshUSBPassthroughMenu()
                }
            #endif
        }
        NotificationCenter.default.addObserver(forName: MacMulatorConstants.SHARED_FOLDERS_CHANGED_NOTIFICATION, object: nil, queue: .main) { [weak self] _ in
            self?.refreshVMMenus()
        }
        let userDefaults = UserDefaults.standard

        // Before touching any VM file: regain access to the folders and files the user picked (App Store flavor).
        SandboxBookmarks.restoreAll()
        setupDefaultsPreferences(userDefaults)

        // Only one instance at a time can work on a workspace.
        guard openWorkspace() else {
            NSApp.terminate(self)
            return
        }

        savedVMs = WorkspaceState.shared.savedVMs

        let qemuPath = QemuUtils.getQemuPath()
        let vmPaths = savedVMs ?? []

        // Probing QEMU spawns many processes and the cache is locked meanwhile: do it off the main thread,
        // so that the window renders immediately, and load the VMs once the capabilities are cached.
        DispatchQueue.global(qos: .userInitiated).async {
            // Qemu processes left behind by a MacMulator that crashed still hold the disk images and the CPU
            for path in vmPaths {
                QemuRunner.terminateOrphanedProcesses(forVMAt: path)
            }
            _ = QemuCapabilities.getInstance(forQemuPath: qemuPath)
            for path in vmPaths {
                if FileManager.default.fileExists(atPath: path + "/" + MacMulatorConstants.INFO_PLIST), let vm = VirtualMachine.readFromPlist(path, MacMulatorConstants.INFO_PLIST) {
                    _ = QemuCapabilities.getInstance(forQemuPath: QemuUtils.getQemuPath(for: vm))
                }
            }
            DispatchQueue.main.async {
                self.completeStartup()
            }
        }
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        if importExportOperation != nil {
            guard confirmQuitDuringImportExport() else { return .terminateCancel }
            // It may have ended while the alert was open
            if let importExportOperation {
                // MacMulator quits as soon as the operation has removed its files
                quitsAfterImportExport = true
                importExportOperation.cancel()
                return .terminateCancel
            }
        }
        if let rootController {
            if rootController.areThereRunningVMs() {
                let response = Utils.showPrompt(window: rootController.view.window!, style: NSAlert.Style.warning, message: NSLocalizedString("AppDelegate.youHaveRunningVMs", comment: ""), virtualMachine: nil)
                if response.rawValue != Utils.ALERT_RESP_OK {
                    return NSApplication.TerminateReply.terminateCancel
                } else {
                    // Quitting right away would leave behind the Qemu processes that are still shutting down
                    var replied = false
                    let reply = {
                        guard !replied else { return }
                        replied = true
                        NSApp.reply(toApplicationShouldTerminate: true)
                    }
                    rootController.killAllRunningVMs(uponCompletion: reply)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: reply)
                    return .terminateLater
                }
            }
        }

        return .terminateNow
    }

    func applicationWillTerminate(_: Notification) {
        persistSavedVMs()

        // Useful in Development to replicate the startup of a clean installation of MacMulator
        // resetDefaults();
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }

    func refreshUSBPassthroughMenu() {
        #if arch(arm64)
            guard let submenu = usbDevicesMenuItem?.submenu else { return }
            submenu.autoenablesItems = false
            for item in submenu.items where item.tag == AppDelegate.usbPassthroughMenuTag {
                submenu.removeItem(item)
            }

            guard let virtualMachine = rootController?.currentVm, virtualMachine.type == MacMulatorConstants.APPLE_VM else { return }

            var newItems: [NSMenuItem] = []
            if #available(macOS 27.0, *) {
                UsbPassthroughManager.shared.start()
                let runner = rootController?.isVMRunning(virtualMachine) == true ? rootController?.getRunnerForRunningVM(virtualMachine) as? VirtualizationFrameworkVirtualMachineRunner : nil

                let candidates = UsbPassthroughManager.shared.candidates()
                var autoAttachCounts: [String: Int] = [:]
                for key in virtualMachine.usbPassthroughDevices ?? [] {
                    autoAttachCounts[key, default: 0] += 1
                }

                if candidates.isEmpty, autoAttachCounts.isEmpty {
                    let emptyTitle = UsbPassthroughManager.shared.lastError ?? NSLocalizedString("AppDelegate.noUsbDevices", comment: "")
                    let emptyItem = NSMenuItem(title: emptyTitle, action: nil, keyEquivalent: "")
                    emptyItem.isEnabled = false
                    newItems.append(emptyItem)
                }
                var names = virtualMachine.usbPassthroughDeviceNames ?? [:]
                var namesChanged = false
                for candidate in candidates where autoAttachCounts[candidate.key] != nil && names[candidate.key] != candidate.name {
                    names[candidate.key] = candidate.name
                    namesChanged = true
                }
                if namesChanged {
                    virtualMachine.usbPassthroughDeviceNames = names
                    virtualMachine.writeToPlist()
                }
                let attachedIDs = Set(candidates.filter {
                    runner?.isPassthroughAttached(registryID: $0.registryID) == true
                }.map(\.registryID))
                let orderedCandidates = candidates.filter { attachedIDs.contains($0.registryID) }
                    + candidates.filter { !attachedIDs.contains($0.registryID) }
                for candidate in orderedCandidates {
                    let item = NSMenuItem(title: candidate.name, action: #selector(toggleUSBPassthroughMenuBarClicked(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = ["key": candidate.key, "id": NSNumber(value: candidate.registryID), "name": candidate.name] as [String: Any]
                    item.isEnabled = true
                    if let count = autoAttachCounts[candidate.key], count > 0 {
                        autoAttachCounts[candidate.key] = count - 1
                        item.state = .on
                    }
                    if runner?.isPassthroughAttached(registryID: candidate.registryID) != true, let holder = otherVMUsingPassthroughDevice(candidate.registryID, excluding: virtualMachine) {
                        item.title = String(format: NSLocalizedString("AppDelegate.deviceInUse", comment: ""), candidate.name, holder.displayName)
                        item.isEnabled = false
                        item.state = .off
                    }
                    newItems.append(item)
                }
                for (key, count) in autoAttachCounts.sorted(by: { $0.key < $1.key }) where count > 0 {
                    for _ in 0 ..< count {
                        let item = NSMenuItem(title: String(format: NSLocalizedString("AppDelegate.deviceNotConnected", comment: ""), names[key] ?? key), action: nil, keyEquivalent: "")
                        item.isEnabled = false
                        item.state = .off
                        newItems.append(item)
                    }
                }
            } else {
                return
            }

            newItems.append(NSMenuItem.separator())
            for (index, item) in newItems.enumerated() {
                item.tag = AppDelegate.usbPassthroughMenuTag
                submenu.insertItem(item, at: index)
            }
        #endif
    }

    func showPreferences(_ request: PreferencesRequest?) {
        if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentViewController is PreferencesTabViewController }) {
            (window.contentViewController as? PreferencesTabViewController)?.apply(request)
            window.makeKeyAndOrderFront(self)
            return
        }
        // Through the main window, which owns the segue, whichever window is in front
        rootController?.view.window?.windowController?.performSegue(withIdentifier: MacMulatorConstants.PREFERENCES_SEGUE, sender: request)
    }

    func refreshVMMenus() {
        defer {
            if importExportOperation != nil {
                disableMenusForImportExport()
            }
            refreshUSBPassthroughMenu()
            NotificationCenter.default.post(name: MacMulatorConstants.VM_MENUS_REFRESHED_NOTIFICATION, object: nil)
        }
        vmMenu.autoenablesItems = false
        preferencesMenuItem.isHidden = !PreferencesTabViewController.hasTabs()
        preferencesSeparator.isHidden = !PreferencesTabViewController.hasTabs()
        importFromParallelsMenuItem.isEnabled = true
        importFromUTMMenuItem.isEnabled = true
        deleteVMMenuItem.isEnabled = true

        guard let rootController else { return }

        #if arch(x86_64)
            startVMInRecoveryMenuItem.isHidden = true
        #endif

        guard let vm = rootController.currentVm else {
            updateMenusForNoVM()
            return
        }

        if Utils.isVMTemplate(vm) {
            updateMenusForTemplate()
        } else {
            updateMenusForVM(vm, rootController: rootController)
        }
    }

    func rootControllerDidFinishLoading(_ rootController: RootViewController) {
        self.rootController = rootController
        refreshVMMenus()
    }

    func addSavedVM(_ savedVM: String) {
        let vmToSave = Utils.unescape(savedVM)
        if !(savedVMs!.contains(vmToSave)) {
            savedVMs!.append(vmToSave)
        }

        persistSavedVMs()
    }

    func replaceSavedVM(_ oldPath: String, with newPath: String) {
        let oldPath = Utils.unescape(oldPath)
        if let index = savedVMs?.firstIndex(of: oldPath) {
            savedVMs?[index] = Utils.unescape(newPath)
        } else {
            addSavedVM(newPath)
        }
        persistSavedVMs()
    }

    func removeSavedVM(_ savedVM: String, deleteFiles: Bool) {
        let vmToRemove = Utils.unescape(savedVM)
        if let index = savedVMs?.firstIndex(of: vmToRemove) {
            savedVMs?.remove(at: index)
        }

        if deleteFiles {
            do {
                try FileManager.default.removeItem(at: URL(fileURLWithPath: savedVM))
            } catch {
                print(String(format: NSLocalizedString("AppDelegate.errorDeleting", comment: ""), savedVM, error.localizedDescription))
            }
        }

        persistSavedVMs()
    }

    func moveSavedVm(at originalRow: Int, to newRow: Int) {
        let vm = savedVMs?.remove(at: originalRow)
        savedVMs?.insert(vm!, at: newRow)

        persistSavedVMs()
    }

    func reloadSavedVMs() {
        savedVMs = WorkspaceState.shared.savedVMs
        rootController?.removeAllVirtualMachines()
        setupSavedVMs()
        rootController?.startupCompleted()
    }

    private func toolsMenuTitle(_ status: MacMulatorToolsStatus) -> String {
        let key = switch status {
        case .notInstalled:
            "AppDelegate.installTools"
        case .outdated:
            "AppDelegate.updateTools"
        case .upToDate:
            "AppDelegate.reinstallTools"
        }
        return String(format: NSLocalizedString(key, comment: ""), MacMulatorConstants.MACMULATOR_TOOLS)
    }

    private func refreshToolsStatus() {
        guard let vm = rootController?.currentVm, Utils.isMacMulatorToolsSupported(vm), rootController?.isVMRunning(vm) == true,
              let runner = rootController?.getRunnerForRunningVM(vm) as? MacMulatorToolsVersionReporting,
              !toolsStatusRequests.contains(vm.id)
        else { return }
        toolsStatusRequests.insert(vm.id)
        runner.installedMacMulatorToolsVersion { version in
            self.toolsStatusRequests.remove(vm.id)
            self.toolsStatuses[vm.id] = QemuUtils.macMulatorToolsStatus(installedVersion: version)
            // The menu may be open: its title changes in place
            if self.rootController?.currentVm === vm {
                self.installToolsMenuItem.title = self.toolsMenuTitle(self.toolsStatuses[vm.id] ?? .notInstalled)
            }
        }
    }

    private func liveUSBImageRunner(for vm: VirtualMachine) -> LiveUSBImageAttaching? {
        let runner = rootController?.getRunnerForRunningVM(vm)
        if let runner = runner as? QemuRunner {
            return runner
        }
        if #available(macOS 15.0, *), let runner = runner as? VirtualizationFrameworkVirtualMachineRunner {
            return runner
        }
        return nil
    }

    @available(macOS 27.0, *)
    private func otherVMUsingPassthroughDevice(_ registryID: UInt64, excluding current: VirtualMachine) -> VirtualMachine? {
        guard let running = rootController?.runningVMs else { return nil }
        for (vm, runner) in running where vm != current {
            if let vfRunner = runner as? VirtualizationFrameworkVirtualMachineRunner, vfRunner.isPassthroughAttached(registryID: registryID) {
                return vm
            }
        }
        return nil
    }

    private func displayController(for vm: VirtualMachine) -> RunningVMManagerViewController? {
        NSApp.windows.lazy.compactMap { $0.contentViewController as? RunningVMManagerViewController }.first { $0.virtualMachine === vm }
    }

    private func refreshToolbarMenu() {
        dockedToolbarMenuItem.state = VMToolbarPreferences.mode == .docked ? .on : .off
        floatingToolbarMenuItem.state = VMToolbarPreferences.mode == .floating ? .on : .off
        hideToolbarMenuItem.title = NSLocalizedString(VMToolbarPreferences.isHidden ? "AppDelegate.showToolbar" : "AppDelegate.hideToolbar", comment: "")
    }

    private func updateMenusForNoVM() {
        pauseVMMenuItem.isEnabled = false
        takeScreenshotMenuItem.isEnabled = false
        startVMMenuItem.isEnabled = false
        startVMInRecoveryMenuItem.isEnabled = false
        stopVMMenuItem.isEnabled = false
        settingsMenuItem.isEnabled = false
        cloneVMMemuItem.isEnabled = false
        showVMInFinderMenuItem.isEnabled = false
        exportMenuItem.isEnabled = false
        convertToQemuMenuItem.isEnabled = false
        convertToAppleMenuItem.isEnabled = false
        convertToFullCloneMenuItem.isHidden = false
        convertToFullCloneMenuItem.isEnabled = false
        snapshotsMenuItem.isEnabled = false
        snapshotCreateMenuItem.isEnabled = false
        snapshotsViewRestoreMenuItem.isEnabled = false
        usbDevicesMenuItem.isEnabled = false
        sharedFoldersMenuItem.isEnabled = false
        installToolsMenuItem.isHidden = true
        installToolsSeparator.isHidden = true
        showConsoleOutputmenuItem.isEnabled = false
        openScreenSessionMenuItem.isEnabled = false
        openSSHSessionMenuItem.isEnabled = false
        openTerminalSessionMenuItem.isEnabled = false
    }

    private func updateMenusForTemplate() {
        pauseVMMenuItem.isEnabled = false
        takeScreenshotMenuItem.isEnabled = false
        startVMMenuItem.isEnabled = false
        startVMInRecoveryMenuItem.isEnabled = false
        stopVMMenuItem.isEnabled = false
        settingsMenuItem.isEnabled = true
        cloneVMMemuItem.isEnabled = true
        showVMInFinderMenuItem.isEnabled = true
        exportMenuItem.isEnabled = false
        convertToQemuMenuItem.isEnabled = false
        convertToAppleMenuItem.isEnabled = false
        convertToTemplateMenuItem.isEnabled = false
        convertToFullCloneMenuItem.isHidden = false
        convertToFullCloneMenuItem.isEnabled = false
        snapshotsMenuItem.isEnabled = false
        snapshotCreateMenuItem.isEnabled = false
        snapshotsViewRestoreMenuItem.isEnabled = false
        usbDevicesMenuItem.isEnabled = false
        sharedFoldersMenuItem.isEnabled = false
        installToolsMenuItem.isHidden = true
        installToolsSeparator.isHidden = true
        showConsoleOutputmenuItem.isEnabled = false
        openScreenSessionMenuItem.isEnabled = false
        openSSHSessionMenuItem.isEnabled = false
        openTerminalSessionMenuItem.isEnabled = false
    }

    private func updateMenusForVM(_ vm: VirtualMachine, rootController: RootViewController) {
        let isRunning = rootController.isCurrentVMRunning()
        let canConvert = !rootController.isVMRunningOrPaused(vm)

        cloneVMMemuItem.isEnabled = !isRunning
        showVMInFinderMenuItem.isEnabled = true
        settingsMenuItem.isEnabled = true
        snapshotsMenuItem.isEnabled = true
        snapshotCreateMenuItem.isEnabled = !isRunning || Utils.areLiveSnapshotsSupported(vm)
        snapshotsViewRestoreMenuItem.isEnabled = true

        updatePowerMenus(for: vm, isRunning: isRunning)
        updateExportImportMenus(for: vm, isStopped: canConvert)
        updateConversionMenus(for: vm, canConvert: canConvert, rootController: rootController)
        updateUSBMenus(for: vm)
        updateSharedFoldersMenu(for: vm, canEdit: canConvert || Utils.isSharedFoldersLiveEditSupported(vm))
        installToolsMenuItem.isHidden = !Utils.isMacMulatorToolsSupported(vm)
        installToolsSeparator.isHidden = !Utils.isMacMulatorToolsSupported(vm)
        installToolsMenuItem.isEnabled = isRunning
        takeScreenshotMenuItem.isEnabled = isRunning && displayController(for: vm) != nil
        installToolsMenuItem.title = toolsMenuTitle(toolsStatuses[vm.id] ?? .notInstalled)
        updateSessionMenus(for: vm, isRunning: isRunning)
    }

    private func updateSessionMenus(for vm: VirtualMachine, isRunning running: Bool) {
        let actions = VMSessionActions(vm: vm, isRunning: running)
        openScreenSessionMenuItem.title = actions.screenTitle
        for (item, action) in [(openScreenSessionMenuItem, actions.screen), (openSSHSessionMenuItem, actions.ssh), (openTerminalSessionMenuItem, actions.terminal)] {
            item?.isHidden = action.isHidden
            item?.isEnabled = action.isEnabled
        }
    }

    private func updatePowerMenus(for vm: VirtualMachine, isRunning: Bool) {
        if isRunning {
            pauseVMMenuItem.isEnabled = Utils.isPauseSupported(vm)
            startVMMenuItem.isEnabled = false
            #if arch(arm64)
                startVMInRecoveryMenuItem.isEnabled = false
            #endif
            stopVMMenuItem.isEnabled = true
        } else {
            pauseVMMenuItem.isEnabled = false
            startVMMenuItem.isEnabled = Utils.isVMAvailable(vm)
            #if arch(arm64)
                startVMInRecoveryMenuItem.isEnabled = Utils.isFullFeaturedMacOSVM(vm)
            #endif
            stopVMMenuItem.isEnabled = false
        }
    }

    private func updateExportImportMenus(for vm: VirtualMachine, isStopped: Bool) {
        let isParallelsVM = Utils.isParallelsExportSupported(vm)
        let isUTMVM = vm.type == MacMulatorConstants.APPLE_VM || vm.type == MacMulatorConstants.QEMU_VM
        let canExportToParallels = isStopped && isParallelsVM
        let canExportToUTM = isStopped && Utils.isUTMExportSupported(vm)
        exportMenuItem.isEnabled = canExportToParallels || canExportToUTM
        exportToParallelsMenuItem.isHidden = !isParallelsVM
        exportToParallelsMenuItem.isEnabled = canExportToParallels
        exportToUTMMenuItem.isHidden = !isUTMVM
        exportToUTMMenuItem.isEnabled = canExportToUTM
    }

    private func updateConversionMenus(for vm: VirtualMachine, canConvert: Bool, rootController: RootViewController) {
        var appleTemplatesSupported = false
        if #available(macOS 27.0, *) {
            appleTemplatesSupported = true
        }
        convertToTemplateMenuItem.isEnabled = canConvert && !rootController.isVMPaused(vm) && (vm.type == MacMulatorConstants.QEMU_VM || (vm.type == MacMulatorConstants.APPLE_VM && appleTemplatesSupported))
        convertToFullCloneMenuItem.isHidden = !Utils.isFullCloneConversionSupported(vm)
        convertToFullCloneMenuItem.isEnabled = !rootController.isVMRunning(vm) && vm.hasLinkedDrives

        if vm.type == MacMulatorConstants.APPLE_VM {
            convertToQemuMenuItem.isEnabled = canConvert && !vm.hasLinkedDrives && !Utils.isMacVMWithOSVirtualizationFramework(os: vm.os, subtype: vm.subtype)
            convertToAppleMenuItem.isEnabled = false
        } else if vm.type == MacMulatorConstants.QEMU_VM {
            convertToQemuMenuItem.isEnabled = false
            convertToAppleMenuItem.isEnabled = canConvert && !vm.hasLinkedDrives && vm.os == QemuConstants.OS_LINUX
        } else {
            convertToQemuMenuItem.isEnabled = false
            convertToAppleMenuItem.isEnabled = false
        }
    }

    private func updateUSBMenus(for vm: VirtualMachine) {
        guard Utils.isUSBImageAttachSupported(vm) else {
            usbDevicesMenuItem.isEnabled = false
            return
        }

        usbDevicesMenuItem.isEnabled = true
        let usbMediaTypes = Utils.isQemuVirtualMachine(vm) ? [QemuConstants.MEDIATYPE_USB, QemuConstants.MEDIATYPE_USB_CDROM] : [QemuConstants.MEDIATYPE_USB]
        let usbDrives = vm.drives.filter { usbMediaTypes.contains($0.mediaType) }.map(\.path)
        updateDetachImageMenu(usbDrives: usbDrives)
    }

    private func createImage(_ creator: FolderImageCreator, for virtualMachine: VirtualMachine, in window: NSWindow) {
        guard let progressController = NSStoryboard(name: "EditVM", bundle: nil).instantiateController(withIdentifier: MacMulatorConstants.CREATE_IMAGE_FROM_FOLDER_CONTROLLER) as? CreateImageFromFolderViewController else { return }

        progressController.setCreator(creator, uponCompletion: { error in
            if let error {
                Utils.showAlert(window: window, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("AppDelegate.createImageFromFolderFailed", comment: ""), creator.folderPath, error), virtualMachine: virtualMachine)
            } else {
                SandboxBookmarks.remember(URL(fileURLWithPath: creator.imagePath))
                self.attachUSBImage(creator.imagePath, to: virtualMachine)
            }
        })
        window.contentViewController?.presentAsSheet(progressController)
    }

    private func attachUSBImage(_ path: String, to virtualMachine: VirtualMachine) {
        guard let newDrive = DriveEditHelper.usbDrive(forImageAt: path, in: virtualMachine) else {
            Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("EditVMViewControllerHardware.imageAlreadyLoaded", comment: ""), path), virtualMachine: nil)
            return
        }
        virtualMachine.drives.append(newDrive)
        virtualMachine.writeToPlist()

        rootController?.attachUSBImageToVM(MacMulatorConstants.mainMenuSender, newDrive, to: virtualMachine)
        refreshVMMenus()
    }

    private func updateDetachImageMenu(usbDrives: [String]) {
        usbDetachImageMenuItem.isHidden = usbDrives.isEmpty
        usbDetachImageMenuItem.submenu?.removeAllItems()
        for title in usbDrives where !(usbDetachImageMenuItem.submenu?.items.contains(where: { $0.title == title }) ?? false) {
            usbDetachImageMenuItem.submenu?.addItem(NSMenuItem(title: title, action: #selector(detachUSBImageMenuBarClicked(_:)), keyEquivalent: ""))
        }
    }

    private func updateSharedFoldersMenu(for vm: VirtualMachine, canEdit: Bool) {
        guard let submenu = sharedFoldersMenuItem.submenu else { return }
        sharedFoldersMenuItem.isEnabled = Utils.isSharedFoldersSupported(vm)
        for item in submenu.items where item.tag == AppDelegate.sharedFolderMenuTag {
            submenu.removeItem(item)
        }

        let sharedFolders = vm.sharedFolders ?? []
        var folderItems: [NSMenuItem] = []
        if sharedFolders.isEmpty {
            let emptyItem = NSMenuItem(title: NSLocalizedString("AppDelegate.noSharedFolders", comment: ""), action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            folderItems.append(emptyItem)
        }
        for sharedFolder in sharedFolders {
            let item = NSMenuItem(title: sharedFolder.name, action: #selector(showSharedFolderInFinderMenuBarClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sharedFolder.path
            item.toolTip = sharedFolder.path
            let icon = NSWorkspace.shared.icon(forFile: sharedFolder.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            folderItems.append(item)
        }
        for (index, item) in folderItems.enumerated() {
            item.tag = AppDelegate.sharedFolderMenuTag
            submenu.insertItem(item, at: index)
        }

        addSharedFolderMenuItem.isEnabled = canEdit
        deleteSharedFolderMenuItem.isEnabled = canEdit && !sharedFolders.isEmpty
        deleteSharedFolderMenuItem.submenu?.removeAllItems()
        for sharedFolder in sharedFolders {
            let item = NSMenuItem(title: sharedFolder.path, action: #selector(deleteSharedFolderMenuBarClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sharedFolder.path
            deleteSharedFolderMenuItem.submenu?.addItem(item)
        }
    }

    private func updateAboutMenuItemTitle() {
        guard let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
              let aboutItem = NSApp.mainMenu?.items.first?.submenu?.items.first
        else {
            return
        }
        aboutItem.title = aboutItem.title.replacingOccurrences(of: "MacMulator", with: productName)
    }

    private func completeStartup() {
        setupSavedVMs()

        initialized = true

        if let fileName {
            rootController?.addVirtualMachineFromFile(fileName)
        }

        rootController?.startupCompleted()
    }

    private func resetDefaults() {
        let defaults = UserDefaults.standard
        let dictionary = defaults.dictionaryRepresentation()
        for key in dictionary.keys {
            defaults.removeObject(forKey: key)
        }
    }

    private func setupSavedVMs() {
        let filemanager = FileManager.default
        var toRemove: [Int] = []
        for savedVM in savedVMs! {
            if filemanager.fileExists(atPath: savedVM), Utils.isVMBundle(savedVM) {
                rootController?.addVirtualMachineFromFile(savedVM)
            } else {
                toRemove.append((savedVMs?.lastIndex(of: savedVM))!)
            }
        }

        if let controller = rootController, controller.getVirtualMachinesCount() > 0 {
            rootController?.setCurrentVirtualMachine(rootController?.virtualMachines[0])
        }

        if toRemove.count > 0 {
            var removed: [String] = []
            toRemove.reverse()
            for index in toRemove {
                removed.append((savedVMs?.remove(at: index))!)
            }

            Utils.showAlert(window: (rootController?.view.window)!, style: NSAlert.Style.informational, message: String(format: NSLocalizedString("AppDelegate.couldNotFindExistingVMs", comment: ""), removed.joined(separator: ", ")), virtualMachine: nil)

            persistSavedVMs()
        }
    }

    private func openWorkspace() -> Bool {
        let userDefaults = UserDefaults.standard
        let originalFolderPreference = userDefaults.string(forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH)

        while true {
            let stateFilePath = Utils.getAppStateFilePath()
            let workspaceFolder = Utils.getParentDir(stateFilePath)
            let message: String
            switch WorkspaceState.lockStateFile(atPath: stateFilePath) {
            case let .locked(handle):
                WorkspaceState.shared.open(handle, atPath: stateFilePath)
                return true
            case .inUse:
                message = String(format: NSLocalizedString("AppDelegate.workspaceInUse", comment: ""), workspaceFolder)
            case let .failed(reason):
                message = String(format: NSLocalizedString("AppDelegate.workspaceNotAccessible", comment: ""), workspaceFolder, reason)
            }

            guard let newFolder = askForAnotherWorkspaceFolder(message, proposedFolder: workspaceFolder) else {
                // Quitting: keep the workspace folder the user had chosen in Preferences.
                userDefaults.set(originalFolderPreference, forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH)
                return false
            }
            userDefaults.set(Utils.escape(newFolder), forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH)
        }
    }

    private func askForAnotherWorkspaceFolder(_ message: String, proposedFolder: String) -> String? {
        let picker = WorkspaceFolderPicker(folder: proposedFolder)

        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = message
        alert.informativeText = NSLocalizedString("AppDelegate.chooseAnotherWorkspace", comment: "")
        alert.accessoryView = picker.view
        alert.addButton(withTitle: NSLocalizedString("AppDelegate.changeWorkspace", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("AppDelegate.quit", comment: ""))
        alert.window.initialFirstResponder = picker.folderField

        while alert.runModal() == .alertFirstButtonReturn {
            let folder = Utils.cleanFolderPath((picker.folderField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath)
            if !folder.isEmpty {
                return folder
            }
        }
        return nil
    }

    private func persistSavedVMs() {
        WorkspaceState.shared.savedVMs = savedVMs ?? []
        WorkspaceState.shared.save()
    }

    private func setupDefaultsPreferences(_ userDefaults: UserDefaults) {
        if userDefaults.value(forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH) == nil {
            userDefaults.set(Utils.getDefaultVmFolderPath(), forKey: MacMulatorConstants.PREFERENCE_KEY_VMS_FOLDER_PATH)
        }
    }

    private func showImportExportProgress(_ message: String) -> ConvertVMViewController? {
        guard let progressSheet = NSStoryboard(name: "MainContent", bundle: nil).instantiateController(withIdentifier: MacMulatorConstants.CONVERT_VM_CONTROLLER) as? ConvertVMViewController else { return nil }

        progressSheet.setMessage(message)
        rootController?.presentAsSheet(progressSheet)
        // Sheets keep the application from quitting: here applicationShouldTerminate asks what to do
        progressSheet.view.window?.preventsApplicationTerminationWhenModal = false
        return progressSheet
    }

    private func runImportExport<T>(_ message: String, failureKey: String, virtualMachine: VirtualMachine?, _ work: @escaping (ImportExportOperation, @escaping (Double) -> Void) throws -> T, uponSuccess: @escaping (T) -> Void) {
        guard importExportOperation == nil else { return }
        let operation = ImportExportOperation()
        importExportOperation = operation
        let progressSheet = showImportExportProgress(message)
        refreshVMMenus()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work(operation) { progressSheet?.updateProgress($0) } }
            DispatchQueue.main.async {
                progressSheet?.dismiss(nil)
                self.importExportOperation = nil
                self.refreshVMMenus()
                switch result {
                case let .success(value):
                    uponSuccess(value)
                case let .failure(error):
                    if !self.quitsAfterImportExport {
                        Utils.showAlert(window: NSApp.mainWindow, style: NSAlert.Style.critical, message: String(format: NSLocalizedString(failureKey, comment: ""), error.localizedDescription), virtualMachine: virtualMachine)
                    }
                }
                if self.quitsAfterImportExport {
                    self.quitsAfterImportExport = false
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func confirmImportExport(_ message: String, virtualMachine: VirtualMachine?) -> Bool {
        guard let window = rootController?.view.window else { return false }
        return Utils.showPrompt(window: window, style: NSAlert.Style.warning, message: message, virtualMachine: virtualMachine).rawValue == Utils.ALERT_RESP_OK
    }

    private func confirmQuitDuringImportExport() -> Bool {
        // Not a sheet: the main window already has the one with the progress
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = NSLocalizedString("AppDelegate.importExportInProgress", comment: "")
        alert.addButton(withTitle: NSLocalizedString("AppDelegate.quit", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Utils.calcel", comment: ""))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// The settings window can change the drives of the VM, and renames its folder when it closes: it must not be open during an export
    private func closeSettingsWindows(of vm: VirtualMachine) -> Bool {
        for window in NSApp.windows where (window.contentViewController as? EditVMViewController)?.virtualMachine === vm && window.isVisible {
            guard window.attachedSheet == nil else {
                window.makeKeyAndOrderFront(self)
                NSSound.beep()
                return false
            }
            window.close()
        }
        return true
    }

    /// The progress sheet only blocks the main window: from the menu, the VM could change or go away while its disks are read
    private func disableMenusForImportExport() {
        let items: [NSMenuItem?] = [
            importFromParallelsMenuItem, importFromUTMMenuItem, exportMenuItem, startVMMenuItem, startVMInRecoveryMenuItem,
            settingsMenuItem, cloneVMMemuItem, deleteVMMenuItem, convertToQemuMenuItem, convertToAppleMenuItem,
            convertToTemplateMenuItem, convertToFullCloneMenuItem, snapshotsMenuItem, snapshotCreateMenuItem,
            snapshotsViewRestoreMenuItem, usbDevicesMenuItem, sharedFoldersMenuItem,
        ]
        for item in items {
            item?.isEnabled = false
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        if menu === vmMenu {
            refreshToolsStatus()
        } else if menu === toolbarMenuItem.submenu {
            refreshToolbarMenu()
        }
    }
}

private final class WorkspaceFolderPicker: NSObject {
    let folderField = NSTextField()
    let view: NSView

    init(folder: String) {
        let findButton = NSButton(title: NSLocalizedString("PreferencesViewController.find", comment: ""), target: nil, action: nil)
        let stack = NSStackView(views: [folderField, findButton])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 360, height: 24)
        view = stack
        super.init()

        folderField.stringValue = folder
        folderField.lineBreakMode = .byTruncatingHead
        folderField.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        findButton.bezelStyle = .rounded
        findButton.target = self
        findButton.action = #selector(findFolder(_:))
    }

    @objc private func findFolder(_: Any) {
        Utils.showDirectorySelector(uponSelection: { panel in
            if let url = panel.url {
                folderField.stringValue = url.path
            }
        })
    }
}
