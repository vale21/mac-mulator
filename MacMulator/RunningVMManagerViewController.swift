//
//  RunningVMManagerViewController.swift
//  MacMulator
//
//  Created by Vale on 06/10/2026.
//

import Cocoa
import UniformTypeIdentifiers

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

    var isMouseCaptureSupported: Bool {
        false
    }

    var isMouseCaptureEnabled: Bool {
        false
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
            let toolbar = VMToolbar(virtualMachine: virtualMachine, host: self)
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
              let appDelegate = NSApp.delegate as? AppDelegate,
              let rootController = appDelegate.rootController,
              // The VM may have just been removed from the workspace while its window was still open
              rootController.virtualMachines.contains(virtualMachine)
        else {
            return
        }
        if rootController.currentVm === virtualMachine {
            appDelegate.refreshVMMenus()
        } else {
            rootController.setCurrentVirtualMachine(virtualMachine)
        }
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

    func toggleMouseCapture() {}

    func guestScreenImage() -> CGImage? {
        // No image for a minimized or off-screen window
        guard let window = view.window else { return nil }

        // The floating toolbar covers the guest: take it out of the window image
        toolbar?.setFloatingToolbarHidden(true)
        window.displayIfNeeded()
        CATransaction.flush()
        defer { toolbar?.setFloatingToolbarHidden(false) }

        let inf = CGFloat(FP_INFINITE)
        let null = CGRect(x: inf, y: inf, width: 0, height: 0)
        guard let windowImage = CGWindowListCreateImage(null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.bestResolution, .boundsIgnoreFraming]) else { return nil }
        let scale = CGFloat(windowImage.width) / window.frame.width
        let guestFrame = guestView.convert(guestView.bounds, to: nil)
        let cropRect = CGRect(x: guestFrame.minX * scale, y: (window.frame.height - guestFrame.maxY) * scale, width: guestFrame.width * scale, height: guestFrame.height * scale)
        return windowImage.cropping(to: cropRect.integral) ?? windowImage
    }

    func saveScreenshot() {
        guard let window = view.window, let virtualMachine, let image = guestScreenImage(),
              let pngData = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        savePanel.nameFieldStringValue = virtualMachine.displayName + " " + formatter.string(from: Date()) + ".png"
        savePanel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        savePanel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = savePanel.url else { return }
            do {
                try pngData.write(to: url)
            } catch {
                Utils.showAlert(window: window, style: NSAlert.Style.critical, message: String(format: NSLocalizedString("RunningVMManagerViewController.screenshotSaveFailed", comment: ""), url.path, error.localizedDescription), virtualMachine: virtualMachine)
            }
        }
    }
}
