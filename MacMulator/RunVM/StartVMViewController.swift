//
//  StartVMViewController.swift
//  MacMulator
//
//  Created by Vale on 14/06/24.
//

import Cocoa

class StartVMViewController: NSViewController {
    @IBOutlet var startVMLabel: NSTextField!
    @IBOutlet var progressBar: NSProgressIndicator!

    var virtualMachine: VirtualMachine?
    var recoveryMode: Bool = false
    var vmController: VirtualMachineViewController?
    var vmRunner: VirtualMachineRunner?

    func setVirtualMachine(_ vm: VirtualMachine) {
        virtualMachine = vm
    }

    func setRecoveryMode(_ recoveryMode: Bool) {
        self.recoveryMode = recoveryMode
    }

    func setVmController(_ controller: VirtualMachineViewController) {
        vmController = controller
    }

    func setVmRunner(_ runner: VirtualMachineRunner) {
        vmRunner = runner
    }

    override func viewWillAppear() {
        startVMLabel.stringValue = NSLocalizedString("StartVMViewController.startVMLabel", comment: "")
    }

    override func viewDidAppear() {
        super.viewDidAppear()

        progressBar.startAnimation(self)
        var openCoreComplete = false
        var uefiComplete = false
        var uefiSecureComplete = false
        var openCoreError: Error?

        if let virtualMachine {
            if let vmRunner {
                if virtualMachine.bootMode == QemuConstants.BOOT_UEFI {
                    QemuUtils.removeUEFISecureConfig(virtualMachine: virtualMachine)
                    QemuUtils.populateUEFIConfig(virtualMachine: virtualMachine)
                    uefiSecureComplete = true
                    uefiComplete = true
                } else if virtualMachine.bootMode == QemuConstants.BOOT_UEFI_SECURE {
                    QemuUtils.removeUEFIConfig(virtualMachine: virtualMachine)
                    QemuUtils.populateUEFISecureConfig(virtualMachine: virtualMachine)
                    uefiComplete = true
                    uefiSecureComplete = true
                } else {
                    uefiComplete = true
                    uefiSecureComplete = true
                }

                if QemuUtils.requiresOpenCore(virtualMachine) {
                    QemuUtils.populateOpenCoreConfig(virtualMachine: virtualMachine, uponCompletion: { error in
                        openCoreError = error
                        openCoreComplete = true
                    })
                } else {
                    openCoreComplete = true
                }

                Timer.scheduledTimer(withTimeInterval: 1, repeats: true, block: { timer in
                    let complete = openCoreComplete && uefiComplete && uefiSecureComplete
                    guard !complete else {
                        timer.invalidate()
                        self.progressBar.stopAnimation(self)
                        self.dismiss(self)

                        if let openCoreError {
                            let message = String(format: NSLocalizedString("StartVMViewController.openCoreFailed", comment: ""), openCoreError.localizedDescription)
                            self.vmController?.startVMPrerequisitesFailed(message, virtualMachine)
                        } else {
                            self.vmController!.startVMPrerequisitesCompleted(vmRunner, self.recoveryMode, virtualMachine)
                        }
                        return
                    }
                })
            }
        }
    }
}
