//
//  VirtualMachineContainerViewController.swift
//  MacMulator
//
//  Created by Vale on 14/04/22.
//

import Cocoa
import Virtualization

class BusyViewInformation {
    let operation: String
    let dismissalCriteria: () -> Bool
    let alertMessage: String?

    init(operation: String, dismissalCriteria: @escaping () -> Bool, alertMessage: String?) {
        self.operation = operation
        self.dismissalCriteria = dismissalCriteria
        self.alertMessage = alertMessage
    }
}

@available(macOS 12.0, *)
class VirtualMachineContainerViewController: RunningVMManagerViewController {
    /// True when the window is a session showing an already running headless VM: closing it leaves the VM running
    private var isSession = false
    private var vmView: VZVirtualMachineView?

    override var guestView: NSView {
        vmView ?? view
    }

    func setSession(_ session: Bool) {
        isSession = session
    }

    override func loadView() {
        super.loadView()
        guard let machineView = view as? VZVirtualMachineView else { return }

        // The storyboard view becomes the guest display, next to the toolbar
        let container = NSView(frame: machineView.frame)
        container.wantsLayer = true
        machineView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(machineView)
        NSLayoutConstraint.activate([
            machineView.topAnchor.constraint(equalTo: container.topAnchor),
            machineView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            machineView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        vmView = machineView
        view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()

        if let virtualMachine, let vmView {
            if let vmRunner {
                let runner = vmRunner as! VirtualizationFrameworkVirtualMachineRunner
                if isSession {
                    runner.attachView(vmView, self)
                    // Route input to the VM view right away, so the guest gets pointer events and draws its cursor
                    view.window?.makeFirstResponder(vmView)
                    return
                }
                runner.setVmView(vmView)
                runner.setVmViewController(self)
                runner.runVM(recoveryMode: recoveryMode, uponCompletion: {
                    result, _ in
                    DispatchQueue.main.async {
                        if result.exitCode != 0 {
                            Utils.showAlert(window: self.view.window!, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("VirtualMachineContainerViewController.vmExecutionError", comment: ""), result.error!), virtualMachine: virtualMachine)
                        }
                    }
                })
            }
        }
    }

    override func windowShouldClose(_: NSWindow) -> Bool {
        if isSession {
            return true
        }
        if Utils.isPauseSupported(vmRunner!.getManagedVM()) {
            pauseVM()

            // Window will be closed by the VM runner after the pausing will be complete
            return false
        } else {
            return super.windowShouldClose(view.window!)
        }
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        if isSession {
            (vmRunner as? VirtualizationFrameworkVirtualMachineRunner)?.detachView()
        }
    }

    override func prepare(for segue: NSStoryboardSegue, sender: Any?) {
        if segue.identifier == MacMulatorConstants.SHOW_INSTALLING_OS_SEGUE {
            let destinationController = segue.destinationController as! VirtualizationFrameworkInstallVMViewController
            if let vmRunner {
                let runner = vmRunner as! VirtualizationFrameworkVirtualMachineRunner
                destinationController.setParentRunner(runner)
                destinationController.setVirtualMachine(runner.vzVirtualMachine!)
                let installDrive = Utils.findIPSWInstallDrive(runner.managedVm.drives)
                if installDrive != nil {
                    destinationController.setRestoreImageURL(URL(fileURLWithPath: installDrive!.path))
                }
            }
        } else if segue.identifier == MacMulatorConstants.SHOW_PAUSE_RESUME_VM_SEGUE {
            let destinationController = segue.destinationController as! VirtualizationFrameworkPauseResumeVMViewController
            if let vmRunner {
                let runner = vmRunner as! VirtualizationFrameworkVirtualMachineRunner
                destinationController.setParentRunner(runner)
                destinationController.setOperation((sender as! BusyViewInformation).operation)
                destinationController.setDismissalCriteria((sender as! BusyViewInformation).dismissalCriteria)
                destinationController.setAlertMessage((sender as! BusyViewInformation).alertMessage)
            }
        }
    }

    func showPausingView() {
        performSegue(withIdentifier: MacMulatorConstants.SHOW_PAUSE_RESUME_VM_SEGUE, sender: BusyViewInformation(operation: "Pausing", dismissalCriteria: { false }, alertMessage: nil))
    }

    func showResumingView() {
        performSegue(withIdentifier: MacMulatorConstants.SHOW_PAUSE_RESUME_VM_SEGUE, sender: BusyViewInformation(operation: "Resuming", dismissalCriteria: vmRunner?.isVMRunning ?? { true }, alertMessage: nil))
    }

    func showSnapshottingView() {
        performSegue(withIdentifier: MacMulatorConstants.SHOW_PAUSE_RESUME_VM_SEGUE, sender: BusyViewInformation(operation: "Snapshotting", dismissalCriteria: vmRunner?.isVMRunning ?? { true }, alertMessage: NSLocalizedString("VirtualMachineContainerViewController.snapshotCreated", comment: "")))
    }

    func showRestoringView() {
        performSegue(withIdentifier: MacMulatorConstants.SHOW_PAUSE_RESUME_VM_SEGUE, sender: BusyViewInformation(operation: "Restoring snapshot", dismissalCriteria: vmRunner?.isVMRunning ?? { true }, alertMessage: NSLocalizedString("VirtualMachineContainerViewController.snapshotRestored", comment: "")))
    }

    func takeScreenshot() {
        // No image for a minimized or off-screen window
        guard let window = view.window, let virtualMachine else { return }
        let inf = CGFloat(FP_INFINITE)
        let null = CGRect(x: inf, y: inf, width: 0, height: 0)
        guard let windowImage = CGWindowListCreateImage(null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.bestResolution, .boundsIgnoreFraming]) else { return }
        // Keep only the guest display, without the title bar and the toolbar
        let scale = CGFloat(windowImage.width) / window.frame.width
        let guestFrame = guestView.convert(guestView.bounds, to: nil)
        let cropRect = CGRect(x: guestFrame.minX * scale, y: (window.frame.height - guestFrame.maxY) * scale, width: guestFrame.width * scale, height: guestFrame.height * scale)
        let cgImage = windowImage.cropping(to: cropRect.integral) ?? windowImage
        let image = NSImage(cgImage: cgImage, size: guestView.bounds.size)
        guard let tiffData = image.tiffRepresentation else { return }
        let pngData = NSBitmapImageRep(data: tiffData)?.representation(using: .png, properties: [:])
        try? pngData?.write(to: URL(fileURLWithPath: virtualMachine.path + "/" + MacMulatorConstants.SCREENSHOT_FILE_NAME))
    }
}
