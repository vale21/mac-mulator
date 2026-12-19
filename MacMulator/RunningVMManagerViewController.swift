//
//  RunningVMManagerViewController.swift
//  MacMulator
//
//  Created by Vale on 06/10/2026.
//

import Cocoa

class RunningVMManagerViewController: NSViewController, NSWindowDelegate {
    var virtualMachine: VirtualMachine?
    var recoveryMode: Bool = false
    var vmController: VirtualMachineViewController?
    var vmRunner: VirtualMachineRunner?
    var isFullScreen = false
    private(set) var toolbar: VMToolbar?

    var guestView: NSView {
        view
    }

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
        super.viewWillAppear()
        if toolbar == nil, let virtualMachine {
            let toolbar = VMToolbar(virtualMachine: virtualMachine)
            toolbar.install(in: view, guestView: guestView)
            self.toolbar = toolbar
        }
    }

    override func viewDidAppear() {
        view.window?.delegate = self
        view.window?.title = (virtualMachine?.displayName ?? "") + " - MacMulator"
        view.window?.minSize = NSSize(width: 800, height: 600)

        if let virtualMachine {
            let resolution = Utils.getResolutionElements(virtualMachine.displayResolution)
            var origin: [String] = []
            if let displayOrigin = virtualMachine.displayOrigin {
                origin = Utils.getOriginElements(displayOrigin)
            }
            view.window?.setContentSize(CGSize(width: CGFloat(resolution[0]) + (toolbar?.dockedWidth ?? 0), height: CGFloat(resolution[1])))

            if origin.isEmpty || (origin[0] == "c" && origin[1] == "c") {
                view.window?.center()
            } else if origin[0] == "f", origin[1] == "f" {
                view.window?.toggleFullScreen(self)
                isFullScreen = true
            } else {
                view.window?.setFrameOrigin(NSPoint(x: Double(origin[0])!, y: Double(origin[1])!))
            }
        }
    }

    func windowShouldClose(_: NSWindow) -> Bool {
        let response = Utils.showPrompt(window: view.window!, style: NSAlert.Style.warning, message: NSLocalizedString("VirtualMachineContainerViewController.forciblyClosing", comment: ""), virtualMachine: virtualMachine)
        if response.rawValue != Utils.ALERT_RESP_OK {
            return false
        } else {
            stopVM(false)
            return true
        }
    }

    func windowWillClose(_: Notification) {
        let content = guestView.frame
        let window = view.window!.frame
        let resolution = "\(Int(content.width))x\(Int(content.height))x32"
        let origin = isFullScreen ? "f;f" : "\(Int(window.origin.x));\(Int(window.origin.y))"

        // An Intel macOS guest keeps the resolution that OpenCore gave it, whatever the size of the window
        if let virtualMachine, Utils.isResolutionAllowed(resolution, by: virtualMachine) {
            virtualMachine.displayResolution = resolution
        }
        virtualMachine?.displayOrigin = origin
        virtualMachine?.writeToPlist()
    }

    /// When the VM window comes to the foreground, make its VM the current one so that the menus act on it
    func windowDidBecomeMain(_: Notification) {
        toolbar?.refresh()
        guard let virtualMachine,
              let rootController = (NSApp.delegate as? AppDelegate)?.rootController,
              rootController.currentVm !== virtualMachine,
              // The VM may have just been removed from the workspace while its window was still open
              rootController.virtualMachines.contains(virtualMachine)
        else {
            return
        }
        rootController.setCurrentVirtualMachine(virtualMachine)
    }

    func windowDidEnterFullScreen(_: Notification) {
        isFullScreen = true
        toolbar?.refresh()
    }

    func windowDidExitFullScreen(_: Notification) {
        isFullScreen = false
        toolbar?.refresh()
    }

    func stopVM(_ closeWindow: Bool) {
        if let vmRunner {
            if vmRunner.isVMRunning() {
                vmRunner.stopVM(guestStopped: closeWindow)
            }
        }
        if let virtualMachine {
            vmController?.cleanupStoppedVM(virtualMachine)
        }
        if closeWindow {
            view.window?.close()
        }
    }

    func pauseVM() {
        vmRunner?.pauseVM()
    }
}
