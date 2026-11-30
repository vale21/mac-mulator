//
//  CreateVMFileViewController.swift
//  MacMulator
//
//  Created by Vale on 21/04/21.
//

import Cocoa
import Virtualization
import ZIPFoundation

class CreateVMFileViewController: NSViewController {
    @IBOutlet var progressBar: NSProgressIndicator!
    @IBOutlet var descriptionLabel: NSTextField!
    @IBOutlet var estimateTimeRemainingLabel: NSTextField!
    @IBOutlet var cancelButton: NSButton!

    private var parentController: NewVMViewController?
    private var vmCreator: VMCreator?
    private var timer: Timer?
    private var vm: VirtualMachine?

    func setParentController(_ parentController: NewVMViewController) {
        self.parentController = parentController
    }

    @IBAction func cancelButtonPressed(_: Any) {
        if let vmCreator {
            if let vm {
                vmCreator.cancelVMCreation(vm: vm)
            }

            if let timer {
                timer.invalidate()
            }

            progressBar.stopAnimation(self)
            dismiss(self)
        }
    }

    override func viewDidAppear() {
        progressBar.startAnimation(self)

        if let parentController {
            let os = parentController.vmType.stringValue
            let subtype = parentController.vmSubType.stringValue
            let architecture = Utils.getArchitectureForSubType(os, subtype)
            let vmType = VMCreatorFactory().getVMType(os: os, subtype: subtype, architecture: architecture)
            let path = Utils.computeVMPath(vmName: parentController.vmName.stringValue)
            let displayName = parentController.vmName.stringValue
            let description = computeDescription()
            let memory = Utils.getDefaultMemoryForSubType(os, subtype)
            let cpus = Utils.getCpusForSubType(os, subtype)
            let displayResolution = QemuConstants.RES_1280_768
            let displayOrigin = QemuConstants.ORIGIN
            let networkDevice = Utils.getNetworkForSubType(os, subtype, vmType)
            let videoDevice = Utils.getVideoForSubType(os, subtype)
            let qemuDisplay = Utils.getDisplayForSubType(os, subtype)
            let enable3DAcceleration = QemuCapabilitiesReporter.getInstance(forQemuPath: QemuUtils.getQemuPath())?.virGLSupported ?? false
            let enableSpiceDisplay = QemuCapabilitiesReporter.getInstance(forQemuPath: QemuUtils.getQemuPath())?.spiceSupported ?? false
            let hvf = Utils.getAccelForSubType(os, subtype)

            let bootMode = Utils.getBootModeForSubType(os, subtype)

            var macAddress: String? = nil
            if #available(macOS 11.0, *) {
                macAddress = VZMACAddress.randomLocallyAdministered().string
            }
            vm = VirtualMachine(os: os, subtype: subtype, architecture: architecture, path: path, displayName: displayName, description: description, memory: Int32(memory), cpus: cpus, displayResolution: displayResolution, displayOrigin: displayOrigin, networkDevice: networkDevice, physicalBridgeNetworkDevice: nil, videoDevice: videoDevice, qemuDisplay: qemuDisplay, enable3DAcceleration: enable3DAcceleration, enableSpiceDisplay: enableSpiceDisplay, hvf: hvf, macAddress: macAddress, type: vmType, bootMode: bootMode)

            if let vm {
                let installMedia = parentController.installMedia.stringValue
                if shouldDownloadIpsw(vm, installMedia) {
                    // Downloading IPSW
                    progressBar.isIndeterminate = false
                    progressBar.minValue = 0
                    progressBar.maxValue = 100
                    progressBar.doubleValue = 0.0
                    descriptionLabel.stringValue = NSLocalizedString("CreateVMFileViewController.preparingDownload", comment: "")
                    estimateTimeRemainingLabel.stringValue = NSLocalizedString("CreateVMFileViewController.timeRemainingCalculating", comment: "")
                    cancelButton.isHidden = false
                } else {
                    descriptionLabel.stringValue = NSLocalizedString("CreateVMFileViewController.creatingVM", comment: "")
                    estimateTimeRemainingLabel.isHidden = true
                    cancelButton.isHidden = true

                    let currentFrame = view.window?.frame
                    let size = CGSize(width: currentFrame!.width - 25, height: currentFrame!.height - 25)
                    view.window?.setContentSize(size)
                }

                vmCreator = VMCreatorFactory().create(vm: vm)

                let startTime = Int64(Date().timeIntervalSince1970)
                var error: Error? = nil

                timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true, block: { timer in

                    if self.shouldDownloadIpsw(vm, installMedia) {
                        let progress = self.vmCreator!.getProgress()
                        error = self.vmCreator?.getError()

                        self.progressBar.doubleValue = progress
                        let currentValue = self.progressBar.doubleValue
                        if currentValue <= 0 {
                            self.descriptionLabel.stringValue = NSLocalizedString("CreateVMFileViewController.preparingDownload", comment: "")
                            self.estimateTimeRemainingLabel.stringValue = NSLocalizedString("CreateVMFileViewController.timeRemainingCalculating", comment: "")
                        } else if currentValue < 10 {
                            self.descriptionLabel.stringValue = String(format: NSLocalizedString("CreateVMFileViewController.downloading", comment: ""), Int(progress))
                            self.estimateTimeRemainingLabel.stringValue = NSLocalizedString("CreateVMFileViewController.timeRemainingCalculating", comment: "")
                        } else if currentValue < 100 {
                            self.descriptionLabel.stringValue = String(format: NSLocalizedString("CreateVMFileViewController.downloading", comment: ""), Int(progress))
                            self.estimateTimeRemainingLabel.stringValue = String(format: NSLocalizedString("CreateVMFileViewController.estimateTimeRemaining", comment: ""), Utils.computeTimeRemaining(startTime: startTime, progress: progress))
                        } else {
                            self.descriptionLabel.stringValue = NSLocalizedString("CreateVMFileViewController.creatingVM", comment: "")
                        }
                    }

                    guard !self.vmCreator!.isComplete() else {
                        self.creationComplete(timer, self.vmCreator?.getError(), vm)
                        return
                    }
                })

                DispatchQueue.global().async {
                    do {
                        if Utils.isSharedFoldersSupported(vm) {
                            try self.addDefaultSharedFolder(vm)
                        }
                        try self.vmCreator!.createVM(vm: vm, installMedia: installMedia)
                    } catch {
                        DispatchQueue.main.async {
                            Utils.showAlert(window: self.view.window!, style: NSAlert.Style.critical,
                                            message: String(format: NSLocalizedString("CreateVMFileViewController.unableToCreate", comment: ""), vm.displayName, error.localizedDescription), virtualMachine: nil)
                        }
                    }
                }
            }
        }
    }

    private func computePath() -> String {
        let path = Utils.getParentDir(WorkspaceState.shared.filePath)
        return path + "/" + parentController!.vmName.stringValue + "." + MacMulatorConstants.VM_EXTENSION
    }

    private func addDefaultSharedFolder(_ vm: VirtualMachine) throws {
        let path = Utils.computeDefaultSharedFolderPath()
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        vm.addSharedFolder(SharedFolder(path: path, readOnly: false))
    }

    private func computeDescription() -> String {
        let description = parentController?.vmDescription.string
        if description != NewVMViewController.DESCRIPTION_DEFAULT_MESSAGE {
            return description!
        }
        return ""
    }

    private func creationComplete(_ timer: Timer, _ error: Error?, _ vm: VirtualMachine) {
        timer.invalidate()
        progressBar.stopAnimation(self)
        dismiss(self)

        if error == nil {
            parentController!.vmCreated(vm, performProvisioning: Utils.isVMProvisioningSupported(vm))
        } else {
            parentController!.vmCreationfFailed(vm, error!)
        }
    }

    private func shouldDownloadIpsw(_ vm: VirtualMachine, _ installMedia: String) -> Bool {
        Utils.isMacVMWithOSVirtualizationFramework(os: vm.os, subtype: vm.subtype) && !Utils.isIpswInstallMediaProvided(installMedia)
    }
}
